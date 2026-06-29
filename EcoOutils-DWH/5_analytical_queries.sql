-- =========================================================================--
-- ГРУППА 1: ОПЕРАЦИОННЫЕ ЗАПРОСЫ К ТРАНЗАКЦИОННОЙ БАЗЕ ДАННЫХ (OLTP) --
-- =========================================================================--

-- ЗАПРОС 1: Накопленный износ по категориям
SELECT
    p.Product_ID,
    c.Category_Name,
    p.Brand,
    p.Model,
    COUNT(wl.Log_ID) AS Total_Rentals_Logged,
    SUM(wl.Wear_Added_Pct) AS Cumulative_Wear_Added,
    MAX(wl.Current_Total_Wear) AS Last_Reported_Total_Wear,
    CASE 
        WHEN MAX(wl.Current_Total_Wear) >= 75.00 THEN 'Критический (Требуется ТО)'
        WHEN MAX(wl.Current_Total_Wear) >= 40.00 THEN 'Средний'
        ELSE 'Отличный'
    END AS Technical_Condition
FROM Products p
JOIN Categories c ON p.Category_ID = c.Category_ID
JOIN Rentals r ON p.Product_ID = r.Product_ID
JOIN Wear_Logs wl ON r.Rental_ID = wl.Rental_ID
GROUP BY p.Product_ID, c.Category_Name, p.Brand, p.Model
HAVING MAX(wl.Current_Total_Wear) > 10.00
ORDER BY Last_Reported_Total_Wear DESC;

-- ЗАПРОС 2: Эко-скоринг (Скрывая ПД пользователей через GDPR хэширование)
WITH UserEcoStats AS (
    SELECT 
        u.User_ID,
        co.Country_Name,
        SUM(eb.CO2_Saved_Kg) AS Total_CO2_Saved,
        SUM(eb.Points_Earned) AS Total_Points_Earned
    FROM Users u
    JOIN Countries co ON u.Country_ID = co.Country_ID
    JOIN Eco_Bonuses eb ON u.User_ID = eb.User_ID
    WHERE u.Is_Anonymized = FALSE
    GROUP BY u.User_ID, co.Country_Name
)
SELECT 
    Country_Name,
    User_ID,
    Total_CO2_Saved,
    Total_Points_Earned,
    DENSE_RANK() OVER (PARTITION BY Country_Name ORDER BY Total_CO2_Saved DESC) AS Rank_In_Country
FROM UserEcoStats
ORDER BY Country_Name, Rank_In_Country;

-- ЗАПРОС 3: Анализ «узких мест» логистики обслуживания (Несоответствие стран использования и ремонта)
SELECT 
    p.Product_ID,
    p.Brand,
    p.Model,
    owner_country.Country_Name AS Owner_Home_Country,
    ml.Maintenance_Type,
    ml.Spare_Parts_Origin,
    service_country.Country_Name AS Service_Location_Country
FROM Products p
JOIN Users u ON p.Owner_ID = u.User_ID
JOIN Countries owner_country ON u.Country_ID = owner_country.Country_ID
JOIN Maintenance_Logs ml ON p.Product_ID = ml.Product_ID
JOIN Countries service_country ON ml.Service_Country_ID = service_country.Country_ID
WHERE owner_country.Country_ID <> ml.Service_Country_ID
ORDER BY ml.Maintenance_Date DESC;


-- ========================================================================--
-- ГРУППА 2: СТРАТЕГИЧЕСКИЕ ЗАПРОСЫ К АНАЛИТИЧЕСКОМУ ХРАНИЛИЩУ (OLAP)--
-- ========================================================================--

-- ЗАПРОС 4: Динамика выручки платформы и уплаченных налогов по кварталам и годам (Трендовый анализ)
SELECT 
    dc.Year_Number,
    dc.Quarter,
    COUNT(ffr.Financial_Key) AS Total_Transactions,
    SUM(ffr.Rental_Fee_EUR) AS Total_Gross_Volume_EUR,
    SUM(ffr.Tax_Paid_EUR) AS Total_VAT_Paid_EUR,
    SUM(ffr.Platform_Revenue_EUR) AS Net_Platform_Revenue_EUR,
    ROUND(SUM(ffr.Platform_Revenue_EUR) / SUM(ffr.Rental_Fee_EUR) * 100, 2) AS Effective_Take_Rate_Pct
FROM Fact_Financial_Rentals ffr
JOIN Dim_Calendar dc ON ffr.Rental_Date_Key = dc.Calendar_Key
GROUP BY dc.Year_Number, dc.Quarter
ORDER BY dc.Year_Number DESC, dc.Quarter DESC;

-- ЗАПРОС 5: Анализ зависимости эко-эффекта от статуса продукта (Срез с учетом SCD Type 2)
-- Ошибка избыточного соединения (Self-Join) исправлена для оптимизации производительности
SELECT 
    dp.Category_Name,
    dp.Regulatory_Score_Type,
    COALESCE(dp.Regulatory_Metric_Value, 'No Score') AS Regulatory_Rating,
    COUNT(DISTINCT fei.Product_Key) AS Unique_Products_Active,
    SUM(fei.CO2_Saved_Kg) AS Total_CO2_Saved_Kg,
    ROUND(AVG(fei.CO2_Saved_Kg), 2) AS Avg_CO2_Saved_Per_Transaction,
    SUM(fei.Eco_Points_Awarded) AS Total_Points_Distributed
FROM Fact_Eco_Impact fei
JOIN Dim_Products dp ON fei.Product_Key = dp.Product_Key
GROUP BY dp.Category_Name, dp.Regulatory_Score_Type, dp.Regulatory_Metric_Value
ORDER BY Total_CO2_Saved_Kg DESC;

-- ЗАПРОС 6: Кросс-табличный анализ токсичности материалов и надежности устройств (Через Bridge-таблицу)
SELECT 
    dm.Toxicity_Class,
    COUNT(DISTINCT dp.Product_ID) AS Total_Products_Using_Material,
    ROUND(AVG(fpl.Wear_Added_Pct), 2) AS Avg_Wear_Added_Per_Use,
    COUNT(CASE WHEN fpl.Is_Maintenance_Triggered = TRUE THEN 1 END) AS Total_Maintenance_Events,
    ROUND(
        COUNT(CASE WHEN fpl.Is_Maintenance_Triggered = TRUE THEN 1 END)::NUMERIC / 
        NULLIF(COUNT(fpl.Lifecycle_Key), 0) * 100, 2
    ) AS Maintenance_Trigger_Rate_Pct
FROM Fact_Product_Lifecycle fpl
JOIN Dim_Products dp ON fpl.Product_Key = dp.Product_Key
JOIN Bridge_Product_Materials bpm ON dp.Product_Key = bpm.Product_Key
JOIN Dim_Materials dm ON bpm.Material_Key = dm.Material_Key
GROUP BY dm.Toxicity_Class
ORDER BY Maintenance_Trigger_Rate_Pct DESC;
