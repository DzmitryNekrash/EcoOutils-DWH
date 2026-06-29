-- ====================================================================
-- СХЕМА АНАЛИТИЧЕСКОГО ХРАНИЛИЩА ДАННЫХ (OLAP) — СХЕМА «СНЕЖИНКА»
-- ====================================================================

-- 01 Измерение времени (Календарь)
CREATE TABLE Dim_Calendar (
    Calendar_Key INT NOT NULL,
    Full_Date DATE NOT NULL,
    Day_Of_Week INT NOT NULL,
    Month_Number INT NOT NULL,
    Quarter INT NOT NULL,
    Year_Number INT NOT NULL,
    Is_Weekend BOOLEAN NOT NULL,
    CONSTRAINT PK_Dim_Calendar PRIMARY KEY (Calendar_Key),
    CONSTRAINT UQ_Full_Date UNIQUE (Full_Date)
);

-- 02 Измерение географии (Денормализованный справочник стран)
CREATE TABLE Dim_Geography (
    Geography_Key INT NOT NULL,
    Country_Code VARCHAR(2) NOT NULL,
    Country_Name VARCHAR(50) NOT NULL,
    Currency VARCHAR(3) NOT NULL,
    CONSTRAINT PK_Dim_Geography PRIMARY KEY (Geography_Key)
);

-- 03 Измерение пользователей (Связано со снежинкой Dim_Geography)
CREATE TABLE Dim_Users (
    User_Key INT NOT NULL,
    User_ID INT NOT NULL,
    Geography_Key INT NOT NULL,
    Registration_Date DATE NOT NULL,
    CONSTRAINT PK_Dim_Users PRIMARY KEY (User_Key),
    CONSTRAINT FK_DimUsers_DimGeography FOREIGN KEY (Geography_Key) REFERENCES Dim_Geography (Geography_Key)
);

-- 04 Измерение продуктов (Реализация историчности SCD Type 2)
CREATE TABLE Dim_Products (
    Product_Key SERIAL,
    Product_ID INT NOT NULL,
    Category_Name VARCHAR(50) NOT NULL,
    Brand VARCHAR(50) NOT NULL,
    Model VARCHAR(50) NOT NULL,
    Regulatory_Score_Type VARCHAR(20),
    Regulatory_Metric_Value VARCHAR(50),
    Row_Start_Date TIMESTAMP NOT NULL,
    Row_End_Date TIMESTAMP,
    Current_Flag BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT PK_Dim_Products PRIMARY KEY (Product_Key)
);

-- 05 Измерение материалов
CREATE TABLE Dim_Materials (
    Material_Key INT NOT NULL,
    Material_Name VARCHAR(50) NOT NULL,
    Toxicity_Class VARCHAR(20) NOT NULL,
    CONSTRAINT PK_Dim_Materials PRIMARY KEY (Material_Key)
);

-- 06 Мост-таблица для связи Many-to-Many между продуктами и материалами (Снежинка)
CREATE TABLE Bridge_Product_Materials (
    Product_Key INT NOT NULL,
    Material_Key INT NOT NULL,
    Composition_Pct DECIMAL(5,2) NOT NULL,
    CONSTRAINT PK_Bridge_Product_Materials PRIMARY KEY (Product_Key, Material_Key),
    CONSTRAINT FK_Bridge_DimProducts FOREIGN KEY (Product_Key) REFERENCES Dim_Products (Product_Key) ON DELETE CASCADE,
    CONSTRAINT FK_Bridge_DimMaterials FOREIGN KEY (Material_Key) REFERENCES Dim_Materials (Material_Key) ON DELETE RESTRICT
);


-- ====================================================================
-- ТАБЛИЦЫ ФАКТОВ (БИЗНЕС-ПРОЦЕССЫ ПЛАТФОРМЫ)
-- ====================================================================

-- 07 Таблица фактов финансовых транзакций (Выручка и налоги)
CREATE TABLE Fact_Financial_Rentals (
    Financial_Key SERIAL,
    Rental_Date_Key INT NOT NULL,
    User_Key INT NOT NULL,
    Product_Key INT NOT NULL,
    Rental_Fee_EUR DECIMAL(10,2) NOT NULL,
    Tax_Paid_EUR DECIMAL(10,2) NOT NULL,
    Platform_Revenue_EUR DECIMAL(10,2) NOT NULL,
    CONSTRAINT PK_Fact_Financial_Rentals PRIMARY KEY (Financial_Key),
    CONSTRAINT FK_Fin_Calendar FOREIGN KEY (Rental_Date_Key) REFERENCES Dim_Calendar (Calendar_Key),
    CONSTRAINT FK_Fin_Users FOREIGN KEY (User_Key) REFERENCES Dim_Users (User_Key),
    CONSTRAINT FK_Fin_Products FOREIGN KEY (Product_Key) REFERENCES Dim_Products (Product_Key)
);

-- 08 Таблица фактов экологического эффекта (Эко-мониторинг)
CREATE TABLE Fact_Eco_Impact (
    Eco_Impact_Key SERIAL,
    Date_Key INT NOT NULL,
    User_Key INT NOT NULL,
    Product_Key INT NOT NULL,
    CO2_Saved_Kg DECIMAL(10,2) NOT NULL,
    Eco_Points_Awarded INT NOT NULL,
    CONSTRAINT PK_Fact_Eco_Impact PRIMARY KEY (Eco_Impact_Key),
    CONSTRAINT FK_Eco_Calendar FOREIGN KEY (Date_Key) REFERENCES Dim_Calendar (Calendar_Key),
    CONSTRAINT FK_Eco_Users FOREIGN KEY (User_Key) REFERENCES Dim_Users (User_Key),
    CONSTRAINT FK_Eco_Products FOREIGN KEY (Product_Key) REFERENCES Dim_Products (Product_Key)
);

-- 09 Таблица фактов жизненного цикла устройств (Износ и ТО)
CREATE TABLE Fact_Product_Lifecycle (
    Lifecycle_Key SERIAL,
    Log_Date_Key INT NOT NULL,
    Product_Key INT NOT NULL,
    Wear_Added_Pct DECIMAL(5,2) NOT NULL,
    Cumulative_Wear_Pct DECIMAL(5,2) NOT NULL,
    Is_Maintenance_Triggered BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT PK_Fact_Product_Lifecycle PRIMARY KEY (Lifecycle_Key),
    CONSTRAINT FK_Life_Calendar FOREIGN KEY (Log_Date_Key) REFERENCES Dim_Calendar (Calendar_Key),
    CONSTRAINT FK_Life_Products FOREIGN KEY (Product_Key) REFERENCES Dim_Products (Product_Key)
);
