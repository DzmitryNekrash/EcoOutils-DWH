# -*- coding: utf-8 -*-
"""
Скрипт комплексного инкрементального обновления хранилища данных (ETL).
Извлекает данные из операционной СУБД (OLTP), рассчитывает исторические изменения SCD Type 2 
для измерения продуктов и агрегирует три таблицы фактов в аналитическом слое (OLAP).
"""

import pandas as pd
from datetime import datetime
from sqlalchemy import create_engine, text

# Строки подключения к вашим изолированным базам данных PostgreSQL
OLTP_URL = "postgresql://postgres:password@localhost:5432/ecooutils_oltp"
OLAP_URL = "postgresql://postgres:password@localhost:5432/ecooutils_olap"
engine_oltp = create_engine(OLTP_URL)
engine_olap = create_engine(OLAP_URL)

def run_incremental_etl():
    print("=== Старт комплексного инкрементального ETL процесса ===")
    current_time = datetime.now()
    
    # ----------------------------------------------------------------
    # ЭТАП 1: Синхронизация базовых измерений (География)
    # ----------------------------------------------------------------
    countries_df = pd.read_sql("SELECT Country_ID as Geography_Key, Country_Code, Country_Name, Currency FROM Countries", engine_oltp)
    with engine_olap.begin() as conn_olap:
        for _, row in countries_df.iterrows():
            conn_olap.execute(text("""
                INSERT INTO Dim_Geography (Geography_Key, Country_Code, Country_Name, Currency)
                VALUES (:key, :code, :name, :curr)
                ON CONFLICT (Geography_Key) DO UPDATE 
                SET Country_Name = EXCLUDED.Country_Name, Currency = EXCLUDED.Currency;
            """), {"key": row['Geography_Key'], "code": row['Country_Code'], "name": row['Country_Name'], "curr": row['Currency']})
    print("[1/4] Измерение Географии успешно синхронизировано.")
    
    # ----------------------------------------------------------------
    # ЭТАП 2: Реализация SCD Type 2 для Измерения Продуктов (Dim_Products)
    # ----------------------------------------------------------------
    query_oltp_products = """
        SELECT 
            p.Product_ID, c.Category_Name, p.Brand, p.Model,
            r.Score_Type as Regulatory_Score_Type, s.Metric_Value_String as Regulatory_Metric_Value
        FROM Products p
        JOIN Categories c ON p.Category_ID = c.Category_ID
        LEFT JOIN Product_Regulatory_Scores s ON p.Product_ID = s.Product_ID
        LEFT JOIN National_Regulations r ON s.Regulation_ID = r.Regulation_ID
    """
    oltp_prod_df = pd.read_sql(query_oltp_products, engine_oltp)
    
    with engine_olap.begin() as conn_olap:
        for _, row in oltp_prod_df.iterrows():
            active_version = conn_olap.execute(text("""
                SELECT Product_Key, Regulatory_Metric_Value 
                FROM Dim_Products 
                WHERE Product_ID = :pid AND Current_Flag = TRUE
            """), {"pid": row['Product_ID']}).fetchone()
            
            if active_version is None:
                conn_olap.execute(text("""
                    INSERT INTO Dim_Products (Product_ID, Category_Name, Brand, Model, Regulatory_Score_Type, Regulatory_Metric_Value, Row_Start_Date, Row_End_Date, Current_Flag)
                    VALUES (:pid, :cat, :brand, :model, :score_type, :metric_val, :start, NULL, TRUE)
                """), {"pid": row['Product_ID'], "cat": row['Category_Name'], "brand": row['Brand'], "model": row['Model'], "score_type": row['Regulatory_Score_Type'], "metric_val": row['Regulatory_Metric_Value'], "start": current_time})
            else:
                olap_key, olap_metric_val = active_version
                if olap_metric_val != row['Regulatory_Metric_Value']:
                    conn_olap.execute(text("UPDATE Dim_Products SET Row_End_Date = :end_date, Current_Flag = FALSE WHERE Product_Key = :pkey"), {"end_date": current_time, "pkey": olap_key})
                    conn_olap.execute(text("""
                        INSERT INTO Dim_Products (Product_ID, Category_Name, Brand, Model, Regulatory_Score_Type, Regulatory_Metric_Value, Row_Start_Date, Row_End_Date, Current_Flag)
                        VALUES (:pid, :cat, :brand, :model, :score_type, :metric_val, :start, NULL, TRUE)
                    """), {"pid": row['Product_ID'], "cat": row['Category_Name'], "brand": row['Brand'], "model": row['Model'], "score_type": row['Regulatory_Score_Type'], "metric_val": row['Regulatory_Metric_Value'], "start": current_time})
    print("[2/4] Измерение Продуктов по стандарту SCD Type 2 успешно обновлено.")
    
    # ----------------------------------------------------------------
    # ЭТАП 3: Загрузка финансовой таблицы фактов (Fact_Financial_Rentals)
    # ----------------------------------------------------------------
    query_rentals = """
        SELECT 
            r.Rental_ID,
            EXTRACT(YEAR FROM r.Start_Date)*10000 + EXTRACT(MONTH FROM r.Start_Date)*100 + EXTRACT(DAY FROM r.Start_Date) as Rental_Date_Key,
            u.User_ID, r.Product_ID, r.Rental_Fee_Local, COALESCE(ex.Exchange_Rate, 1.0) as Exchange_Rate
        FROM Rentals r
        JOIN Users u ON r.Renter_ID = u.User_ID
        LEFT JOIN Currency_Exchange_Rates ex ON r.Currency_Code = ex.Currency_Code AND r.Start_Date::DATE = ex.Rate_Date
        WHERE r.Rental_Status = 'Completed'
    """
    rentals_df = pd.read_sql(query_rentals, engine_oltp)
    
    with engine_olap.begin() as conn_olap:
        for _, row in rentals_df.iterrows():
            u_key = conn_olap.execute(text("SELECT User_Key FROM Dim_Users WHERE User_ID = :uid"), {"uid": row['User_ID']}).scalar()
            p_key = conn_olap.execute(text("SELECT Product_Key FROM Dim_Products WHERE Product_ID = :pid AND Current_Flag = TRUE"), {"pid": row['Product_ID']}).scalar()
            
            if u_key and p_key:
                fee_eur = float(row['Rental_Fee_Local']) / float(row['Exchange_Rate'])
                tax_eur = fee_eur * 0.21
                rev_eur = fee_eur * 0.10
                conn_olap.execute(text("""
                    INSERT INTO Fact_Financial_Rentals (Rental_Date_Key, User_Key, Product_Key, Rental_Fee_EUR, Tax_Paid_EUR, Platform_Revenue_EUR)
                    VALUES (:d_key, :u_key, :p_key, :fee, :tax, :rev)
                    ON CONFLICT DO NOTHING;
                """), {"d_key": int(row['Rental_Date_Key']), "u_key": u_key, "p_key": p_key, "fee": fee_eur, "tax": tax_eur, "rev": rev_eur})
    print("[3/4] Таблица Fact_Financial_Rentals успешно заполнена.")

    # ----------------------------------------------------------------
    # ЭТАП 4: Загрузка таблиц Fact_Eco_Impact и Fact_Product_Lifecycle
    # ----------------------------------------------------------------
    # 4.1 Наполнение Fact_Eco_Impact
    query_eco = """
        SELECT 
            EXTRACT(YEAR FROM Calculation_Date)*10000 + EXTRACT(MONTH FROM Calculation_Date)*100 + EXTRACT(DAY FROM Calculation_Date) as Date_Key,
            User_ID, Rental_ID, CO2_Saved_Kg, Points_Earned
        FROM Eco_Bonuses
    """
    eco_df = pd.read_sql(query_eco, engine_oltp)
    
    with engine_olap.begin() as conn_olap:
        for _, row in eco_df.iterrows():
            u_key = conn_olap.execute(text("SELECT User_Key FROM Dim_Users WHERE User_ID = :uid"), {"uid": row['User_ID']}).scalar()
            p_id = conn_olap.execute(text("SELECT Product_ID FROM Rentals WHERE Rental_ID = :rid"), {"rid": row['Rental_ID']}).scalar()
            p_key = conn_olap.execute(text("SELECT Product_Key FROM Dim_Products WHERE Product_ID = :pid AND Current_Flag = TRUE"), {"pid": p_id}).scalar()
            
            if u_key and p_key:
                conn_olap.execute(text("""
                    INSERT INTO Fact_Eco_Impact (Date_Key, User_Key, Product_Key, CO2_Saved_Kg, Eco_Points_Awarded)
                    VALUES (:d_key, :u_key, :p_key, :co2, :pts)
                    ON CONFLICT DO NOTHING;
                """), {"d_key": int(row['Date_Key']), "u_key": u_key, "p_key": p_key, "co2": float(row['CO2_Saved_Kg']), "pts": int(row['Points_Earned'])})

        # 4.2 Наполнение Fact_Product_Lifecycle
        query_lifecycle = """
            SELECT 
                EXTRACT(YEAR FROM wl.Log_Date)*10000 + EXTRACT(MONTH FROM wl.Log_Date)*100 + EXTRACT(DAY FROM wl.Log_Date) as Log_Date_Key,
                r.Product_ID, wl.Wear_Added_Pct, wl.Current_Total_Wear,
                CASE WHEN ml.Maintenance_ID IS NOT NULL THEN TRUE ELSE FALSE END as Is_Maintenance_Triggered
            FROM Wear_Logs wl
            JOIN Rentals r ON wl.Rental_ID = r.Rental_ID
            LEFT JOIN Maintenance_Logs ml ON r.Product_ID = ml.Product_ID AND ml.Maintenance_Date = wl.Log_Date::DATE
        """
        lifecycle_df = pd.read_sql(query_lifecycle, engine_oltp)
        for _, row in lifecycle_df.iterrows():
            p_key = conn_olap.execute(text("SELECT Product_Key FROM Dim_Products WHERE Product_ID = :pid AND Current_Flag = TRUE"), {"pid": row['Product_ID']}).scalar()
            if p_key:
                conn_olap.execute(text("""
                    INSERT INTO Fact_Product_Lifecycle (Log_Date_Key, Product_Key, Wear_Added_Pct, Cumulative_Wear_Pct, Is_Maintenance_Triggered)
                    VALUES (:d_key, :p_key, :wear_add, :wear_cum, :m_trigger)
                    ON CONFLICT DO NOTHING;
                """), {"d_key": int(row['Log_Date_Key']), "p_key": p_key, "wear_add": float(row['Wear_Added_Pct']), "wear_cum": float(row['Current_Total_Wear']), "m_trigger": bool(row['Is_Maintenance_Triggered'])})

    print("[4/4] Аналитические таблицы эко-эффекта и жизненного цикла успешно обновлены.")
    print("=== ETL процесс инкрементального обновления завершен успешно ===")

if __name__ == "__main__":
    run_incremental_etl()
