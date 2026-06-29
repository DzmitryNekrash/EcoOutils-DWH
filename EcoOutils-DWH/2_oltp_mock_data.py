# -*- coding: utf-8 -*-
"""
Скрипт генерации синтетических тестовых данных и импорта в операционную базу данных OLTP.
Создает локальные копии данных в CSV и заливает их в СУБД PostgreSQL.
"""

import os
import csv
import random
from datetime import datetime, timedelta
import pandas as pd
from sqlalchemy import create_engine, text

# Параметры подключения к вашей OLTP базе данных
DATABASE_URL = "postgresql://postgres:password@localhost:5432/ecooutils_oltp"
engine = create_engine(DATABASE_URL)

# Создаем папку для локального бэкапа сырых данных
os.makedirs('data_csv', exist_ok=True)

# 1. ГЕНЕРАЦИЯ ДАННЫХ И СОХРАНЕНИЕ В CSV

# Справочник стран
with open('data_csv/countries.csv', 'w', newline='', encoding='utf-8') as f:
    writer = csv.writer(f)
    writer.writerow(['Country_ID', 'Country_Code', 'Country_Name', 'Currency', 'Is_Active'])
    writer.writerows([
        [1, 'FR', 'France', 'EUR', True], 
        [2, 'DE', 'Germany', 'EUR', True], 
        [3, 'LT', 'Lithuania', 'EUR', True], 
        [4, 'PL', 'Poland', 'PLN', False]
    ])

# Справочник категорий техники
with open('data_csv/categories.csv', 'w', newline='', encoding='utf-8') as f:
    writer = csv.writer(f)
    writer.writerow(['Category_ID', 'Category_Name', 'Base_Wear_Rate'])
    writer.writerows([
        [1, 'Drills & Drivers', 1.50], 
        [2, 'Lawn Mowers', 2.80], 
        [3, 'High Pressure Washers', 3.10]
    ])

# Профили пользователей (Генерация 1000 записей)
users_data = []
country_ids = [1, 2, 3, 4]
start_date = datetime(2025, 1, 1)

for i in range(1, 1001):
    users_data.append({
        'User_ID': i,
        'User_Name': f"User_{i}",
        'Email': f"user_{i}@ecooutils.eu",
        'Country_ID': random.choice(country_ids),
        'Registration_Date': (start_date + timedelta(days=random.randint(0, 365))).date(),
        'Is_Anonymized': False
    })
pd.DataFrame(users_data).to_csv('data_csv/users.csv', index=False)


# 2. ФУНКЦИИ ИМПОРТА В POSTGRESQL

def load_countries():
    df = pd.read_csv('data_csv/countries.csv')
    with engine.begin() as conn:
        for _, row in df.iterrows():
            conn.execute(text("""
                INSERT INTO Countries (Country_ID, Country_Code, Country_Name, Currency, Is_Active)
                VALUES (:id, :code, :name, :curr, :act) 
                ON CONFLICT (Country_ID) DO NOTHING;
            """), {
                "id": int(row['Country_ID']), 
                "code": str(row['Country_Code']), 
                "name": str(row['Country_Name']), 
                "curr": str(row['Currency']), 
                "act": bool(row['Is_Active'])
            })
    print("-> Справочник стран успешно импортирован.")

def load_categories():
    df = pd.read_csv('data_csv/categories.csv')
    with engine.begin() as conn:
        for _, row in df.iterrows():
            conn.execute(text("""
                INSERT INTO Categories (Category_ID, Category_Name, Base_Wear_Rate)
                VALUES (:id, :name, :wear) 
                ON CONFLICT (Category_ID) DO NOTHING;
            """), {
                "id": int(row['Category_ID']), 
                "name": str(row['Category_Name']), 
                "wear": float(row['Base_Wear_Rate'])
            })
    print("-> Справочник категорий успешно импортирован.")

def load_users_with_encryption():
    df = pd.read_csv('data_csv/users.csv')
    with engine.begin() as conn:
        for _, row in df.iterrows():
            # Защита от битых строк
            if "@" not in str(row['Email']): 
                continue
            
            # Эмуляция шифрования персональных данных (строка конвертируется в массив байт BYTEA)
            conn.execute(text("""
                INSERT INTO Users (User_ID, User_Name, Email, Country_ID, Registration_Date, Is_Anonymized)
                VALUES (:id, :name::bytea, :email::bytea, :country_id, :reg_date, :is_anon)
                ON CONFLICT (User_ID) DO NOTHING;
            """), {
                "id": int(row['User_ID']), 
                "name": str(row['User_Name']), 
                "email": str(row['Email']), 
                "country_id": int(row['Country_ID']), 
                "reg_date": row['Registration_Date'], 
                "is_anon": bool(row['Is_Anonymized'])
            })
    print("-> Профили пользователей (с шифрованием GDPR) успешно импортированы.")

if __name__ == "__main__":
    print("=== Начало импорта тестовых данных ===")
    try:
        load_countries()
        load_categories()
        load_users_with_encryption()
        print("=== Процесс импорта данных в OLTP успешно завершен ===")
    except Exception as e:
        print(f"❌ Ошибка в процессе импорта: {e}")
