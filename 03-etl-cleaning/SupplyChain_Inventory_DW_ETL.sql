/*==============================================================================
  SupplyChain_Inventory_DW_ETL.sql
  Full ETL for the Supply Chain Inventory project (Task 3).

  What this script does (re-runnable from the top, in one go):
    0. Creates the database SupplyChain_Inventory_DW (if it does not exist)
    1. Creates the staging tables and loads the 7 raw CSV files (BULK INSERT)
    2. Creates two helper functions (safe date parsing, proper-case text)
    3. Creates the cleaned tables (schema clean) with proper data types
    4. Cleans the data; flags Duplicate records (identical rows), Conflict
       records (same business key, different values) and invalid dates
    5. Creates the star schema (Dim_Product, Dim_Warehouse, Dim_Supplier,
       Dim_Date, Fact_Operations) with primary and foreign keys and loads it
       from trusted ('Original') records only
    6. Builds the five report tables (Report_Product_Summary,
       Report_Warehouse_Summary, Report_Comprehensive_Product,
       Report_Sales_Status, Report_Data_Quality)
    7. Prints verification results (row accounting, fact reconciliation,
       dimension key validation, conflict listings)

  RECORD FLAGS (clean.* tables, column Record_Flag)
    Original  = the one trusted record for its business key
    Duplicate = exact copy of another record (every column identical)
    Conflict  = the same business key occurs with different values.
                Conflict_Fields lists the columns that differ. Conflict
                records are kept and flagged, never deleted, but they are not
                loaded into the dimensions or the fact table.
  Business keys: product_id, warehouse_id, supplier_id, inventory_id,
                 order_id (one line per order), po_id, return_id.

  INTENTIONAL DROP / CREATE (this is what makes the script re-runnable):
    The script never drops the database or touches the raw CSV files. On every
    run it drops and re-creates: staging.*, clean.*, dbo.Dim_*,
    dbo.Fact_Operations, the five dbo.Report_* tables, dbo.vw_Current_Stock
    and the two helper functions. It also sets the database recovery model to
    SIMPLE (section 0); remove that line if you do not want it.

  BEFORE RUNNING: set @RawPath in section 1 to the folder that holds the
  seven *_raw.csv files (default: C:\SupplyChain\Raw_Data\).
  Requires SQL Server 2017 or later (BULK INSERT ... FORMAT = 'CSV',
  STRING_AGG, DROP ... IF EXISTS).
==============================================================================*/

/*------------------------------------------------------------------------------
  0. DATABASE
------------------------------------------------------------------------------*/
USE master;
GO

IF DB_ID(N'SupplyChain_Inventory_DW') IS NULL
    CREATE DATABASE SupplyChain_Inventory_DW;
GO

ALTER DATABASE SupplyChain_Inventory_DW SET RECOVERY SIMPLE;
GO

USE SupplyChain_Inventory_DW;
GO
IF SCHEMA_ID(N'staging') IS NULL EXEC (N'CREATE SCHEMA staging');
IF SCHEMA_ID(N'clean')   IS NULL EXEC (N'CREATE SCHEMA clean');
GO

/*------------------------------------------------------------------------------
  Drop everything that depends on the clean tables (so the script can re-run)
------------------------------------------------------------------------------*/
DROP TABLE IF EXISTS dbo.Fact_Operations;
DROP TABLE IF EXISTS dbo.Dim_Product;
DROP TABLE IF EXISTS dbo.Dim_Warehouse;
DROP TABLE IF EXISTS dbo.Dim_Supplier;
DROP TABLE IF EXISTS dbo.Dim_Date;
DROP TABLE IF EXISTS dbo.Report_Product_Summary;
DROP TABLE IF EXISTS dbo.Report_Warehouse_Summary;
DROP TABLE IF EXISTS dbo.Report_Comprehensive_Product;
DROP TABLE IF EXISTS dbo.Report_Sales_Status;
DROP TABLE IF EXISTS dbo.Report_Data_Quality;
DROP VIEW  IF EXISTS dbo.vw_Current_Stock;
GO

/*------------------------------------------------------------------------------
  1. STAGING TABLES + LOAD RAW CSV FILES
     Every staging column is text, because the raw data has mixed date
     formats, blanks and negative numbers.
------------------------------------------------------------------------------*/
DROP TABLE IF EXISTS staging.Inventory, staging.Products, staging.Warehouses,
                     staging.Sales_Orders, staging.Purchase_Orders,
                     staging.Returns, staging.Suppliers;

CREATE TABLE staging.Inventory (
    inventory_id VARCHAR(50), product_id VARCHAR(50), warehouse_id VARCHAR(50),
    [date] VARCHAR(50), stock_on_hand VARCHAR(50), reorder_point VARCHAR(50),
    safety_stock VARCHAR(50));

CREATE TABLE staging.Products (
    product_id VARCHAR(50), product_name VARCHAR(200), category VARCHAR(100),
    sub_category VARCHAR(100), unit_cost VARCHAR(50), unit_price VARCHAR(50),
    supplier_id VARCHAR(50));

CREATE TABLE staging.Warehouses (
    warehouse_id VARCHAR(50), warehouse_name VARCHAR(200),
    location VARCHAR(200), capacity VARCHAR(50));

CREATE TABLE staging.Sales_Orders (
    order_id VARCHAR(50), product_id VARCHAR(50), warehouse_id VARCHAR(50),
    customer_id VARCHAR(50), order_date VARCHAR(50), ship_date VARCHAR(50),
    delivery_date VARCHAR(50), quantity VARCHAR(50), status VARCHAR(50));

CREATE TABLE staging.Purchase_Orders (
    po_id VARCHAR(50), product_id VARCHAR(50), supplier_id VARCHAR(50),
    warehouse_id VARCHAR(50), order_date VARCHAR(50),
    expected_delivery_date VARCHAR(50), actual_delivery_date VARCHAR(50),
    quantity_ordered VARCHAR(50), quantity_received VARCHAR(50),
    status VARCHAR(50));

CREATE TABLE staging.Returns (
    return_id VARCHAR(50), order_id VARCHAR(50), product_id VARCHAR(50),
    return_date VARCHAR(50), reason VARCHAR(100), quantity VARCHAR(50));

CREATE TABLE staging.Suppliers (
    supplier_id VARCHAR(50), supplier_name VARCHAR(200), country VARCHAR(100),
    lead_time_days VARCHAR(50), reliability_score VARCHAR(50));
GO

DECLARE @RawPath NVARCHAR(260) = N'C:\SupplyChain\Raw_Data\';
DECLARE @Map TABLE (id INT IDENTITY(1,1), tbl SYSNAME, file_name NVARCHAR(100));
INSERT @Map (tbl, file_name) VALUES
    (N'staging.Inventory',       N'inventory_raw.csv'),
    (N'staging.Products',        N'products_raw.csv'),
    (N'staging.Warehouses',      N'warehouses_raw.csv'),
    (N'staging.Sales_Orders',    N'sales_orders_raw.csv'),
    (N'staging.Purchase_Orders', N'purchase_orders_raw.csv'),
    (N'staging.Returns',         N'returns_raw.csv'),
    (N'staging.Suppliers',       N'suppliers_raw.csv');

DECLARE @i INT = 1, @n INT = (SELECT COUNT(*) FROM @Map), @sql NVARCHAR(MAX);
WHILE @i <= @n
BEGIN
    SELECT @sql = N'BULK INSERT ' + tbl + N' FROM ''' + @RawPath + file_name
+ N''' WITH (FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'', ROWTERMINATOR = ''0x0a'', TABLOCK);'
FROM @Map WHERE id = @i;
    EXEC (@sql);
    SET @i = @i + 1;
END
GO

-- The row terminator is LF (0x0a). If a file was saved with Windows line endings (CRLF), a stray
-- CR stays at the end of the LAST column of every row; remove it so values stay clean.
UPDATE staging.Inventory       SET safety_stock       = REPLACE(safety_stock,       CHAR(13), '');
UPDATE staging.Products        SET supplier_id        = REPLACE(supplier_id,        CHAR(13), '');
UPDATE staging.Warehouses      SET capacity           = REPLACE(capacity,           CHAR(13), '');
UPDATE staging.Sales_Orders    SET status             = REPLACE(status,             CHAR(13), '');
UPDATE staging.Purchase_Orders SET status             = REPLACE(status,             CHAR(13), '');
UPDATE staging.Returns         SET quantity           = REPLACE(quantity,           CHAR(13), '');
UPDATE staging.Suppliers       SET reliability_score  = REPLACE(reliability_score,  CHAR(13), '');
GO

/*------------------------------------------------------------------------------
  2. HELPER FUNCTIONS
------------------------------------------------------------------------------*/
DROP FUNCTION IF EXISTS dbo.fn_ParseDate;
GO
-- Converts raw date text to DATE. It NEVER raises an error: blank text gives
-- NULL (missing), and text that is not a valid date also gives NULL. A value
-- that is non-blank but returns NULL is an INVALID date; the cleaning step flags
-- it (Invalid_Date = 1) and Report_Data_Quality counts it.
-- Supported formats (day and month may have 1 or 2 digits):
--   yyyy-mm-dd | yyyy/mm/dd     (a trailing time part is ignored)
--   dd-mm-yyyy                  dash: always day-first
--   dd/mm/yyyy | mm/dd/yyyy     slash: day-first when @SlashDayFirst = 1,
--                               month-first when 0
--   Mon d, yyyy | Mon dd, yyyy | Month d, yyyy
--                               e.g. Jan 1, 2018 | Jan 01, 2018 | January 1, 2018
-- Years outside 1900-2100 are treated as invalid. Which slash order applies was
-- checked per column against the raw data:
--   month-first : sales_orders.order_date, purchase_orders.order_date
--   day-first   : every other date column
CREATE FUNCTION dbo.fn_ParseDate (@s VARCHAR(50), @SlashDayFirst BIT)
RETURNS DATE
AS
BEGIN
    SET @s = NULLIF(LTRIM(RTRIM(@s)), '');
    IF @s IS NULL RETURN NULL;

    DECLARE @y INT, @m INT, @d INT, @mpos INT, @sep CHAR(1), @pos1 INT, @pos2 INT;
    DECLARE @p1 VARCHAR(50), @p2 VARCHAR(50), @p3 VARCHAR(50);

    -- ignore a time part: 'yyyy-mm-dd hh:mm:ss' or 'yyyy-mm-ddThh:mm:ss'
    IF LEN(@s) > 10 AND SUBSTRING(@s, 11, 1) IN (' ', 'T')
       AND LEFT(@s, 10) LIKE '[0-9][0-9][0-9][0-9][-/][0-9][0-9][-/][0-9][0-9]'
        SET @s = LEFT(@s, 10);

    IF @s LIKE '[A-Za-z]%'
    BEGIN
        -- month-name format: 'Mon d, yyyy'
        SET @pos1 = CHARINDEX(' ', @s);
        SET @pos2 = CHARINDEX(',', @s);
        IF @pos1 = 0 OR @pos2 <= @pos1 RETURN NULL;
        SET @p1 = RTRIM(LEFT(@s, @pos1 - 1));                                   -- month text
        SET @p2 = LTRIM(RTRIM(SUBSTRING(@s, @pos1 + 1, @pos2 - @pos1 - 1)));    -- day
        SET @p3 = LTRIM(RTRIM(SUBSTRING(@s, @pos2 + 1, 50)));                   -- year
        IF LEN(@p1) <> 3
           AND CHARINDEX(',' + UPPER(@p1) + ',',
                         ',JANUARY,FEBRUARY,MARCH,APRIL,MAY,JUNE,JULY,AUGUST,SEPTEMBER,OCTOBER,NOVEMBER,DECEMBER,') = 0
            RETURN NULL;
        SET @mpos = CHARINDEX(UPPER(LEFT(@p1, 3)) COLLATE Latin1_General_BIN2,
                              'JANFEBMARAPRMAYJUNJULAUGSEPOCTNOVDEC' COLLATE Latin1_General_BIN2);
        IF @mpos = 0 OR (@mpos - 1) % 3 <> 0 RETURN NULL;        -- must start on a month boundary
        SET @m = (@mpos + 2) / 3;
        IF @p2 NOT LIKE '[0-9]%' OR @p2 LIKE '%[^0-9]%' OR @p3 NOT LIKE '[0-9]%' OR @p3 LIKE '%[^0-9]%'
            RETURN NULL;
        SET @d = TRY_CAST(@p2 AS INT);
        SET @y = TRY_CAST(@p3 AS INT);
    END
    ELSE
    BEGIN
        -- numeric formats: split on the first two separators
        SET @sep = CASE WHEN @s LIKE '%/%' THEN '/' WHEN @s LIKE '%-%' THEN '-' ELSE NULL END;
        IF @sep IS NULL RETURN NULL;
        SET @pos1 = CHARINDEX(@sep, @s);
        SET @pos2 = CHARINDEX(@sep, @s, @pos1 + 1);
        IF @pos2 = 0 RETURN NULL;
        SET @p1 = LTRIM(RTRIM(SUBSTRING(@s, 1, @pos1 - 1)));
        SET @p2 = LTRIM(RTRIM(SUBSTRING(@s, @pos1 + 1, @pos2 - @pos1 - 1)));
        SET @p3 = LTRIM(RTRIM(SUBSTRING(@s, @pos2 + 1, 50)));
        IF @p1 NOT LIKE '[0-9]%' OR @p1 LIKE '%[^0-9]%'
           OR @p2 NOT LIKE '[0-9]%' OR @p2 LIKE '%[^0-9]%'
           OR @p3 NOT LIKE '[0-9]%' OR @p3 LIKE '%[^0-9]%'
            RETURN NULL;

        IF LEN(@p1) = 4
        BEGIN                                                    -- yyyy-mm-dd / yyyy/mm/dd
            SET @y = TRY_CAST(@p1 AS INT);
            SET @m = TRY_CAST(@p2 AS INT);
            SET @d = TRY_CAST(@p3 AS INT);
        END
        ELSE IF LEN(@p3) = 4
        BEGIN
            SET @y = TRY_CAST(@p3 AS INT);
            IF @sep = '-' OR @SlashDayFirst = 1
            BEGIN                                                -- day first
                SET @d = TRY_CAST(@p1 AS INT);
                SET @m = TRY_CAST(@p2 AS INT);
            END
            ELSE
            BEGIN                                                -- month first
                SET @m = TRY_CAST(@p1 AS INT);
                SET @d = TRY_CAST(@p2 AS INT);
            END
        END
        ELSE RETURN NULL;
    END

    IF @y IS NULL OR @m IS NULL OR @d IS NULL RETURN NULL;
    IF @y NOT BETWEEN 1900 AND 2100 OR @m NOT BETWEEN 1 AND 12 OR @d NOT BETWEEN 1 AND 31 RETURN NULL;

    -- TRY_CAST returns NULL for impossible dates such as 2018-02-30 (no error)
    RETURN TRY_CAST(CAST(@y AS CHAR(4)) + '-' + RIGHT('0' + CAST(@m AS VARCHAR(2)), 2)
                    + '-' + RIGHT('0' + CAST(@d AS VARCHAR(2)), 2) AS DATE);
END;
GO

DROP FUNCTION IF EXISTS dbo.fn_ProperCase;
GO
-- 'NO LONGER NEEDED', ' no longer needed ' -> 'No Longer Needed'
CREATE FUNCTION dbo.fn_ProperCase (@s VARCHAR(200))
RETURNS VARCHAR(200)
AS
BEGIN
    SET @s = LOWER(NULLIF(LTRIM(RTRIM(@s)), ''));
    IF @s IS NULL RETURN NULL;

    DECLARE @out VARCHAR(200) = '', @i INT = 1, @cap BIT = 1, @c CHAR(1);
    WHILE @i <= LEN(@s)
    BEGIN
        SET @c   = SUBSTRING(@s, @i, 1);
        SET @out = @out + CASE WHEN @cap = 1 THEN UPPER(@c) ELSE @c END;
        SET @cap = CASE WHEN @c IN (' ', '-', '/') THEN 1 ELSE 0 END;
        SET @i = @i + 1;
    END
    RETURN @out;
END;
GO

/*------------------------------------------------------------------------------
  3. CLEAN TABLES (schema clean) - proper data types
     Record_Flag: Original  = the one trusted record for its business key
                  Duplicate = exact copy of another record (every column identical)
                  Conflict  = the same business key appears with different values,
                              so none of the competing records can be trusted (4c)
     Conflict_Fields: the columns whose values differ between the competing
                  records of a Conflict key (NULL for Original / Duplicate)
     Invalid_Date: 1 when a non-blank date value could not be parsed (the date
                  is stored as NULL); present on the tables that have dates
------------------------------------------------------------------------------*/
DROP TABLE IF EXISTS clean.Inventory, clean.Products, clean.Warehouses,
                     clean.Sales_Orders, clean.Purchase_Orders,
                     clean.Returns, clean.Suppliers;

CREATE TABLE clean.Inventory (
    inventory_id VARCHAR(20) NOT NULL, product_id VARCHAR(10) NOT NULL,
    warehouse_id VARCHAR(10) NOT NULL, [date] DATE NULL,
    stock_on_hand INT NULL, reorder_point INT NULL, safety_stock INT NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_Inventory_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL,
    Invalid_Date BIT NOT NULL CONSTRAINT DF_clean_Inventory_InvDate DEFAULT 0);

CREATE TABLE clean.Products (
    product_id VARCHAR(10) NOT NULL, product_name NVARCHAR(100) NULL,
    category NVARCHAR(50) NULL, sub_category NVARCHAR(50) NULL,
    unit_cost DECIMAL(18,2) NULL, unit_price DECIMAL(18,2) NULL,
    supplier_id VARCHAR(10) NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_Products_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL);

CREATE TABLE clean.Warehouses (
    warehouse_id VARCHAR(10) NOT NULL, warehouse_name NVARCHAR(100) NULL,
    location NVARCHAR(100) NULL, capacity INT NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_Warehouses_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL);

CREATE TABLE clean.Sales_Orders (
    order_id VARCHAR(20) NOT NULL, product_id VARCHAR(10) NOT NULL,
    warehouse_id VARCHAR(10) NOT NULL, customer_id VARCHAR(20) NULL,
    order_date DATE NULL, ship_date DATE NULL, delivery_date DATE NULL,
    quantity INT NULL, status VARCHAR(20) NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_Sales_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL,
    Invalid_Date BIT NOT NULL CONSTRAINT DF_clean_Sales_InvDate DEFAULT 0);

CREATE TABLE clean.Purchase_Orders (
    po_id VARCHAR(20) NOT NULL, product_id VARCHAR(10) NOT NULL,
    supplier_id VARCHAR(10) NULL, warehouse_id VARCHAR(10) NOT NULL,
    order_date DATE NULL, expected_delivery_date DATE NULL,
    actual_delivery_date DATE NULL, quantity_ordered INT NULL,
    quantity_received INT NULL, status VARCHAR(20) NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_PO_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL,
    Invalid_Date BIT NOT NULL CONSTRAINT DF_clean_PO_InvDate DEFAULT 0);

CREATE TABLE clean.Returns (
    return_id VARCHAR(20) NOT NULL, order_id VARCHAR(20) NULL,
    product_id VARCHAR(10) NOT NULL, return_date DATE NULL,
    reason NVARCHAR(100) NULL, quantity INT NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_Returns_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL,
    Invalid_Date BIT NOT NULL CONSTRAINT DF_clean_Returns_InvDate DEFAULT 0);

CREATE TABLE clean.Suppliers (
    supplier_id VARCHAR(10) NOT NULL, supplier_name NVARCHAR(100) NULL,
    country NVARCHAR(50) NULL, lead_time_days INT NULL,
    reliability_score DECIMAL(3,2) NULL,
    Record_Flag VARCHAR(20) NOT NULL CONSTRAINT DF_clean_Suppliers_Flag DEFAULT 'Original',
    Conflict_Fields VARCHAR(200) NULL);
GO

/*------------------------------------------------------------------------------
  4. CLEANING
     - trim text, standardise case (category, sub_category, country, status, reason,
       warehouse_name)
     - convert dates to DATE
     - blank -> NULL; negative quantities / costs / lead times -> NULL
     - non-blank dates that cannot be parsed -> NULL and Invalid_Date = 1
     - rows without a required key are excluded from clean.* (they remain in
       staging.* and are counted in Report_Data_Quality as 'Rejected - Missing Key').
       Required keys: Products product_id | Warehouses warehouse_id |
       Suppliers supplier_id | Inventory inventory_id, product_id, warehouse_id |
       Sales_Orders order_id, product_id, warehouse_id |
       Purchase_Orders po_id, product_id, warehouse_id | Returns return_id, product_id
------------------------------------------------------------------------------*/
INSERT clean.Products (product_id, product_name, category, sub_category, unit_cost, unit_price, supplier_id)
SELECT NULLIF(LTRIM(RTRIM(s.product_id)), ''),
       NULLIF(LTRIM(RTRIM(s.product_name)), ''),
       dbo.fn_ProperCase(s.category),
       dbo.fn_ProperCase(s.sub_category),
       CASE WHEN c.cost  < 0 THEN NULL ELSE c.cost  END,
       CASE WHEN c.price < 0 THEN NULL ELSE c.price END,
       NULLIF(LTRIM(RTRIM(s.supplier_id)), '')
FROM staging.Products s
CROSS APPLY (SELECT TRY_CAST(NULLIF(LTRIM(RTRIM(s.unit_cost)),  '') AS DECIMAL(18,2)) AS cost,
                    TRY_CAST(NULLIF(LTRIM(RTRIM(s.unit_price)), '') AS DECIMAL(18,2)) AS price) c
WHERE NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NOT NULL;

INSERT clean.Warehouses (warehouse_id, warehouse_name, location, capacity)
SELECT NULLIF(LTRIM(RTRIM(s.warehouse_id)), ''),
       -- standardise case ('bengaluru dc' -> 'Bengaluru DC', 'CHENNAI DC' -> 'Chennai DC', 'Delhi NCR DC' stays)
       REPLACE(REPLACE(dbo.fn_ProperCase(s.warehouse_name), ' Dc', ' DC'), ' Ncr', ' NCR'),
       NULLIF(LTRIM(RTRIM(s.location)), ''),
       CASE WHEN c.cap < 0 THEN NULL ELSE c.cap END
FROM staging.Warehouses s
CROSS APPLY (SELECT TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.capacity)), '') AS DECIMAL(18,2)) AS INT) AS cap) c
WHERE NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NOT NULL;


INSERT clean.Suppliers
    (supplier_id, supplier_name, country, lead_time_days, reliability_score)
SELECT
    NULLIF(LTRIM(RTRIM(s.supplier_id)), ''),
    NULLIF(LTRIM(RTRIM(s.supplier_name)), ''),
    dbo.fn_ProperCase(s.country),
    CASE WHEN c.lead_days < 0 THEN NULL ELSE c.lead_days END,
    CASE WHEN c.rel < 0 OR c.rel > 1 THEN NULL ELSE c.rel END
FROM staging.Suppliers s
CROSS APPLY (
    SELECT
        TRY_CAST(
            TRY_CAST(NULLIF(LTRIM(RTRIM(s.lead_time_days)), '')
            AS DECIMAL(18,2)) AS INT
        ) AS lead_days,
        TRY_CAST(
            NULLIF(LTRIM(RTRIM(s.reliability_score)), '')
            AS DECIMAL(3,2)
        ) AS rel
) c
WHERE NULLIF(LTRIM(RTRIM(s.supplier_id)), '') IS NOT NULL;
INSERT clean.Inventory (inventory_id, product_id, warehouse_id, [date], stock_on_hand, reorder_point, safety_stock,
                       Invalid_Date)
SELECT NULLIF(LTRIM(RTRIM(s.inventory_id)), ''),
       NULLIF(LTRIM(RTRIM(s.product_id)), ''),
       NULLIF(LTRIM(RTRIM(s.warehouse_id)), ''),
       dbo.fn_ParseDate(s.[date], 1),
       CASE WHEN c.stock < 0 THEN NULL ELSE c.stock END,
       CASE WHEN c.rop   < 0 THEN NULL ELSE c.rop   END,
       CASE WHEN c.ss    < 0 THEN NULL ELSE c.ss    END,
       CASE WHEN (NULLIF(LTRIM(RTRIM(s.[date])), '') IS NOT NULL AND dbo.fn_ParseDate(s.[date], 1) IS NULL)
            THEN 1 ELSE 0 END
FROM staging.Inventory s
CROSS APPLY (SELECT TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.stock_on_hand)), '') AS DECIMAL(18,2)) AS INT) AS stock,
                    TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.reorder_point)), '') AS DECIMAL(18,2)) AS INT) AS rop,
                    TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.safety_stock)),  '') AS DECIMAL(18,2)) AS INT) AS ss) c
WHERE NULLIF(LTRIM(RTRIM(s.inventory_id)), '') IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.product_id)), '')   IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NOT NULL;

INSERT clean.Sales_Orders (order_id, product_id, warehouse_id, customer_id, order_date, ship_date, delivery_date, quantity, status,
                           Invalid_Date)
SELECT NULLIF(LTRIM(RTRIM(s.order_id)), ''),
       NULLIF(LTRIM(RTRIM(s.product_id)), ''),
       NULLIF(LTRIM(RTRIM(s.warehouse_id)), ''),
       NULLIF(LTRIM(RTRIM(s.customer_id)), ''),
       dbo.fn_ParseDate(s.order_date, 0),        -- slash dates are mm/dd/yyyy here
       dbo.fn_ParseDate(s.ship_date, 1),
       dbo.fn_ParseDate(s.delivery_date, 1),
       CASE WHEN c.qty < 0 THEN NULL ELSE c.qty END,
       dbo.fn_ProperCase(s.status),
       CASE WHEN (NULLIF(LTRIM(RTRIM(s.order_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.order_date, 0) IS NULL)
         OR (NULLIF(LTRIM(RTRIM(s.ship_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.ship_date, 1) IS NULL)
         OR (NULLIF(LTRIM(RTRIM(s.delivery_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.delivery_date, 1) IS NULL)
            THEN 1 ELSE 0 END
FROM staging.Sales_Orders s
CROSS APPLY (SELECT TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.quantity)), '') AS DECIMAL(18,2)) AS INT) AS qty) c
WHERE NULLIF(LTRIM(RTRIM(s.order_id)), '')   IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NOT NULL;

INSERT clean.Purchase_Orders (po_id, product_id, supplier_id, warehouse_id, order_date, expected_delivery_date,
                              actual_delivery_date, quantity_ordered, quantity_received, status, Invalid_Date)
SELECT NULLIF(LTRIM(RTRIM(s.po_id)), ''),
       NULLIF(LTRIM(RTRIM(s.product_id)), ''),
       NULLIF(LTRIM(RTRIM(s.supplier_id)), ''),
       NULLIF(LTRIM(RTRIM(s.warehouse_id)), ''),
       dbo.fn_ParseDate(s.order_date, 0),        -- slash dates are mm/dd/yyyy here
       dbo.fn_ParseDate(s.expected_delivery_date, 1),
       dbo.fn_ParseDate(s.actual_delivery_date, 1),
       CASE WHEN c.q_ord < 0 THEN NULL ELSE c.q_ord END,
       CASE WHEN c.q_rec < 0 THEN NULL ELSE c.q_rec END,
       dbo.fn_ProperCase(s.status),
       CASE WHEN (NULLIF(LTRIM(RTRIM(s.order_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.order_date, 0) IS NULL)
         OR (NULLIF(LTRIM(RTRIM(s.expected_delivery_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.expected_delivery_date, 1) IS NULL)
         OR (NULLIF(LTRIM(RTRIM(s.actual_delivery_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.actual_delivery_date, 1) IS NULL)
            THEN 1 ELSE 0 END
FROM staging.Purchase_Orders s
CROSS APPLY (SELECT TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.quantity_ordered)),  '') AS DECIMAL(18,2)) AS INT) AS q_ord,
                    TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.quantity_received)), '') AS DECIMAL(18,2)) AS INT) AS q_rec) c
WHERE NULLIF(LTRIM(RTRIM(s.po_id)), '')      IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NOT NULL;

INSERT clean.Returns (return_id, order_id, product_id, return_date, reason, quantity, Invalid_Date)
SELECT NULLIF(LTRIM(RTRIM(s.return_id)), ''),
       NULLIF(LTRIM(RTRIM(s.order_id)), ''),
       NULLIF(LTRIM(RTRIM(s.product_id)), ''),
       dbo.fn_ParseDate(s.return_date, 1),
       dbo.fn_ProperCase(s.reason),
       CASE WHEN c.qty < 0 THEN NULL ELSE c.qty END,
       CASE WHEN (NULLIF(LTRIM(RTRIM(s.return_date)), '') IS NOT NULL AND dbo.fn_ParseDate(s.return_date, 1) IS NULL)
            THEN 1 ELSE 0 END
FROM staging.Returns s
CROSS APPLY (SELECT TRY_CAST(TRY_CAST(NULLIF(LTRIM(RTRIM(s.quantity)), '') AS DECIMAL(18,2)) AS INT) AS qty) c
WHERE NULLIF(LTRIM(RTRIM(s.return_id)), '')  IS NOT NULL
  AND NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NOT NULL;
GO

/*------------------------------------------------------------------------------
  4b. FLAG DUPLICATES
      Identical rows (same values in every column after cleaning): the first
      copy stays 'Original', the other copies become 'Duplicate'.
------------------------------------------------------------------------------*/
;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY product_id, product_name, category, sub_category,
                                           unit_cost, unit_price, supplier_id ORDER BY (SELECT NULL)) AS rn
    FROM clean.Products)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;

;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY warehouse_id, warehouse_name, location, capacity
                                           ORDER BY (SELECT NULL)) AS rn
    FROM clean.Warehouses)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;

;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY supplier_id, supplier_name, country, lead_time_days,
                                           reliability_score ORDER BY (SELECT NULL)) AS rn
    FROM clean.Suppliers)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;

;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY inventory_id, product_id, warehouse_id, [date],
                                           stock_on_hand, reorder_point, safety_stock ORDER BY (SELECT NULL)) AS rn
    FROM clean.Inventory)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;

;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY order_id, product_id, warehouse_id, customer_id, order_date,
                                           ship_date, delivery_date, quantity, status ORDER BY (SELECT NULL)) AS rn
    FROM clean.Sales_Orders)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;

;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY po_id, product_id, supplier_id, warehouse_id, order_date,
                                           expected_delivery_date, actual_delivery_date, quantity_ordered,
                                           quantity_received, status ORDER BY (SELECT NULL)) AS rn
    FROM clean.Purchase_Orders)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;

;WITH d AS (
    SELECT Record_Flag, ROW_NUMBER() OVER (PARTITION BY return_id, order_id, product_id, return_date, reason, quantity
                                           ORDER BY (SELECT NULL)) AS rn
    FROM clean.Returns)
UPDATE d SET Record_Flag = CASE WHEN rn = 1 THEN 'Original' ELSE 'Duplicate' END;
GO

/*------------------------------------------------------------------------------
  4c. FLAG CONFLICTS (rule-based, built on the actual values; nothing hard-coded)
      After 4b, every row still flagged 'Original' differs from every other
      'Original' row in at least one column. So when a business key still occurs
      on more than one 'Original' row, that key has DIFFERENT values in different
      rows = a genuine conflict (exact copies were already set aside as
      'Duplicate'). Every competing row is flagged 'Conflict' and
      Conflict_Fields records which columns differ: a column counts as
      different when it has more than one distinct value, or when a value is
      missing in one row and present in another. Because the differing columns
      are measured, no conflict is ever labelled with a field it does not have.
      Conflict rows are kept in clean.* (nothing is deleted); they are never
      loaded into the dimensions or the fact table, and they are never
      aggregated as trusted data. Identical copies of a conflicting record keep
      the flag 'Duplicate'.
      Business keys: product_id, warehouse_id, supplier_id, inventory_id,
                     order_id (one line per order), po_id, return_id.
------------------------------------------------------------------------------*/
UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Products t
JOIN  (SELECT product_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT product_name) + CASE WHEN COUNT(product_name) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', product_name' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT category) + CASE WHEN COUNT(category) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', category' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT sub_category) + CASE WHEN COUNT(sub_category) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', sub_category' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT unit_cost) + CASE WHEN COUNT(unit_cost) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', unit_cost' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT unit_price) + CASE WHEN COUNT(unit_price) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', unit_price' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT supplier_id) + CASE WHEN COUNT(supplier_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', supplier_id' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Products
       WHERE  Record_Flag = 'Original'
       GROUP BY product_id
       HAVING COUNT(*) > 1) g ON g.product_id = t.product_id
WHERE  t.Record_Flag = 'Original';

UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Warehouses t
JOIN  (SELECT warehouse_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT warehouse_name) + CASE WHEN COUNT(warehouse_name) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', warehouse_name' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT location) + CASE WHEN COUNT(location) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', location' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT capacity) + CASE WHEN COUNT(capacity) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', capacity' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Warehouses
       WHERE  Record_Flag = 'Original'
       GROUP BY warehouse_id
       HAVING COUNT(*) > 1) g ON g.warehouse_id = t.warehouse_id
WHERE  t.Record_Flag = 'Original';

UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Suppliers t
JOIN  (SELECT supplier_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT supplier_name) + CASE WHEN COUNT(supplier_name) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', supplier_name' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT country) + CASE WHEN COUNT(country) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', country' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT lead_time_days) + CASE WHEN COUNT(lead_time_days) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', lead_time_days' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT reliability_score) + CASE WHEN COUNT(reliability_score) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', reliability_score' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Suppliers
       WHERE  Record_Flag = 'Original'
       GROUP BY supplier_id
       HAVING COUNT(*) > 1) g ON g.supplier_id = t.supplier_id
WHERE  t.Record_Flag = 'Original';

UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Inventory t
JOIN  (SELECT inventory_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT product_id) + CASE WHEN COUNT(product_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', product_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT warehouse_id) + CASE WHEN COUNT(warehouse_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', warehouse_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT [date]) + CASE WHEN COUNT([date]) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT stock_on_hand) + CASE WHEN COUNT(stock_on_hand) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', stock_on_hand' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT reorder_point) + CASE WHEN COUNT(reorder_point) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', reorder_point' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT safety_stock) + CASE WHEN COUNT(safety_stock) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', safety_stock' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Inventory
       WHERE  Record_Flag = 'Original'
       GROUP BY inventory_id
       HAVING COUNT(*) > 1) g ON g.inventory_id = t.inventory_id
WHERE  t.Record_Flag = 'Original';

UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Sales_Orders t
JOIN  (SELECT order_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT product_id) + CASE WHEN COUNT(product_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', product_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT warehouse_id) + CASE WHEN COUNT(warehouse_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', warehouse_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT customer_id) + CASE WHEN COUNT(customer_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', customer_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT order_date) + CASE WHEN COUNT(order_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', order_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT ship_date) + CASE WHEN COUNT(ship_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', ship_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT delivery_date) + CASE WHEN COUNT(delivery_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', delivery_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT quantity) + CASE WHEN COUNT(quantity) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', quantity' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT status) + CASE WHEN COUNT(status) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', status' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Sales_Orders
       WHERE  Record_Flag = 'Original'
       GROUP BY order_id
       HAVING COUNT(*) > 1) g ON g.order_id = t.order_id
WHERE  t.Record_Flag = 'Original';

UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Purchase_Orders t
JOIN  (SELECT po_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT product_id) + CASE WHEN COUNT(product_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', product_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT supplier_id) + CASE WHEN COUNT(supplier_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', supplier_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT warehouse_id) + CASE WHEN COUNT(warehouse_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', warehouse_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT order_date) + CASE WHEN COUNT(order_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', order_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT expected_delivery_date) + CASE WHEN COUNT(expected_delivery_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', expected_delivery_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT actual_delivery_date) + CASE WHEN COUNT(actual_delivery_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', actual_delivery_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT quantity_ordered) + CASE WHEN COUNT(quantity_ordered) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', quantity_ordered' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT quantity_received) + CASE WHEN COUNT(quantity_received) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', quantity_received' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT status) + CASE WHEN COUNT(status) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', status' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Purchase_Orders
       WHERE  Record_Flag = 'Original'
       GROUP BY po_id
       HAVING COUNT(*) > 1) g ON g.po_id = t.po_id
WHERE  t.Record_Flag = 'Original';

UPDATE t
SET    t.Record_Flag     = 'Conflict',
       t.Conflict_Fields = g.Fields
FROM   clean.Returns t
JOIN  (SELECT return_id,
              ISNULL(STUFF(
                 CASE WHEN COUNT(DISTINCT order_id) + CASE WHEN COUNT(order_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', order_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT product_id) + CASE WHEN COUNT(product_id) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', product_id' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT return_date) + CASE WHEN COUNT(return_date) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', return_date' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT reason) + CASE WHEN COUNT(reason) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', reason' ELSE '' END +
                 CASE WHEN COUNT(DISTINCT quantity) + CASE WHEN COUNT(quantity) < COUNT(*) THEN 1 ELSE 0 END > 1
                      THEN ', quantity' ELSE '' END, 1, 2, ''), '(not determined)') AS Fields
       FROM   clean.Returns
       WHERE  Record_Flag = 'Original'
       GROUP BY return_id
       HAVING COUNT(*) > 1) g ON g.return_id = t.return_id
WHERE  t.Record_Flag = 'Original';
GO

/*------------------------------------------------------------------------------
  5. STAR SCHEMA
     The dimensions and the fact table are loaded from 'Original' records only.
     Duplicate and Conflict records stay in clean.* and can be traced there by
     their business key (Fact_Operations.Source_ID with Operation_Type =
     order_id / po_id / return_id / inventory_id of the matching clean table).
------------------------------------------------------------------------------*/
CREATE TABLE dbo.Dim_Product (
    Product_Key   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Product PRIMARY KEY,
    Product_ID    VARCHAR(10)   NOT NULL CONSTRAINT UQ_Dim_Product_ID UNIQUE,
    Product_Name  NVARCHAR(100) NULL,
    Category      NVARCHAR(50)  NULL,
    Sub_Category  NVARCHAR(50)  NULL,
    Unit_Cost     DECIMAL(18,2) NULL,
    Unit_Price    DECIMAL(18,2) NULL,
    Supplier_ID   VARCHAR(10)   NULL,
    Supplier_Name NVARCHAR(100) NULL
);

CREATE TABLE dbo.Dim_Warehouse (
    Warehouse_Key  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Warehouse PRIMARY KEY,
    Warehouse_ID   VARCHAR(10)   NOT NULL CONSTRAINT UQ_Dim_Warehouse_ID UNIQUE,
    Warehouse_Name NVARCHAR(100) NULL,
    City           NVARCHAR(100) NULL,
    [State]        NVARCHAR(100) NULL,
    Country        NVARCHAR(100) NULL,
    Capacity       INT NULL
);

CREATE TABLE dbo.Dim_Supplier (
    Supplier_Key      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Supplier PRIMARY KEY,
    Supplier_ID       VARCHAR(10)   NOT NULL CONSTRAINT UQ_Dim_Supplier_ID UNIQUE,
    Supplier_Name     NVARCHAR(100) NULL,
    Country           NVARCHAR(50)  NULL,
    Lead_Time_Days    INT           NULL,
    Reliability_Score DECIMAL(3,2)  NULL
);

CREATE TABLE dbo.Dim_Date (
    Date_Key   INT         NOT NULL CONSTRAINT PK_Dim_Date PRIMARY KEY,   -- yyyymmdd
    Full_Date  DATE        NOT NULL CONSTRAINT UQ_Dim_Date_Full UNIQUE,
    [Year]     SMALLINT    NOT NULL,
    [Quarter]  TINYINT     NOT NULL,
    [Month]    TINYINT     NOT NULL,
    Month_Name VARCHAR(20) NOT NULL,
    [Day]      TINYINT     NOT NULL
);

CREATE TABLE dbo.Fact_Operations (
    Operation_Key     BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Fact_Operations PRIMARY KEY,
    Operation_Type    VARCHAR(20) NOT NULL
        CONSTRAINT CK_Fact_Operation_Type CHECK (Operation_Type IN ('Sale','Purchase','Return','Inventory')),
    Source_ID         VARCHAR(20) NOT NULL,     -- order_id / po_id / return_id / inventory_id
    Product_Key       INT NOT NULL CONSTRAINT FK_Fact_Product   FOREIGN KEY REFERENCES dbo.Dim_Product(Product_Key),
    Warehouse_Key     INT NOT NULL CONSTRAINT FK_Fact_Warehouse FOREIGN KEY REFERENCES dbo.Dim_Warehouse(Warehouse_Key),
    Supplier_Key      INT NULL     CONSTRAINT FK_Fact_Supplier  FOREIGN KEY REFERENCES dbo.Dim_Supplier(Supplier_Key),  -- purchase orders only
    Date_Key          INT NOT NULL CONSTRAINT FK_Fact_Date      FOREIGN KEY REFERENCES dbo.Dim_Date(Date_Key),          -- order / return / snapshot date
    Delivery_Date_Key INT NULL     CONSTRAINT FK_Fact_Delivery  FOREIGN KEY REFERENCES dbo.Dim_Date(Date_Key),          -- sales: delivery date | purchase: ACTUAL delivery date
    Expected_Delivery_Date_Key INT NULL CONSTRAINT FK_Fact_Expected_Delivery FOREIGN KEY REFERENCES dbo.Dim_Date(Date_Key), -- purchase orders only
    Quantity          INT NULL,                 -- sold / ordered / returned units
    Quantity_Received INT NULL,                 -- purchase orders only
    Stock_On_Hand     INT NULL,                 -- inventory only
    Reorder_Point     INT NULL,                 -- inventory only
    Safety_Stock      INT NULL,                 -- inventory only
    Status            NVARCHAR(100) NULL,       -- order / PO status, or return reason for returns
    Record_Flag       VARCHAR(20) NOT NULL,     -- always 'Original' (conflicting records are not loaded)
    CONSTRAINT UQ_Fact_Source UNIQUE (Operation_Type, Source_ID)
);
GO

-- Guard: before any dimension is loaded, every dimension ID must be unique among
-- the trusted ('Original') rows. Step 4c guarantees this; the check stops this
-- batch (no dimension is loaded) if it ever fails.
IF EXISTS (SELECT 1 FROM clean.Products   WHERE Record_Flag = 'Original' GROUP BY product_id   HAVING COUNT(*) > 1)
OR EXISTS (SELECT 1 FROM clean.Warehouses WHERE Record_Flag = 'Original' GROUP BY warehouse_id HAVING COUNT(*) > 1)
OR EXISTS (SELECT 1 FROM clean.Suppliers  WHERE Record_Flag = 'Original' GROUP BY supplier_id  HAVING COUNT(*) > 1)
    ;THROW 50001, 'Dimension load stopped: an ID still has more than one trusted record.', 1;

-- Dim_Product: only IDs with exactly one trusted record are loaded from
-- clean.Products (conflicting product IDs are left out), then "unknown" members
-- for product IDs that appear in transactions but have no trusted product record
SET IDENTITY_INSERT dbo.Dim_Product ON;
INSERT dbo.Dim_Product (Product_Key, Product_ID, Product_Name) VALUES (-1, 'UNKNOWN', 'Unknown Product');
SET IDENTITY_INSERT dbo.Dim_Product OFF;

INSERT dbo.Dim_Product (Product_ID, Product_Name, Category, Sub_Category, Unit_Cost, Unit_Price, Supplier_ID, Supplier_Name)
SELECT p.product_id, p.product_name, p.category, p.sub_category, p.unit_cost, p.unit_price,
       p.supplier_id, s.supplier_name
FROM clean.Products p
LEFT JOIN clean.Suppliers s ON s.supplier_id = p.supplier_id AND s.Record_Flag = 'Original'
WHERE p.Record_Flag = 'Original';

INSERT dbo.Dim_Product (Product_ID, Product_Name)
SELECT DISTINCT x.product_id,
       CASE WHEN EXISTS (SELECT 1 FROM clean.Products c
                         WHERE c.product_id = x.product_id AND c.Record_Flag = 'Conflict')
            THEN 'Conflicting Product ID' ELSE 'Unknown Product' END
FROM (SELECT product_id FROM clean.Sales_Orders    WHERE Record_Flag = 'Original'
      UNION SELECT product_id FROM clean.Purchase_Orders WHERE Record_Flag = 'Original'
      UNION SELECT product_id FROM clean.Inventory       WHERE Record_Flag = 'Original'
      UNION SELECT product_id FROM clean.Returns         WHERE Record_Flag = 'Original') x
WHERE NOT EXISTS (SELECT 1 FROM dbo.Dim_Product d WHERE d.Product_ID = x.product_id);

-- Dim_Warehouse: only warehouse IDs with exactly one trusted record are loaded;
-- facts that point to a missing or conflicting warehouse use the UNKNOWN member (-1)
SET IDENTITY_INSERT dbo.Dim_Warehouse ON;
INSERT dbo.Dim_Warehouse (Warehouse_Key, Warehouse_ID, Warehouse_Name) VALUES (-1, 'UNKNOWN', 'Unknown Warehouse');
SET IDENTITY_INSERT dbo.Dim_Warehouse OFF;

-- Location text is split into City, State, Country:
--   'City, State, Country' -> three parts | 'City, State' -> Country defaults to India
--   'City, India' -> State NULL | 'City' -> State NULL, Country defaults to India
-- (all five distribution centres are in India); extra text after a third comma stays in Country
INSERT dbo.Dim_Warehouse (Warehouse_ID, Warehouse_Name, City, [State], Country, Capacity)
SELECT w.warehouse_id, w.warehouse_name,
       NULLIF(LTRIM(RTRIM(CASE WHEN b.c1 = 0 THEN a.loc ELSE LEFT(a.loc, b.c1 - 1) END)), ''),
       CASE WHEN b.c1 = 0 THEN NULL
            WHEN c.c2 = 0 THEN CASE WHEN UPPER(LTRIM(RTRIM(SUBSTRING(a.loc, b.c1 + 1, 200)))) = 'INDIA' THEN NULL
                                    ELSE NULLIF(LTRIM(RTRIM(SUBSTRING(a.loc, b.c1 + 1, 200))), '') END
            ELSE NULLIF(LTRIM(RTRIM(SUBSTRING(a.loc, b.c1 + 1, c.c2 - b.c1 - 1))), '') END,
       CASE WHEN c.c2 > 0 THEN ISNULL(NULLIF(LTRIM(RTRIM(SUBSTRING(a.loc, c.c2 + 1, 200))), ''), N'India')
            ELSE N'India' END,
       w.capacity
FROM clean.Warehouses w
CROSS APPLY (SELECT LTRIM(RTRIM(ISNULL(w.location, N''))) AS loc) a
CROSS APPLY (SELECT CHARINDEX(N',', a.loc) AS c1) b
CROSS APPLY (SELECT CASE WHEN b.c1 > 0 THEN CHARINDEX(N',', a.loc, b.c1 + 1) ELSE 0 END AS c2) c
WHERE w.Record_Flag = 'Original';

-- Dim_Supplier: only supplier IDs with exactly one trusted record are loaded;
-- purchase orders with a blank, missing or conflicting supplier use the UNKNOWN member (-1)
SET IDENTITY_INSERT dbo.Dim_Supplier ON;
INSERT dbo.Dim_Supplier (Supplier_Key, Supplier_ID, Supplier_Name) VALUES (-1, 'UNKNOWN', 'Unknown Supplier');
SET IDENTITY_INSERT dbo.Dim_Supplier OFF;

INSERT dbo.Dim_Supplier (Supplier_ID, Supplier_Name, Country, Lead_Time_Days, Reliability_Score)
SELECT supplier_id, supplier_name, country, lead_time_days, reliability_score
FROM clean.Suppliers WHERE Record_Flag = 'Original';

-- Dim_Date: one row per day from the first to the last date in the data
DECLARE @MinDate DATE, @MaxDate DATE;
SELECT @MinDate = MIN(d), @MaxDate = MAX(d)
FROM (SELECT MIN([date]) AS d FROM clean.Inventory
      UNION ALL SELECT MAX([date]) FROM clean.Inventory
      UNION ALL SELECT MIN(order_date) FROM clean.Sales_Orders
      UNION ALL SELECT MAX(order_date) FROM clean.Sales_Orders
      UNION ALL SELECT MIN(delivery_date) FROM clean.Sales_Orders
      UNION ALL SELECT MAX(delivery_date) FROM clean.Sales_Orders
      UNION ALL SELECT MIN(order_date) FROM clean.Purchase_Orders
      UNION ALL SELECT MAX(order_date) FROM clean.Purchase_Orders
      UNION ALL SELECT MIN(actual_delivery_date) FROM clean.Purchase_Orders
      UNION ALL SELECT MAX(actual_delivery_date) FROM clean.Purchase_Orders
      UNION ALL SELECT MIN(expected_delivery_date) FROM clean.Purchase_Orders
      UNION ALL SELECT MAX(expected_delivery_date) FROM clean.Purchase_Orders
      UNION ALL SELECT MIN(return_date) FROM clean.Returns
      UNION ALL SELECT MAX(return_date) FROM clean.Returns) x;

IF @MinDate IS NOT NULL            -- no valid date at all: leave Dim_Date empty instead of failing
BEGIN
;WITH Days AS (
    SELECT @MinDate AS d
    UNION ALL
    SELECT DATEADD(DAY, 1, d) FROM Days WHERE d < @MaxDate)
INSERT dbo.Dim_Date (Date_Key, Full_Date, [Year], [Quarter], [Month], Month_Name, [Day])
SELECT YEAR(d) * 10000 + MONTH(d) * 100 + DAY(d), d, YEAR(d), DATEPART(QUARTER, d), MONTH(d),
       CHOOSE(MONTH(d), 'January','February','March','April','May','June','July',
                        'August','September','October','November','December'),
       DAY(d)
FROM Days
OPTION (MAXRECURSION 0);
END
GO

-- Fact_Operations (trusted 'Original' records only; Duplicate and Conflict records are not loaded)
-- Guard: the unique key (Operation_Type, Source_ID) needs exactly one trusted
-- record per source ID. Step 4c guarantees it; this check stops the batch before
-- any fact row is loaded if it ever fails.
IF EXISTS (SELECT 1 FROM clean.Sales_Orders    WHERE Record_Flag = 'Original' GROUP BY order_id     HAVING COUNT(*) > 1)
OR EXISTS (SELECT 1 FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' GROUP BY po_id        HAVING COUNT(*) > 1)
OR EXISTS (SELECT 1 FROM clean.Returns         WHERE Record_Flag = 'Original' GROUP BY return_id    HAVING COUNT(*) > 1)
OR EXISTS (SELECT 1 FROM clean.Inventory       WHERE Record_Flag = 'Original' GROUP BY inventory_id HAVING COUNT(*) > 1)
    ;THROW 50002, 'Fact load stopped: a source ID still has more than one trusted record.', 1;
-- Original records whose primary date is missing or invalid cannot get a Date_Key
-- (required foreign key); they are not loaded and are counted in Report_Data_Quality.
INSERT dbo.Fact_Operations (Operation_Type, Source_ID, Product_Key, Warehouse_Key, Date_Key, Delivery_Date_Key,
                            Quantity, Status, Record_Flag)
SELECT 'Sale', s.order_id, ISNULL(dp.Product_Key, -1), ISNULL(dw.Warehouse_Key, -1),
       YEAR(s.order_date) * 10000 + MONTH(s.order_date) * 100 + DAY(s.order_date),
       CASE WHEN s.delivery_date IS NULL THEN NULL
            ELSE YEAR(s.delivery_date) * 10000 + MONTH(s.delivery_date) * 100 + DAY(s.delivery_date) END,
       s.quantity, s.status, s.Record_Flag
FROM clean.Sales_Orders s
LEFT JOIN dbo.Dim_Product   dp ON dp.Product_ID   = s.product_id
LEFT JOIN dbo.Dim_Warehouse dw ON dw.Warehouse_ID = s.warehouse_id
WHERE s.Record_Flag = 'Original' AND s.order_date IS NOT NULL;

INSERT dbo.Fact_Operations (Operation_Type, Source_ID, Product_Key, Warehouse_Key, Supplier_Key, Date_Key,
                            Delivery_Date_Key, Expected_Delivery_Date_Key,
                            Quantity, Quantity_Received, Status, Record_Flag)
SELECT 'Purchase', p.po_id, ISNULL(dp.Product_Key, -1), ISNULL(dw.Warehouse_Key, -1), ISNULL(ds.Supplier_Key, -1),
       YEAR(p.order_date) * 10000 + MONTH(p.order_date) * 100 + DAY(p.order_date),
       CASE WHEN p.actual_delivery_date IS NULL THEN NULL
            ELSE YEAR(p.actual_delivery_date) * 10000 + MONTH(p.actual_delivery_date) * 100 + DAY(p.actual_delivery_date) END,
       CASE WHEN p.expected_delivery_date IS NULL THEN NULL
            ELSE YEAR(p.expected_delivery_date) * 10000 + MONTH(p.expected_delivery_date) * 100 + DAY(p.expected_delivery_date) END,
       p.quantity_ordered, p.quantity_received, p.status, p.Record_Flag
FROM clean.Purchase_Orders p
LEFT JOIN dbo.Dim_Product   dp ON dp.Product_ID   = p.product_id
LEFT JOIN dbo.Dim_Warehouse dw ON dw.Warehouse_ID = p.warehouse_id
LEFT JOIN dbo.Dim_Supplier  ds ON ds.Supplier_ID  = p.supplier_id
WHERE p.Record_Flag = 'Original' AND p.order_date IS NOT NULL;

-- Returns have no warehouse column: take it from the original sales order
INSERT dbo.Fact_Operations (Operation_Type, Source_ID, Product_Key, Warehouse_Key, Date_Key, Quantity, Status, Record_Flag)
SELECT 'Return', r.return_id, ISNULL(dp.Product_Key, -1), ISNULL(dw.Warehouse_Key, -1),
       YEAR(r.return_date) * 10000 + MONTH(r.return_date) * 100 + DAY(r.return_date),
       r.quantity, r.reason, r.Record_Flag
FROM clean.Returns r
LEFT JOIN dbo.Dim_Product   dp ON dp.Product_ID = r.product_id
LEFT JOIN clean.Sales_Orders so ON so.order_id = r.order_id AND so.Record_Flag = 'Original'
LEFT JOIN dbo.Dim_Warehouse dw ON dw.Warehouse_ID = so.warehouse_id
WHERE r.Record_Flag = 'Original' AND r.return_date IS NOT NULL;

INSERT dbo.Fact_Operations (Operation_Type, Source_ID, Product_Key, Warehouse_Key, Date_Key,
                            Stock_On_Hand, Reorder_Point, Safety_Stock, Record_Flag)
SELECT 'Inventory', i.inventory_id, ISNULL(dp.Product_Key, -1), ISNULL(dw.Warehouse_Key, -1),
       YEAR(i.[date]) * 10000 + MONTH(i.[date]) * 100 + DAY(i.[date]),
       i.stock_on_hand, i.reorder_point, i.safety_stock, i.Record_Flag
FROM clean.Inventory i
LEFT JOIN dbo.Dim_Product   dp ON dp.Product_ID   = i.product_id
LEFT JOIN dbo.Dim_Warehouse dw ON dw.Warehouse_ID = i.warehouse_id
WHERE i.Record_Flag = 'Original' AND i.[date] IS NOT NULL;
GO

/*------------------------------------------------------------------------------
  6. REPORTS

  AGGREGATION RULES (what the reports really include):
   - Sales, purchase and return figures (Reports 1-4): Original records only.
     Duplicate and Conflict records are NOT aggregated; they are counted in
     Report_Data_Quality.
   - Stock figures (Reports 1-3): the latest inventory snapshot of each
     product + warehouse. Inventory Original AND Conflict records are READ to
     find that snapshot, only so that an unreliable snapshot can be detected.
     No quantity from an unreliable snapshot is ever added to a total.
   - The product lists (Reports 1 and 3) and the warehouse list (Report 2) also
     show IDs whose master record is in Conflict, labelled 'Conflicting Product
     ID' / 'Conflicting Warehouse ID'; no attribute is taken from the
     conflicting rows.

  vw_Current_Stock: one row per product + warehouse (latest snapshot date).
     Stock_Status = 'Stock Conflict'            the stock quantity is unreliable:
                       the stock is missing, the competing latest records
                       disagree, or the conflicting fields of a Conflict record
                       include stock_on_hand, product_id, warehouse_id or date
                       (or could not be determined). Current_Stock is NULL.
                    'Non-Stock Field Conflict'  the latest snapshot has a Conflict
                       record, but only in other fields (for example reorder_point
                       or safety_stock); the stock quantity itself is consistent.
                    'Clean'                     no conflict.
  Report totals: a product / warehouse total is NULL (never a partial sum) when
  any contributing snapshot is 'Stock Conflict', so a reported total never
  contains an unreliable quantity.
------------------------------------------------------------------------------*/
CREATE VIEW dbo.vw_Current_Stock
AS
WITH Max_Date AS (
    SELECT product_id, warehouse_id, MAX([date]) AS Max_Date
    FROM clean.Inventory
    WHERE Record_Flag IN ('Original', 'Conflict')
    GROUP BY product_id, warehouse_id
),
Latest AS (
    SELECT i.product_id, i.warehouse_id, i.stock_on_hand, i.Record_Flag,
           CASE WHEN i.stock_on_hand IS NULL THEN 1
                WHEN i.Record_Flag = 'Conflict'
                 AND (   i.Conflict_Fields IS NULL
                      OR i.Conflict_Fields LIKE '%stock_on_hand%'
                      OR i.Conflict_Fields LIKE '%product_id%'
                      OR i.Conflict_Fields LIKE '%warehouse_id%'
                      OR i.Conflict_Fields LIKE '%date%'
                      OR i.Conflict_Fields LIKE '%not determined%') THEN 1
                ELSE 0 END AS Stock_Unreliable
    FROM clean.Inventory i
    JOIN Max_Date m ON m.product_id = i.product_id AND m.warehouse_id = i.warehouse_id AND m.Max_Date = i.[date]
    WHERE i.Record_Flag IN ('Original', 'Conflict')
)
SELECT product_id, warehouse_id,
       CASE WHEN MAX(Stock_Unreliable) = 1 OR MIN(stock_on_hand) <> MAX(stock_on_hand) THEN NULL
            ELSE MAX(stock_on_hand) END AS Current_Stock,
       CASE WHEN MAX(Stock_Unreliable) = 1 OR MIN(stock_on_hand) <> MAX(stock_on_hand) THEN 'Stock Conflict'
            WHEN MAX(CASE WHEN Record_Flag = 'Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Non-Stock Field Conflict'
            ELSE 'Clean' END AS Stock_Status
FROM Latest
GROUP BY product_id, warehouse_id;
GO

-- Report 1: product summary
;WITH All_Product_IDs AS (
    SELECT product_id FROM clean.Products        WHERE Record_Flag IN ('Original', 'Conflict')
    UNION SELECT product_id FROM clean.Sales_Orders    WHERE Record_Flag = 'Original'
    UNION SELECT product_id FROM clean.Purchase_Orders WHERE Record_Flag = 'Original'
    UNION SELECT product_id FROM clean.Inventory       WHERE Record_Flag IN ('Original', 'Conflict')
    UNION SELECT product_id FROM clean.Returns         WHERE Record_Flag = 'Original'),
Master_Products AS (
    SELECT a.product_id,
           ISNULL(p.product_name,
                  CASE WHEN EXISTS (SELECT 1 FROM clean.Products c
                                    WHERE c.product_id = a.product_id AND c.Record_Flag = 'Conflict')
                       THEN 'Conflicting Product ID' ELSE 'Unknown Product' END) AS product_name
    FROM All_Product_IDs a
    LEFT JOIN clean.Products p ON p.product_id = a.product_id AND p.Record_Flag = 'Original'),
Current_Inventory AS (
    SELECT product_id,
           CASE WHEN MAX(CASE WHEN Stock_Status = 'Stock Conflict' THEN 1 ELSE 0 END) = 1 THEN NULL
                ELSE SUM(Current_Stock) END AS Total_Stock,
           CASE WHEN MAX(CASE WHEN Stock_Status = 'Stock Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Stock Conflict'
                WHEN MAX(CASE WHEN Stock_Status = 'Non-Stock Field Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Non-Stock Field Conflict'
                ELSE 'Clean' END AS Stock_Status
    FROM dbo.vw_Current_Stock GROUP BY product_id),
Sales_Summary AS (
    SELECT product_id, SUM(quantity) AS Total_Sales_Qty, COUNT(DISTINCT order_id) AS Total_Orders
    FROM clean.Sales_Orders WHERE Record_Flag = 'Original' GROUP BY product_id),
Returns_Summary AS (
    SELECT product_id, SUM(quantity) AS Total_Returned_Qty
    FROM clean.Returns WHERE Record_Flag = 'Original' GROUP BY product_id),
Purchase_Summary AS (
    SELECT product_id, COUNT(DISTINCT po_id) AS Total_Purchases, SUM(quantity_ordered) AS Total_Qty_Purchased
    FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' GROUP BY product_id)
SELECT m.product_id AS [Product ID], m.product_name AS [Product Name],
       inv.Total_Stock AS [Current Stock],
       ISNULL(inv.Stock_Status, 'No Inventory Record') AS [Stock Status],
       ISNULL(s.Total_Sales_Qty, 0)      AS [Total Sales Qty],
       ISNULL(s.Total_Orders, 0)         AS [Total Orders],
       ISNULL(r.Total_Returned_Qty, 0)   AS [Total Returned Qty],
       ISNULL(pur.Total_Purchases, 0)    AS [Total Purchases],
       ISNULL(pur.Total_Qty_Purchased, 0) AS [Total Qty Purchased]
INTO dbo.Report_Product_Summary
FROM Master_Products m
LEFT JOIN Current_Inventory inv ON inv.product_id = m.product_id
LEFT JOIN Sales_Summary s       ON s.product_id   = m.product_id
LEFT JOIN Returns_Summary r     ON r.product_id   = m.product_id
LEFT JOIN Purchase_Summary pur  ON pur.product_id = m.product_id;
GO

-- Report 2: warehouse summary
;WITH Master_Warehouses AS (
    SELECT DISTINCT warehouse_id FROM clean.Warehouses WHERE Record_Flag IN ('Original', 'Conflict')),
Inv_Sum AS (
    SELECT warehouse_id,
           CASE WHEN MAX(CASE WHEN Stock_Status = 'Stock Conflict' THEN 1 ELSE 0 END) = 1 THEN NULL
                ELSE SUM(Current_Stock) END AS Total_Stock,
           CASE WHEN MAX(CASE WHEN Stock_Status = 'Stock Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Stock Conflict'
                WHEN MAX(CASE WHEN Stock_Status = 'Non-Stock Field Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Non-Stock Field Conflict'
                ELSE 'Clean' END AS Stock_Status
    FROM dbo.vw_Current_Stock GROUP BY warehouse_id),
Sales_Sum AS (
    SELECT warehouse_id, SUM(quantity) AS Total_Sales_Qty, COUNT(DISTINCT order_id) AS Total_Orders
    FROM clean.Sales_Orders WHERE Record_Flag = 'Original' GROUP BY warehouse_id),
Pur_Sum AS (
    SELECT warehouse_id, COUNT(DISTINCT po_id) AS Total_Purchases
    FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' GROUP BY warehouse_id)
SELECT mw.warehouse_id AS [Warehouse ID],
       CASE WHEN w.warehouse_id IS NULL THEN 'Conflicting Warehouse ID' ELSE w.warehouse_name END AS [Warehouse Name],
       w.location AS [Location], w.capacity AS [Max Capacity],
       inv.Total_Stock AS [Total Stock On Hand],
       ISNULL(inv.Stock_Status, 'No Inventory Record') AS [Stock Status],
       ISNULL(s.Total_Sales_Qty, 0) AS [Total Items Sold],
       ISNULL(s.Total_Orders, 0)    AS [Total Sales Orders],
       ISNULL(pur.Total_Purchases, 0) AS [Total Purchase Orders]
INTO dbo.Report_Warehouse_Summary
FROM Master_Warehouses mw
LEFT JOIN clean.Warehouses w ON w.warehouse_id = mw.warehouse_id AND w.Record_Flag = 'Original'
LEFT JOIN Inv_Sum inv   ON inv.warehouse_id = mw.warehouse_id
LEFT JOIN Sales_Sum s   ON s.warehouse_id   = mw.warehouse_id
LEFT JOIN Pur_Sum pur   ON pur.warehouse_id = mw.warehouse_id;
GO

-- Report 3: comprehensive product report
;WITH All_Product_IDs AS (
    SELECT product_id FROM clean.Products        WHERE Record_Flag IN ('Original', 'Conflict')
    UNION SELECT product_id FROM clean.Sales_Orders    WHERE Record_Flag = 'Original'
    UNION SELECT product_id FROM clean.Purchase_Orders WHERE Record_Flag = 'Original'
    UNION SELECT product_id FROM clean.Inventory       WHERE Record_Flag IN ('Original', 'Conflict')
    UNION SELECT product_id FROM clean.Returns         WHERE Record_Flag = 'Original'),
Master_Products AS (
    SELECT a.product_id,
           ISNULL(p.product_name,
                  CASE WHEN EXISTS (SELECT 1 FROM clean.Products c
                                    WHERE c.product_id = a.product_id AND c.Record_Flag = 'Conflict')
                       THEN 'Conflicting Product ID' ELSE 'Unknown Product' END) AS product_name
    FROM All_Product_IDs a
    LEFT JOIN clean.Products p ON p.product_id = a.product_id AND p.Record_Flag = 'Original'),
Sales_Data AS (
    SELECT product_id, COUNT(DISTINCT order_id) AS Times_Ordered, SUM(quantity) AS Total_Qty_Sold
    FROM clean.Sales_Orders WHERE Record_Flag = 'Original' GROUP BY product_id),
Purchase_Count AS (
    SELECT product_id, COUNT(DISTINCT po_id) AS Times_Purchased
    FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' GROUP BY product_id),
Supplier_List AS (
    SELECT x.product_id, STRING_AGG(x.supplier_label, ', ') AS Suppliers_List
    FROM (SELECT po.product_id,
                 ISNULL(s.supplier_name,
                        CASE WHEN cs.supplier_id IS NOT NULL THEN 'Conflicting Supplier ID'
                             ELSE 'Unknown Supplier' END) AS supplier_label
          FROM (SELECT DISTINCT product_id, supplier_id FROM clean.Purchase_Orders WHERE Record_Flag = 'Original') po
          LEFT JOIN clean.Suppliers s ON s.supplier_id = po.supplier_id AND s.Record_Flag = 'Original'
          LEFT JOIN (SELECT DISTINCT supplier_id FROM clean.Suppliers WHERE Record_Flag = 'Conflict') cs
                 ON cs.supplier_id = po.supplier_id) x
    GROUP BY x.product_id),
Current_Inventory AS (
    SELECT product_id,
           CASE WHEN MAX(CASE WHEN Stock_Status = 'Stock Conflict' THEN 1 ELSE 0 END) = 1 THEN NULL
                ELSE SUM(Current_Stock) END AS Total_Stock,
           CASE WHEN MAX(CASE WHEN Stock_Status = 'Stock Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Stock Conflict'
                WHEN MAX(CASE WHEN Stock_Status = 'Non-Stock Field Conflict' THEN 1 ELSE 0 END) = 1 THEN 'Non-Stock Field Conflict'
                ELSE 'Clean' END AS Stock_Status
    FROM dbo.vw_Current_Stock GROUP BY product_id),
Warehouse_List AS (
    SELECT x.product_id, STRING_AGG(x.warehouse_name, ', ') AS Warehouses_List
    FROM (SELECT DISTINCT v.product_id,
                 ISNULL(w.warehouse_name,
                        CASE WHEN cw.warehouse_id IS NOT NULL THEN 'Conflicting Warehouse ID'
                             ELSE 'Unknown Warehouse' END) AS warehouse_name
          FROM dbo.vw_Current_Stock v
          LEFT JOIN clean.Warehouses w ON w.warehouse_id = v.warehouse_id AND w.Record_Flag = 'Original'
          LEFT JOIN (SELECT DISTINCT warehouse_id FROM clean.Warehouses WHERE Record_Flag = 'Conflict') cw
                 ON cw.warehouse_id = v.warehouse_id) x
    GROUP BY x.product_id),
Returns_Data AS (
    SELECT product_id, COUNT(DISTINCT return_id) AS Times_Returned, SUM(quantity) AS Total_Returned_Qty
    FROM clean.Returns WHERE Record_Flag = 'Original' GROUP BY product_id)
SELECT m.product_id AS [Product ID], m.product_name AS [Product Name],
       ISNULL(s.Times_Ordered, 0) AS [Times Ordered], ISNULL(s.Total_Qty_Sold, 0) AS [Total Qty Sold],
       ISNULL(pc.Times_Purchased, 0) AS [Times Purchased], ISNULL(sl.Suppliers_List, 'None') AS [Suppliers],
       inv.Total_Stock AS [Total Stock On Hand],
       ISNULL(inv.Stock_Status, 'No Inventory Record') AS [Stock Status],
       ISNULL(wl.Warehouses_List, 'None') AS [Warehouses],
       ISNULL(r.Times_Returned, 0) AS [Times Returned], ISNULL(r.Total_Returned_Qty, 0) AS [Total Returned Qty]
INTO dbo.Report_Comprehensive_Product
FROM Master_Products m
LEFT JOIN Sales_Data s          ON s.product_id   = m.product_id
LEFT JOIN Purchase_Count pc     ON pc.product_id  = m.product_id
LEFT JOIN Supplier_List sl      ON sl.product_id  = m.product_id
LEFT JOIN Current_Inventory inv ON inv.product_id = m.product_id
LEFT JOIN Warehouse_List wl     ON wl.product_id  = m.product_id
LEFT JOIN Returns_Data r        ON r.product_id   = m.product_id;
GO

-- Report 4: sales status (Original records only; Duplicate and Conflict records are excluded)
SELECT status AS [Order Status],
       COUNT(*)                 AS [Sales Records],
       COUNT(DISTINCT order_id) AS [Distinct Orders],
       SUM(quantity)            AS [Total Quantity Sold]
INTO dbo.Report_Sales_Status
FROM clean.Sales_Orders
WHERE Record_Flag = 'Original'
GROUP BY status;
GO

-- Report 5: data quality
-- One row per table and issue. How records are counted (no record is counted twice
-- in the same group; overlaps between groups are stated here):
--   Rejected - Missing Key     staging rows that lack a required key. They never reach clean.*,
--                              so they cannot appear in any other group.
--   Duplicate / Conflict       clean records by Record_Flag; a record has exactly one flag,
--                              so the two groups never overlap. Identical copies of a conflicting
--                              record are counted as Duplicate.
--   Invalid Date               clean records (any flag) with at least one unparseable date; this is an
--                              attribute of the record, so it overlaps Duplicate/Conflict.
--   Fact Load Exclusion        Original records not loaded into Fact_Operations because the primary
--                              date is NULL (missing or invalid); overlaps Invalid Date.
--   Orphan / Conflicting / Missing Optional Reference / Order Consistency
--                              Original records only, so they never overlap Duplicate or Conflict.
--                              Orphan = the referenced ID is absent from the target table;
--                              Conflicting Reference = the ID exists only as Conflict records.
--                              The groups are mutually exclusive for the same reference.
CREATE TABLE dbo.Report_Data_Quality (
    TableName      VARCHAR(30)  NOT NULL,
    IssueGroup     VARCHAR(40)  NOT NULL,
    IssueType      VARCHAR(120) NOT NULL,
    RecordCount    INT          NOT NULL,
    Counting_Basis VARCHAR(100) NOT NULL
);

INSERT dbo.Report_Data_Quality (TableName, IssueGroup, IssueType, RecordCount, Counting_Basis)
SELECT 'Products', 'Rejected - Missing Key', 'Missing required key (product_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Products s WHERE NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL
UNION ALL SELECT 'Warehouses', 'Rejected - Missing Key', 'Missing required key (warehouse_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Warehouses s WHERE NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL
UNION ALL SELECT 'Suppliers', 'Rejected - Missing Key', 'Missing required key (supplier_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Suppliers s WHERE NULLIF(LTRIM(RTRIM(s.supplier_id)), '') IS NULL
UNION ALL SELECT 'Inventory', 'Rejected - Missing Key', 'Missing required key (inventory_id, product_id, warehouse_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Inventory s WHERE NULLIF(LTRIM(RTRIM(s.inventory_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL
UNION ALL SELECT 'Sales Orders', 'Rejected - Missing Key', 'Missing required key (order_id, product_id, warehouse_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Sales_Orders s WHERE NULLIF(LTRIM(RTRIM(s.order_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL
UNION ALL SELECT 'Purchase Orders', 'Rejected - Missing Key', 'Missing required key (po_id, product_id, warehouse_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Purchase_Orders s WHERE NULLIF(LTRIM(RTRIM(s.po_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL
UNION ALL SELECT 'Returns', 'Rejected - Missing Key', 'Missing required key (return_id, product_id)', COUNT(*), 'Staging rows; never reach clean.*'
FROM staging.Returns s WHERE NULLIF(LTRIM(RTRIM(s.return_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL
UNION ALL SELECT 'Products', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Products WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Warehouses', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Warehouses WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Suppliers', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Suppliers WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Inventory', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Inventory WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Sales Orders', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Sales_Orders WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Purchase Orders', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Purchase_Orders WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Returns', 'Duplicate', 'Exact copy of another record (all columns identical)', COUNT(*), 'Clean records flagged Duplicate'
FROM clean.Returns WHERE Record_Flag = 'Duplicate'
UNION ALL SELECT 'Products', 'Conflict', 'Same product_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Products WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Warehouses', 'Conflict', 'Same warehouse_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Warehouses WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Suppliers', 'Conflict', 'Same supplier_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Suppliers WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Inventory', 'Conflict', 'Same inventory_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Inventory WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Sales Orders', 'Conflict', 'Same order_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Sales_Orders WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Purchase Orders', 'Conflict', 'Same po_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Purchase_Orders WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Returns', 'Conflict', 'Same return_id with different values', COUNT(*), 'Clean records flagged Conflict'
FROM clean.Returns WHERE Record_Flag = 'Conflict'
UNION ALL SELECT 'Inventory', 'Invalid Date', 'Non-blank date that could not be parsed (rows with at least one)', COUNT(*), 'Clean records, any flag; overlaps Duplicate/Conflict by design'
FROM clean.Inventory WHERE Invalid_Date = 1
UNION ALL SELECT 'Sales Orders', 'Invalid Date', 'Non-blank date that could not be parsed (rows with at least one)', COUNT(*), 'Clean records, any flag; overlaps Duplicate/Conflict by design'
FROM clean.Sales_Orders WHERE Invalid_Date = 1
UNION ALL SELECT 'Purchase Orders', 'Invalid Date', 'Non-blank date that could not be parsed (rows with at least one)', COUNT(*), 'Clean records, any flag; overlaps Duplicate/Conflict by design'
FROM clean.Purchase_Orders WHERE Invalid_Date = 1
UNION ALL SELECT 'Returns', 'Invalid Date', 'Non-blank date that could not be parsed (rows with at least one)', COUNT(*), 'Clean records, any flag; overlaps Duplicate/Conflict by design'
FROM clean.Returns WHERE Invalid_Date = 1
UNION ALL SELECT 'Sales Orders', 'Fact Load Exclusion', 'Original record not loaded: primary date missing or invalid', COUNT(*), 'Original records; may overlap Invalid Date'
FROM clean.Sales_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL
UNION ALL SELECT 'Purchase Orders', 'Fact Load Exclusion', 'Original record not loaded: primary date missing or invalid', COUNT(*), 'Original records; may overlap Invalid Date'
FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL
UNION ALL SELECT 'Returns', 'Fact Load Exclusion', 'Original record not loaded: primary date missing or invalid', COUNT(*), 'Original records; may overlap Invalid Date'
FROM clean.Returns WHERE Record_Flag = 'Original' AND return_date IS NULL
UNION ALL SELECT 'Inventory', 'Fact Load Exclusion', 'Original record not loaded: primary date missing or invalid', COUNT(*), 'Original records; may overlap Invalid Date'
FROM clean.Inventory WHERE Record_Flag = 'Original' AND [date] IS NULL
UNION ALL SELECT 'Products', 'Orphan Reference', 'Supplier ID not found in clean.Suppliers', COUNT(*), 'Original records'
FROM clean.Products s WHERE s.Record_Flag = 'Original' AND s.supplier_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clean.Suppliers x WHERE x.supplier_id = s.supplier_id)
UNION ALL SELECT 'Sales Orders', 'Orphan Reference', 'Product ID not found in clean.Products', COUNT(*), 'Original records'
FROM clean.Sales_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id)
UNION ALL SELECT 'Sales Orders', 'Orphan Reference', 'Warehouse ID not found in clean.Warehouses', COUNT(*), 'Original records'
FROM clean.Sales_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id)
UNION ALL SELECT 'Purchase Orders', 'Orphan Reference', 'Product ID not found in clean.Products', COUNT(*), 'Original records'
FROM clean.Purchase_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id)
UNION ALL SELECT 'Purchase Orders', 'Orphan Reference', 'Warehouse ID not found in clean.Warehouses', COUNT(*), 'Original records'
FROM clean.Purchase_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id)
UNION ALL SELECT 'Purchase Orders', 'Orphan Reference', 'Supplier ID not found in clean.Suppliers', COUNT(*), 'Original records'
FROM clean.Purchase_Orders s WHERE s.Record_Flag = 'Original' AND s.supplier_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clean.Suppliers x WHERE x.supplier_id = s.supplier_id)
UNION ALL SELECT 'Inventory', 'Orphan Reference', 'Product ID not found in clean.Products', COUNT(*), 'Original records'
FROM clean.Inventory s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id)
UNION ALL SELECT 'Inventory', 'Orphan Reference', 'Warehouse ID not found in clean.Warehouses', COUNT(*), 'Original records'
FROM clean.Inventory s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id)
UNION ALL SELECT 'Returns', 'Orphan Reference', 'Product ID not found in clean.Products', COUNT(*), 'Original records'
FROM clean.Returns s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id)
UNION ALL SELECT 'Returns', 'Orphan Reference', 'Sales Order ID not found in clean.Sales_Orders', COUNT(*), 'Original records'
FROM clean.Returns s WHERE s.Record_Flag = 'Original' AND s.order_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clean.Sales_Orders x WHERE x.order_id = s.order_id)
UNION ALL SELECT 'Products', 'Conflicting Reference', 'Supplier ID exists only as conflicting Supplier records', COUNT(*), 'Original records'
FROM clean.Products s WHERE s.Record_Flag = 'Original' AND s.supplier_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clean.Suppliers x WHERE x.supplier_id = s.supplier_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Suppliers x WHERE x.supplier_id = s.supplier_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Sales Orders', 'Conflicting Reference', 'Product ID exists only as conflicting Product records', COUNT(*), 'Original records'
FROM clean.Sales_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Sales Orders', 'Conflicting Reference', 'Warehouse ID exists only as conflicting Warehouse records', COUNT(*), 'Original records'
FROM clean.Sales_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Purchase Orders', 'Conflicting Reference', 'Product ID exists only as conflicting Product records', COUNT(*), 'Original records'
FROM clean.Purchase_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Purchase Orders', 'Conflicting Reference', 'Warehouse ID exists only as conflicting Warehouse records', COUNT(*), 'Original records'
FROM clean.Purchase_Orders s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Purchase Orders', 'Conflicting Reference', 'Supplier ID exists only as conflicting Supplier records', COUNT(*), 'Original records'
FROM clean.Purchase_Orders s WHERE s.Record_Flag = 'Original' AND s.supplier_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clean.Suppliers x WHERE x.supplier_id = s.supplier_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Suppliers x WHERE x.supplier_id = s.supplier_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Inventory', 'Conflicting Reference', 'Product ID exists only as conflicting Product records', COUNT(*), 'Original records'
FROM clean.Inventory s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Inventory', 'Conflicting Reference', 'Warehouse ID exists only as conflicting Warehouse records', COUNT(*), 'Original records'
FROM clean.Inventory s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Warehouses x WHERE x.warehouse_id = s.warehouse_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Returns', 'Conflicting Reference', 'Product ID exists only as conflicting Product records', COUNT(*), 'Original records'
FROM clean.Returns s WHERE s.Record_Flag = 'Original'
  AND NOT EXISTS (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Products x WHERE x.product_id = s.product_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Returns', 'Conflicting Reference', 'Sales Order ID exists only as conflicting Sales Order records', COUNT(*), 'Original records'
FROM clean.Returns s WHERE s.Record_Flag = 'Original' AND s.order_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM clean.Sales_Orders x WHERE x.order_id = s.order_id AND x.Record_Flag = 'Original')
  AND EXISTS     (SELECT 1 FROM clean.Sales_Orders x WHERE x.order_id = s.order_id AND x.Record_Flag = 'Conflict')
UNION ALL SELECT 'Products', 'Missing Optional Reference', 'Supplier ID is blank', COUNT(*), 'Original records'
FROM clean.Products WHERE Record_Flag = 'Original' AND supplier_id IS NULL
UNION ALL SELECT 'Purchase Orders', 'Missing Optional Reference', 'Supplier ID is blank', COUNT(*), 'Original records'
FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' AND supplier_id IS NULL
UNION ALL SELECT 'Returns', 'Missing Optional Reference', 'Sales Order ID is blank', COUNT(*), 'Original records'
FROM clean.Returns WHERE Record_Flag = 'Original' AND order_id IS NULL
UNION ALL SELECT 'Returns', 'Order Consistency', 'Return product differs from the product on its sales order', COUNT(*), 'Original records'
FROM clean.Returns r WHERE r.Record_Flag = 'Original'
  AND EXISTS     (SELECT 1 FROM clean.Sales_Orders s  WHERE s.order_id = r.order_id AND s.Record_Flag = 'Original')
  AND NOT EXISTS (SELECT 1 FROM clean.Sales_Orders s2 WHERE s2.order_id = r.order_id AND s2.product_id = r.product_id
                                                        AND s2.Record_Flag = 'Original');
GO

/*------------------------------------------------------------------------------
  7. VERIFICATION SUMMARY
     No expected values are hard-coded: every check compares the script's own
     counts with each other. 'OK' / 'MISMATCH' columns should all read 'OK'.
     Result set 1  : row accounting per table
                     Raw_Rows = Rejected_Missing_Key + all clean rows
                     (Original + Duplicate + Conflict)
     Result set 1b : sales order key check (one line per order_id)
                     Original rows + conflicting order_ids = distinct order_ids,
                     and no order_id may carry more than one product
     Result set 2  : fact reconciliation per operation type + a TOTAL row
                     Original source rows - rows with NULL primary date = Fact rows
     Result set 3  : dimension key validation (one record per business key)
     Result set 3b : purchase fact keys (expected delivery date and supplier)
     Result set 4  : Report_Data_Quality (rows with a count above 0)
     Result sets 5-7 : the conflicting records, with the columns that differ
------------------------------------------------------------------------------*/
-- 1. Row accounting
SELECT 'Products' AS TableName,
       (SELECT COUNT(*) FROM staging.Products)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Products s WHERE NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Products WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Products WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Products WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Products)
              = (SELECT COUNT(*) FROM staging.Products s WHERE NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Products)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check
UNION ALL
SELECT 'Warehouses' AS TableName,
       (SELECT COUNT(*) FROM staging.Warehouses)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Warehouses s WHERE NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Warehouses WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Warehouses WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Warehouses WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Warehouses)
              = (SELECT COUNT(*) FROM staging.Warehouses s WHERE NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Warehouses)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check
UNION ALL
SELECT 'Suppliers' AS TableName,
       (SELECT COUNT(*) FROM staging.Suppliers)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Suppliers s WHERE NULLIF(LTRIM(RTRIM(s.supplier_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Suppliers WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Suppliers WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Suppliers WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Suppliers)
              = (SELECT COUNT(*) FROM staging.Suppliers s WHERE NULLIF(LTRIM(RTRIM(s.supplier_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Suppliers)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check
UNION ALL
SELECT 'Inventory' AS TableName,
       (SELECT COUNT(*) FROM staging.Inventory)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Inventory s WHERE NULLIF(LTRIM(RTRIM(s.inventory_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Inventory)
              = (SELECT COUNT(*) FROM staging.Inventory s WHERE NULLIF(LTRIM(RTRIM(s.inventory_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Inventory)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check
UNION ALL
SELECT 'Sales Orders' AS TableName,
       (SELECT COUNT(*) FROM staging.Sales_Orders)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Sales_Orders s WHERE NULLIF(LTRIM(RTRIM(s.order_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Sales_Orders)
              = (SELECT COUNT(*) FROM staging.Sales_Orders s WHERE NULLIF(LTRIM(RTRIM(s.order_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Sales_Orders)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check
UNION ALL
SELECT 'Purchase Orders' AS TableName,
       (SELECT COUNT(*) FROM staging.Purchase_Orders)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Purchase_Orders s WHERE NULLIF(LTRIM(RTRIM(s.po_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Purchase_Orders)
              = (SELECT COUNT(*) FROM staging.Purchase_Orders s WHERE NULLIF(LTRIM(RTRIM(s.po_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.warehouse_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Purchase_Orders)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check
UNION ALL
SELECT 'Returns' AS TableName,
       (SELECT COUNT(*) FROM staging.Returns)                                               AS Raw_Rows,
       (SELECT COUNT(*) FROM staging.Returns s WHERE NULLIF(LTRIM(RTRIM(s.return_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL) AS Rejected_Missing_Key,
       (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original')                  AS Original_Rows,
       (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Duplicate')                 AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Conflict')                  AS Conflict_Rows,
       CASE WHEN (SELECT COUNT(*) FROM staging.Returns)
              = (SELECT COUNT(*) FROM staging.Returns s WHERE NULLIF(LTRIM(RTRIM(s.return_id)), '') IS NULL OR NULLIF(LTRIM(RTRIM(s.product_id)), '') IS NULL)
              + (SELECT COUNT(*) FROM clean.Returns)
                 THEN 'OK' ELSE 'MISMATCH' END                                            AS Accounting_Check;

-- 1b. Sales order key check: the model assumes ONE line per order_id.
--     Original_Rows + Conflicting_Order_IDs must equal Distinct_Order_IDs (every order_id has either
--     exactly one trusted row or is a conflict). Clean_Rows_All_Flags is larger than Distinct_Order_IDs
--     only because of Duplicate rows and the several rows of conflicting ids.
--     Order_IDs_With_Multiple_Products must be 0: if not, orders really have several product lines and
--     they are being flagged as Conflict and left out of Fact_Operations.
SELECT (SELECT COUNT(*) FROM clean.Sales_Orders)                                              AS Clean_Rows_All_Flags,
       (SELECT COUNT(DISTINCT order_id) FROM clean.Sales_Orders)                              AS Distinct_Order_IDs,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Duplicate')              AS Duplicate_Rows,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')               AS Original_Rows,
       (SELECT COUNT(DISTINCT order_id) FROM clean.Sales_Orders WHERE Record_Flag = 'Conflict') AS Conflicting_Order_IDs,
       (SELECT COUNT(*) FROM (SELECT order_id FROM clean.Sales_Orders
                              GROUP BY order_id HAVING COUNT(DISTINCT product_id) > 1) x)     AS Order_IDs_With_Multiple_Products,
       CASE WHEN (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')
               + (SELECT COUNT(DISTINCT order_id) FROM clean.Sales_Orders WHERE Record_Flag = 'Conflict')
               = (SELECT COUNT(DISTINCT order_id) FROM clean.Sales_Orders)
            THEN 'OK' ELSE 'MISMATCH' END                                                     AS One_Row_Per_Order_Check,
       CASE WHEN (SELECT COUNT(*) FROM (SELECT order_id FROM clean.Sales_Orders
                                        GROUP BY order_id HAVING COUNT(DISTINCT product_id) > 1) x) = 0
            THEN 'OK' ELSE 'REVIEW: multi-product orders' END                                 AS Multi_Product_Check;

-- 2. Fact reconciliation
SELECT 'Sale' AS Operation_Type,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')                           AS Original_Source_Rows,
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)    AS Excluded_Null_Date,
       (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Sale')                           AS Fact_Rows,
       CASE WHEN (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')
              - (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)
              = (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Sale')
            THEN 'OK' ELSE 'MISMATCH' END AS Reconciliation_Check
UNION ALL
SELECT 'Purchase',
       (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original'),
       (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL),
       (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Purchase'),
       CASE WHEN (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original')
              - (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)
              = (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Purchase')
            THEN 'OK' ELSE 'MISMATCH' END
UNION ALL
SELECT 'Return',
       (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original'),
       (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original' AND return_date IS NULL),
       (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Return'),
       CASE WHEN (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original')
              - (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original' AND return_date IS NULL)
              = (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Return')
            THEN 'OK' ELSE 'MISMATCH' END
UNION ALL
SELECT 'Inventory',
       (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original'),
       (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original' AND [date] IS NULL),
       (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Inventory'),
       CASE WHEN (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original')
              - (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original' AND [date] IS NULL)
              = (SELECT COUNT(*) FROM dbo.Fact_Operations WHERE Operation_Type = 'Inventory')
            THEN 'OK' ELSE 'MISMATCH' END
UNION ALL
SELECT 'TOTAL',
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')
     + (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original')
     + (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original')
     + (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original'),
       (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)
     + (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)
     + (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original' AND return_date IS NULL)
     + (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original' AND [date] IS NULL),
       (SELECT COUNT(*) FROM dbo.Fact_Operations),
       CASE WHEN (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original')
               + (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original')
               + (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original')
               + (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original')
               - (SELECT COUNT(*) FROM clean.Sales_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)
               - (SELECT COUNT(*) FROM clean.Purchase_Orders WHERE Record_Flag = 'Original' AND order_date IS NULL)
               - (SELECT COUNT(*) FROM clean.Returns WHERE Record_Flag = 'Original' AND return_date IS NULL)
               - (SELECT COUNT(*) FROM clean.Inventory WHERE Record_Flag = 'Original' AND [date] IS NULL)
               = (SELECT COUNT(*) FROM dbo.Fact_Operations)
            THEN 'OK' ELSE 'MISMATCH' END;

-- 3. Dimension key validation
SELECT 'Dim_Product' AS Dimension,
       (SELECT COUNT(DISTINCT product_id) FROM clean.Products)                                   AS Source_Business_Keys,
       (SELECT COUNT(DISTINCT product_id) FROM clean.Products WHERE Record_Flag = 'Conflict')    AS Conflicting_Keys,
       (SELECT COUNT(*) FROM clean.Products WHERE Record_Flag = 'Original')                      AS Trusted_Keys,
       (SELECT COUNT(*) FROM dbo.Dim_Product WHERE Product_Key <> -1)                            AS Dim_Rows_Excl_Unknown_Member,
       (SELECT COUNT(*) - COUNT(DISTINCT Product_ID) FROM dbo.Dim_Product)                       AS Duplicate_Dim_Keys
UNION ALL
SELECT 'Dim_Warehouse',
       (SELECT COUNT(DISTINCT warehouse_id) FROM clean.Warehouses),
       (SELECT COUNT(DISTINCT warehouse_id) FROM clean.Warehouses WHERE Record_Flag = 'Conflict'),
       (SELECT COUNT(*) FROM clean.Warehouses WHERE Record_Flag = 'Original'),
       (SELECT COUNT(*) FROM dbo.Dim_Warehouse WHERE Warehouse_Key <> -1),
       (SELECT COUNT(*) - COUNT(DISTINCT Warehouse_ID) FROM dbo.Dim_Warehouse)
UNION ALL
SELECT 'Dim_Supplier',
       (SELECT COUNT(DISTINCT supplier_id) FROM clean.Suppliers),
       (SELECT COUNT(DISTINCT supplier_id) FROM clean.Suppliers WHERE Record_Flag = 'Conflict'),
       (SELECT COUNT(*) FROM clean.Suppliers WHERE Record_Flag = 'Original'),
       (SELECT COUNT(*) FROM dbo.Dim_Supplier WHERE Supplier_Key <> -1),
       (SELECT COUNT(*) - COUNT(DISTINCT Supplier_ID) FROM dbo.Dim_Supplier);

-- 3b. Purchase fact keys: every loaded purchase order with an expected delivery date must carry
--     Expected_Delivery_Date_Key (needed for On-Time PO Rate and Average PO Delay) and every
--     purchase row must carry a Supplier_Key (-1 = unknown supplier).
SELECT (SELECT COUNT(*) FROM clean.Purchase_Orders
        WHERE Record_Flag = 'Original' AND order_date IS NOT NULL AND expected_delivery_date IS NOT NULL) AS Source_POs_With_Expected_Date,
       (SELECT COUNT(*) FROM dbo.Fact_Operations
        WHERE Operation_Type = 'Purchase' AND Expected_Delivery_Date_Key IS NOT NULL)                       AS Fact_POs_With_Expected_Key,
       (SELECT COUNT(*) FROM dbo.Fact_Operations
        WHERE Operation_Type = 'Purchase' AND Supplier_Key IS NULL)                                         AS Fact_POs_Without_Supplier_Key,
       (SELECT COUNT(*) FROM dbo.Fact_Operations
        WHERE Operation_Type = 'Purchase' AND Supplier_Key = -1)                                            AS Fact_POs_Unknown_Supplier,
       CASE WHEN (SELECT COUNT(*) FROM clean.Purchase_Orders
                  WHERE Record_Flag = 'Original' AND order_date IS NOT NULL AND expected_delivery_date IS NOT NULL)
               = (SELECT COUNT(*) FROM dbo.Fact_Operations
                  WHERE Operation_Type = 'Purchase' AND Expected_Delivery_Date_Key IS NOT NULL)
             AND (SELECT COUNT(*) FROM dbo.Fact_Operations
                  WHERE Operation_Type = 'Purchase' AND Supplier_Key IS NULL) = 0
            THEN 'OK' ELSE 'MISMATCH' END                                                                   AS Purchase_Keys_Check;

-- 4. Data quality report (only issues that occur)
SELECT TableName, IssueGroup, IssueType, RecordCount, Counting_Basis
FROM dbo.Report_Data_Quality
WHERE RecordCount > 0
ORDER BY IssueGroup, TableName, IssueType;

-- 5. Conflicting inventory records (same inventory_id, different values)
SELECT inventory_id, Conflict_Fields, product_id, warehouse_id, [date], stock_on_hand, reorder_point, safety_stock
FROM clean.Inventory WHERE Record_Flag = 'Conflict'
ORDER BY inventory_id, [date];

-- 6. Conflicting product records (kept out of Dim_Product)
SELECT product_id, Conflict_Fields, product_name, category, sub_category, unit_cost, unit_price, supplier_id
FROM clean.Products WHERE Record_Flag = 'Conflict'
ORDER BY product_id;

-- 7. Conflicting warehouse records (kept out of Dim_Warehouse)
SELECT warehouse_id, Conflict_Fields, warehouse_name, location, capacity
FROM clean.Warehouses WHERE Record_Flag = 'Conflict'
ORDER BY warehouse_id;
GO
