-- ====================================================================
-- СХЕМА ОПЕРАЦИОННОЙ БАЗЫ ДАННЫХ (OLTP) ДЛЯ POSTGRESQL (EcoOutils 2.0)
-- ====================================================================

-- 01 Справочник стран
CREATE TABLE Countries (
    Country_ID INT NOT NULL,
    Country_Code VARCHAR(2) NOT NULL,
    Country_Name VARCHAR(50) NOT NULL,
    Currency VARCHAR(3) DEFAULT 'EUR' NOT NULL,
    Is_Active BOOLEAN DEFAULT TRUE NOT NULL,
    CONSTRAINT PK_Countries PRIMARY KEY (Country_ID),
    CONSTRAINT UQ_Country_Code UNIQUE (Country_Code)
);

-- 02 Профили пользователей (GDPR Compliant: имена и почта шифруются в BYTEA)
CREATE TABLE Users (
    User_ID INT NOT NULL,
    User_Name BYTEA NOT NULL,
    Email BYTEA NOT NULL,
    Country_ID INT NOT NULL,
    Registration_Date DATE NOT NULL,
    Is_Anonymized BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT PK_Users PRIMARY KEY (User_ID),
    CONSTRAINT FK_Users_Countries FOREIGN KEY (Country_ID) REFERENCES Countries (Country_ID) ON DELETE RESTRICT
);

-- 03 Справочник категорий техники
CREATE TABLE Categories (
    Category_ID INT NOT NULL,
    Category_Name VARCHAR(50) NOT NULL,
    Base_Wear_Rate DECIMAL(5,2) NOT NULL,
    CONSTRAINT PK_Categories PRIMARY KEY (Category_ID),
    CONSTRAINT CHK_Base_Wear_Rate CHECK (Base_Wear_Rate >= 0.00 AND Base_Wear_Rate <= 100.00)
);

-- 04 Конкретные экземпляры устройств
CREATE TABLE Products (
    Product_ID INT NOT NULL,
    Owner_ID INT NOT NULL,
    Category_ID INT NOT NULL,
    Brand VARCHAR(50) NOT NULL,
    Model VARCHAR(50) NOT NULL,
    Manufacture_Year INT NOT NULL,
    CONSTRAINT PK_Products PRIMARY KEY (Product_ID),
    CONSTRAINT FK_Products_Users FOREIGN KEY (Owner_ID) REFERENCES Users (User_ID) ON DELETE CASCADE,
    CONSTRAINT FK_Products_Categories FOREIGN KEY (Category_ID) REFERENCES Categories (Category_ID) ON DELETE RESTRICT,
    CONSTRAINT CHK_Manufacture_Year CHECK (Manufacture_Year >= 1990 AND Manufacture_Year <= EXTRACT(YEAR FROM CURRENT_DATE))
);

-- 05 Цифровые паспорта продуктов ЕС (DPP)
CREATE TABLE Digital_Product_Passports (
    Passport_ID INT NOT NULL,
    Product_ID INT NOT NULL,
    DPP_Global_Registry_ID VARCHAR(100) NOT NULL,
    Material_Recyclability_Pct DECIMAL(5,2) NOT NULL,
    Carbon_Footprint_Mfg DECIMAL(10,2) NOT NULL,
    CONSTRAINT PK_Digital_Product_Passports PRIMARY KEY (Passport_ID),
    CONSTRAINT UQ_DPP_Product UNIQUE (Product_ID),
    CONSTRAINT UQ_DPP_Registry UNIQUE (DPP_Global_Registry_ID),
    CONSTRAINT FK_DPP_Products FOREIGN KEY (Product_ID) REFERENCES Products (Product_ID) ON DELETE CASCADE
);

-- 06 Справочник базовых материалов
CREATE TABLE Materials (
    Material_ID INT NOT NULL,
    Material_Name VARCHAR(50) NOT NULL,
    Toxicity_Class VARCHAR(20) NOT NULL,
    CONSTRAINT PK_Materials PRIMARY KEY (Material_ID)
);

-- 07 Состав материалов гаджета (Many-to-Many в OLTP)
CREATE TABLE Product_Materials (
    Product_ID INT NOT NULL,
    Material_ID INT NOT NULL,
    Composition_Pct DECIMAL(5,2) NOT NULL,
    CONSTRAINT PK_Product_Materials PRIMARY KEY (Product_ID, Material_ID),
    CONSTRAINT FK_ProdMat_Products FOREIGN KEY (Product_ID) REFERENCES Products (Product_ID) ON DELETE CASCADE,
    CONSTRAINT FK_ProdMat_Materials FOREIGN KEY (Material_ID) REFERENCES Materials (Material_ID) ON DELETE RESTRICT,
    CONSTRAINT CHK_ProdMat_Pct CHECK (Composition_Pct > 0.00 AND Composition_Pct <= 100.00)
);

-- 08 Справочник национальных регуляций
CREATE TABLE National_Regulations (
    Regulation_ID INT NOT NULL,
    Country_ID INT NOT NULL,
    Metric_Name VARCHAR(100) NOT NULL,
    Score_Type VARCHAR(20) NOT NULL,
    Weight_In_EU_Index DECIMAL(3,2) NOT NULL,
    CONSTRAINT PK_National_Regulations PRIMARY KEY (Regulation_ID),
    CONSTRAINT FK_Regulations_Countries FOREIGN KEY (Country_ID) REFERENCES Countries (Country_ID) ON DELETE RESTRICT
);

-- 09 Национальные оценки устройств
CREATE TABLE Product_Regulatory_Scores (
    Record_ID INT NOT NULL,
    Product_ID INT NOT NULL,
    Regulation_ID INT NOT NULL,
    Metric_Value_String VARCHAR(50) NOT NULL,
    Last_Assessment_Date DATE NOT NULL,
    CONSTRAINT PK_Product_Regulatory_Scores PRIMARY KEY (Record_ID),
    CONSTRAINT UQ_Product_Regulation UNIQUE (Product_ID, Regulation_ID),
    CONSTRAINT FK_Scores_Products FOREIGN KEY (Product_ID) REFERENCES Products (Product_ID) ON DELETE CASCADE,
    CONSTRAINT FK_Scores_Regulations FOREIGN KEY (Regulation_ID) REFERENCES National_Regulations (Regulation_ID) ON DELETE RESTRICT
);

-- 10 Журнал транзакций шеринга (Финтех-модификация)
CREATE TABLE Rentals (
    Rental_ID INT NOT NULL,
    Product_ID INT NOT NULL,
    Renter_ID INT NOT NULL,
    Start_Date TIMESTAMP NOT NULL,
    End_Date TIMESTAMP NOT NULL,
    Rental_Status VARCHAR(20) NOT NULL,
    Rental_Fee_Local DECIMAL(10,2) DEFAULT 0.00 NOT NULL,
    Currency_Code VARCHAR(3) DEFAULT 'EUR' NOT NULL,
    CONSTRAINT PK_Rentals PRIMARY KEY (Rental_ID),
    CONSTRAINT FK_Rentals_Products FOREIGN KEY (Product_ID) REFERENCES Products (Product_ID) ON DELETE RESTRICT,
    CONSTRAINT FK_Rentals_Users FOREIGN KEY (Renter_ID) REFERENCES Users (User_ID) ON DELETE RESTRICT
);

-- 11 Журнал фиксации износа
CREATE TABLE Wear_Logs (
    Log_ID INT NOT NULL,
    Rental_ID INT NOT NULL,
    Wear_Added_Pct DECIMAL(5,2) NOT NULL,
    Current_Total_Wear DECIMAL(5,2) NOT NULL,
    Log_Date TIMESTAMP NOT NULL,
    CONSTRAINT PK_Wear_Logs PRIMARY KEY (Log_ID),
    CONSTRAINT FK_Wear_Logs_Rentals FOREIGN KEY (Rental_ID) REFERENCES Rentals (Rental_ID) ON DELETE CASCADE
);

-- 12 Журнал технического обслуживания
CREATE TABLE Maintenance_Logs (
    Maintenance_ID INT NOT NULL,
    Product_ID INT NOT NULL,
    Service_Country_ID INT NOT NULL,
    Maintenance_Type VARCHAR(50) NOT NULL,
    Spare_Parts_Origin VARCHAR(50) NOT NULL,
    Maintenance_Date DATE NOT NULL,
    CONSTRAINT PK_Maintenance_Logs PRIMARY KEY (Maintenance_ID),
    CONSTRAINT FK_Maintenance_Products FOREIGN KEY (Product_ID) REFERENCES Products (Product_ID) ON DELETE CASCADE,
    CONSTRAINT FK_Maintenance_Countries FOREIGN KEY (Service_Country_ID) REFERENCES Countries (Country_ID) ON DELETE RESTRICT
);

-- 13 Экологические бонусы пользователей
CREATE TABLE Eco_Bonuses (
    Bonus_ID INT NOT NULL,
    User_ID INT NOT NULL,
    Rental_ID INT NOT NULL,
    CO2_Saved_Kg DECIMAL(8,2) NOT NULL,
    Points_Earned INT NOT NULL,
    Calculation_Date TIMESTAMP NOT NULL,
    CONSTRAINT PK_Eco_Bonuses PRIMARY KEY (Bonus_ID),
    CONSTRAINT FK_Bonuses_Users FOREIGN KEY (User_ID) REFERENCES Users (User_ID) ON DELETE CASCADE,
    CONSTRAINT FK_Bonuses_Rentals FOREIGN KEY (Rental_ID) REFERENCES Rentals (Rental_ID) ON DELETE CASCADE
);

-- 14 Справочник языков локализации (i18n)
CREATE TABLE Languages (
    Language_Code VARCHAR(5) NOT NULL,
    Language_Name VARCHAR(50) NOT NULL,
    Is_RTL BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT PK_Languages PRIMARY KEY (Language_Code)
);

-- 15 Таблица переводов категорий техники
CREATE TABLE Category_Translations (
    Category_ID INT NOT NULL,
    Language_Code VARCHAR(5) NOT NULL,
    Translated_Name VARCHAR(150) NOT NULL,
    CONSTRAINT PK_Category_Translations PRIMARY KEY (Category_ID, Language_Code),
    CONSTRAINT FK_CatTrans_Categories FOREIGN KEY (Category_ID) REFERENCES Categories (Category_ID) ON DELETE CASCADE,
    CONSTRAINT FK_CatTrans_Languages FOREIGN KEY (Language_Code) REFERENCES Languages (Language_Code) ON DELETE RESTRICT
);

-- 16 Ежедневные котировки валют
CREATE TABLE Currency_Exchange_Rates (
    Rate_ID INT NOT NULL,
    Currency_Code VARCHAR(3) NOT NULL,
    Exchange_Rate DECIMAL(10,4) NOT NULL,
    Rate_Date DATE NOT NULL,
    CONSTRAINT PK_Currency_Exchange_Rates PRIMARY KEY (Rate_ID),
    CONSTRAINT UQ_Currency_Date UNIQUE (Currency_Code, Rate_Date)
);

-- ====================================================================
-- ХРАНИМЫЕ ПРОЦЕДУРЫ И КОМПЛАЕНС (GDPR)
-- ====================================================================

-- Процедура анонимизации данных по ст. 17 GDPR (Право на забвение)
CREATE OR REPLACE PROCEDURE Anonymize_User(target_user_id INT)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE Users
    SET 
        User_Name = ('Anonymized_' || target_user_id)::bytea,
        Email = ('anon_' || target_user_id || '@ecooutils.eu')::bytea,
        Is_Anonymized = TRUE
    WHERE User_ID = target_user_id;
END;
$$;
