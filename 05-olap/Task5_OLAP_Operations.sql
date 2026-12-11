/*==============================================================================
  Task5_OLAP_Operations.sql
  BIDM Project - Task 5: OLAP Operations & OLAP Server Architecture

  This file contains the five required OLAP operations:
     1. Slice      2. Dice      3. Roll-Up      4. Drill-Down      5. Pivot
  In addition:
     6. Queries that support the choice of OLAP Server Architecture (ROLAP)
     7. Verification checks that print PASS / FAIL (same style as the ETL script)

  Database : SupplyChain_Inventory_DW   (SQL Server / SSMS)
  Tables   : dbo.Fact_Operations
                   dbo.Dim_Product , dbo.Dim_Warehouse , dbo.Dim_Supplier , dbo.Dim_Date
  (All table and column names are taken exactly as they are in the Task 3 ETL script)

  How to run:
     1) Open SSMS and connect to the server.
     2) File > Open > File ... and choose this file.
     3) F5 to run the whole file, or highlight one section and press F5.

  IMPORTANT: this file is read-only (SELECT only). It does not modify, delete
  or create tables, so it is safe to run more than once on the same database.

  Values you may change (documented in a comment above each query):
     - Warehouse name 'WH01' : any warehouse in dbo.Dim_Warehouse
     - Year 2026 / Quarter   : any year or quarter present in dbo.Dim_Date
     - Category              : the real categories in your data, from
                             SELECT DISTINCT Category FROM dbo.Dim_Product;
==============================================================================*/


/*------------------------------------------------------------------------------
  0. Initial setup
     USE : the database name, exactly as it is in the ETL script.
     NOCOUNT : hides the "(N rows affected)" messages so the results stay clean.
------------------------------------------------------------------------------*/
USE SupplyChain_Inventory_DW;
GO

SET NOCOUNT ON;
GO


/*==============================================================================
  1. SLICE
  ----------------------------------------------------------------------------
  Idea: fix one dimension to a single value and leave the rest as it is.
  We take one "slice" of the cube: all sales from a single warehouse.

  1.1  Slice on the warehouse dimension : monthly sales for WH01
  1.2  Slice on the time dimension      : 2026 sales by category
==============================================================================*/

-- 1.1  Slice on the warehouse dimension: a single warehouse (WH01)
--      For another warehouse change 'WH01' (warehouses: WH01 .. WH05)
SELECT
    w.Warehouse_ID            AS [Warehouse ID],
    d.[Year]                  AS [Year],
    d.[Month]                 AS [Month],
    d.Month_Name              AS [Month Name],
    SUM(f.Quantity)           AS [Units Sold],
    COUNT(*)                  AS [Sale Lines]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
WHERE f.Operation_Type = 'Sale'      -- sales only
  AND w.Warehouse_ID   = 'WH01'      -- <== the slice: a single warehouse
GROUP BY w.Warehouse_ID, d.[Year], d.[Month], d.Month_Name
ORDER BY d.[Year], d.[Month];
GO

-- 1.2  Slice on the time dimension: one year (2026) for all warehouses, by category
--      For another year change 2026 (Dim_Date range: 2025-09-01 to 2026-10-28)
SELECT
    p.Category                          AS [Category],
    SUM(f.Quantity)                     AS [Units Sold],
    SUM(f.Quantity * p.Unit_Price)      AS [Sales Revenue]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Product AS p ON p.Product_Key = f.Product_Key
INNER JOIN dbo.Dim_Date    AS d ON d.Date_Key    = f.Date_Key
WHERE f.Operation_Type = 'Sale'
  AND d.[Year]         = 2026        -- <== the slice: a single year
GROUP BY p.Category
ORDER BY [Units Sold] DESC;
GO


/*==============================================================================
  2. DICE  (restricting more than one dimension)
  ----------------------------------------------------------------------------
  Idea: instead of fixing one dimension, restrict several dimensions at once with a set of values.
  The result is a smaller cube inside the cube: chosen warehouses + chosen period + chosen status.

  The three restrictions used here (two dimensions plus one fact attribute):
     Warehouse : WH01 , WH02 , WH03
     Time      : the first half of 2026 (Q1 and Q2)
     Status    : Delivered , Delayed   (Cancelled excluded; Status is a column on
                 Fact_Operations, not a dimension table)
  The result is also grouped by category so more detail is visible.
==============================================================================*/

-- 2.1  Dice on three dimensions (warehouse + time + status)
SELECT
    w.Warehouse_ID        AS [Warehouse ID],
    d.[Quarter]           AS [Quarter],
    p.Category            AS [Category],
    SUM(f.Quantity)       AS [Units Sold],
    COUNT(*)              AS [Sale Lines]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
INNER JOIN dbo.Dim_Product   AS p ON p.Product_Key   = f.Product_Key
WHERE f.Operation_Type = 'Sale'
  AND w.Warehouse_ID IN ('WH01', 'WH02', 'WH03')          -- warehouse dimension: 3 values
  AND d.[Year] = 2026                                     -- time dimension: year 2026
  AND d.[Quarter] IN (1, 2)                               -- time dimension: quarters 1 and 2
  AND f.Status IN ('Delivered', 'Delayed')                -- status dimension: two values
GROUP BY w.Warehouse_ID, d.[Quarter], p.Category
ORDER BY w.Warehouse_ID, d.[Quarter], [Units Sold] DESC;
GO

-- 2.2  Dice on the category dimension as well (optional)
--      Your real categories: SELECT DISTINCT Category FROM dbo.Dim_Product;
--      Put two values from that result in place of 'Category A' and 'Category B' before running.
--      (These two lines are commented out so the file runs with no edits)
--
-- SELECT p.Category AS [Category], p.Sub_Category AS [Sub Category],
--        SUM(f.Quantity) AS [Units Sold]
-- FROM dbo.Fact_Operations AS f
-- INNER JOIN dbo.Dim_Product AS p ON p.Product_Key = f.Product_Key
-- WHERE f.Operation_Type = 'Sale'
--   AND p.Category IN ('Category A', 'Category B')
-- GROUP BY p.Category, p.Sub_Category
-- ORDER BY p.Category, [Units Sold] DESC;
-- GO


/*==============================================================================
  3. ROLL-UP  (aggregating up the hierarchy)
  ----------------------------------------------------------------------------
  Idea: move from detail up to totals.
     Time    : month  ->  quarter  ->  year  ->  grand total
     Product : sub-category -> category
  ROLLUP is used so that one query returns every level at once,
  and the [Roll-Up Level] column shows which level each row is at.
==============================================================================*/

-- 3.1  Roll-Up on the time hierarchy (month -> quarter -> year -> grand total)
SELECT
    d.[Year]               AS [Year],
    d.[Quarter]            AS [Quarter],
    d.[Month]              AS [Month],
    CASE WHEN GROUPING(d.[Year])    = 1 THEN '0 - Grand total'
         WHEN GROUPING(d.[Quarter]) = 1 THEN '1 - Year total'
         WHEN GROUPING(d.[Month])   = 1 THEN '2 - Quarter total'
         ELSE '3 - Month detail' END AS [Roll-Up Level],
    SUM(f.Quantity)        AS [Units Sold]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date AS d ON d.Date_Key = f.Date_Key
WHERE f.Operation_Type = 'Sale'
GROUP BY ROLLUP (d.[Year], d.[Quarter], d.[Month])
ORDER BY GROUPING(d.[Year]), d.[Year],
         GROUPING(d.[Quarter]), d.[Quarter],
         GROUPING(d.[Month]), d.[Month];
GO

-- 3.2  Roll-Up on the product hierarchy (product -> sub-category -> category)
SELECT
    p.Category             AS [Category],
    p.Sub_Category         AS [Sub Category],
    CASE WHEN GROUPING(p.Sub_Category) = 1 THEN '1 - Category total'
         ELSE '2 - Sub-category detail' END AS [Roll-Up Level],
    SUM(f.Quantity)        AS [Units Sold]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Product AS p ON p.Product_Key = f.Product_Key
WHERE f.Operation_Type = 'Sale'
GROUP BY ROLLUP (p.Category, p.Sub_Category)
ORDER BY p.Category, GROUPING(p.Sub_Category), p.Sub_Category;
GO


/*==============================================================================
  4. DRILL-DOWN  (moving from totals down to detail)
  ----------------------------------------------------------------------------
  Idea: the exact opposite of Roll-Up. We start from one big number and ask:
  "where does this number come from?" then step down one level at a time:
     year 2026  ->  quarter  ->  month  ->  day
  The example here uses sales for warehouse WH01 (the same slice as 1.1).
==============================================================================*/

-- 4.1  Level 1: total WH01 sales in 2026 (a single number)
SELECT
    d.[Year]              AS [Year],
    SUM(f.Quantity)       AS [Units Sold],
    COUNT(*)              AS [Sale Lines]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
WHERE f.Operation_Type = 'Sale'
  AND w.Warehouse_ID   = 'WH01'
  AND d.[Year]         = 2026
GROUP BY d.[Year];
GO

-- 4.2  Level 2: the same year broken down by quarter (the number above split up)
SELECT
    d.[Quarter]           AS [Quarter],
    SUM(f.Quantity)       AS [Units Sold],
    COUNT(*)              AS [Sale Lines]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
WHERE f.Operation_Type = 'Sale'
  AND w.Warehouse_ID   = 'WH01'
  AND d.[Year]         = 2026
GROUP BY d.[Quarter]
ORDER BY d.[Quarter];
GO

-- 4.3  Level 3: Q1 2026 broken down by month
SELECT
    d.[Month]             AS [Month],
    d.Month_Name          AS [Month Name],
    SUM(f.Quantity)       AS [Units Sold],
    COUNT(*)              AS [Sale Lines]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
WHERE f.Operation_Type = 'Sale'
  AND w.Warehouse_ID   = 'WH01'
  AND d.[Year]         = 2026
  AND d.[Quarter]      = 1
GROUP BY d.[Month], d.Month_Name
ORDER BY d.[Month];
GO

-- 4.4  Level 4 (finest detail): day by day in January 2026
SELECT
    d.Full_Date           AS [Date],
    d.[Day]               AS [Day],
    SUM(f.Quantity)       AS [Units Sold],
    COUNT(*)              AS [Sale Lines]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
WHERE f.Operation_Type = 'Sale'
  AND w.Warehouse_ID   = 'WH01'
  AND d.[Year]         = 2026
  AND d.[Month]        = 1
GROUP BY d.Full_Date, d.[Day]
ORDER BY d.Full_Date;
GO


/*==============================================================================
  5. PIVOT  (rotating the table: rows become columns)
  ----------------------------------------------------------------------------
  Idea: the same numbers in a different shape. Instead of quarters as rows,
  they become columns so warehouses can be compared at a glance.

  5.1  A real PIVOT operator : warehouses in rows, quarters in columns
  5.2  A pivot with conditional aggregation (CASE) : categories in rows, order status in columns
==============================================================================*/

-- 5.1  PIVOT: units sold in 2026, warehouse x quarter
--      Note: Q4 2026 is 0 because sales data ends on 2026-08-31; Dim_Date runs to
--      2026-10-28 only because purchase, return and inventory dates go later.
SELECT
    Warehouse_ID                                                  AS [Warehouse ID],
    ISNULL([1], 0)                                                AS [Q1],
    ISNULL([2], 0)                                                AS [Q2],
    ISNULL([3], 0)                                                AS [Q3],
    ISNULL([4], 0)                                                AS [Q4],
    ISNULL([1], 0) + ISNULL([2], 0) + ISNULL([3], 0) + ISNULL([4], 0) AS [Total 2026]
FROM (
    SELECT
        w.Warehouse_ID   AS Warehouse_ID,
        d.[Quarter]      AS [Quarter],
        f.Quantity       AS [Units]
    FROM dbo.Fact_Operations AS f
    INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
    INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
    WHERE f.Operation_Type = 'Sale'
      AND d.[Year]         = 2026
) AS src
PIVOT (
    SUM([Units]) FOR [Quarter] IN ([1], [2], [3], [4])
) AS pvt
ORDER BY [Total 2026] DESC;
GO

-- 5.2  Pivot with conditional aggregation: categories x order status (Delivered / Delayed / Cancelled)
SELECT
    p.Category                                                          AS [Category],
    SUM(CASE WHEN f.Status = 'Delivered' THEN f.Quantity ELSE 0 END)    AS [Delivered],
    SUM(CASE WHEN f.Status = 'Delayed'   THEN f.Quantity ELSE 0 END)    AS [Delayed],
    SUM(CASE WHEN f.Status = 'Cancelled' THEN f.Quantity ELSE 0 END)    AS [Cancelled],
    SUM(ISNULL(f.Quantity, 0))                                          AS [Total]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Product AS p ON p.Product_Key = f.Product_Key
WHERE f.Operation_Type = 'Sale'
GROUP BY p.Category
ORDER BY [Total] DESC;
GO


/*==============================================================================
  6. Queries that support the choice of OLAP Server Architecture
  ----------------------------------------------------------------------------
  The choice made in the report: ROLAP
  (Relational OLAP = the data is stored in ordinary relational tables in SQL Server,
   and the analysis is computed at query time, with no separate cube and no stored copy of the numbers)

  The queries below prove that choice with evidence from the database itself:
     6.1  All the data lives in relational tables (no cube and no pre-aggregated table)
     6.2  Indexes exist on the fact table -> performance comes from relational indexes
     6.3  Queries reach the fact table through the dimensions with a runtime JOIN
     6.4  Window functions = advanced SQL techniques (Specialized SQL)
          that do the cube's job without a cube
==============================================================================*/

-- 6.1  Every table in the database and its row count: relational tables only (dimensions + fact + flat reports)
SELECT
    t.name                AS [Table],
    SUM(pa.[rows])        AS [Rows Stored]
FROM sys.tables AS t
INNER JOIN sys.partitions AS pa
        ON pa.object_id = t.object_id
       AND pa.index_id IN (0, 1)          -- 0 = heap , 1 = clustered
GROUP BY t.name
ORDER BY [Rows Stored] DESC;
GO

-- 6.2  Indexes on the fact table (ROLAP benefits from ordinary SQL Server indexes)
SELECT
    i.name            AS [Index Name],
    i.type_desc       AS [Index Type],
    i.is_unique       AS [Is Unique],
    i.is_primary_key  AS [Is Primary Key]
FROM sys.indexes AS i
WHERE i.object_id = OBJECT_ID('dbo.Fact_Operations')
  AND i.type > 0                          -- excluding heaps
ORDER BY i.index_id;
GO

-- 6.3  The same analysis runs as a runtime JOIN between the fact table and the dimensions (that is what ROLAP means)
--      There is no pre-aggregated table; the numbers are computed from the detail tables.
SELECT
    w.Warehouse_ID                AS [Warehouse ID],
    w.Warehouse_Name              AS [Warehouse Name],
    p.Category                    AS [Category],
    SUM(f.Quantity)               AS [Units Sold],
    SUM(f.Quantity * p.Unit_Price) AS [Revenue],
    COUNT(*)                      AS [Fact Rows]
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Product   AS p ON p.Product_Key   = f.Product_Key
INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
INNER JOIN dbo.Dim_Date      AS d ON d.Date_Key      = f.Date_Key
WHERE f.Operation_Type = 'Sale'
  AND d.[Year]         = 2026
GROUP BY w.Warehouse_ID, w.Warehouse_Name, p.Category
ORDER BY [Units Sold] DESC;
GO

-- 6.4  Specialized SQL: window functions (running total + month-over-month + share of total)
--      These are advanced SQL techniques that replace building a MOLAP cube.
;WITH SalesByMonth AS (
    SELECT
        d.[Year]  AS [Year],
        d.[Month] AS [Month],
        SUM(f.Quantity) AS [Units]
    FROM dbo.Fact_Operations AS f
    INNER JOIN dbo.Dim_Date AS d ON d.Date_Key = f.Date_Key
    WHERE f.Operation_Type = 'Sale'
    GROUP BY d.[Year], d.[Month]
)
SELECT
    [Year]                                                              AS [Year],
    [Month]                                                             AS [Month],
    [Units]                                                             AS [Units Sold],
    SUM([Units]) OVER (PARTITION BY [Year] ORDER BY [Month]
                       ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS [Running Total In Year],
    LAG([Units]) OVER (ORDER BY [Year], [Month])                         AS [Previous Month],
    [Units] - LAG([Units]) OVER (ORDER BY [Year], [Month])               AS [Change Vs Previous],
    CAST(100.0 * [Units] / SUM([Units]) OVER () AS DECIMAL(6,2))         AS [Percent Of All Sales]
FROM SalesByMonth
ORDER BY [Year], [Month];
GO


/*==============================================================================
  7. VERIFICATION CHECKS (PASS / FAIL)
  ----------------------------------------------------------------------------
  Idea: make sure the results of the five operations agree with each other, and that the
  different shapes (Slice / Roll-Up / Pivot) give the same total. If everything is PASS,
  the queries are correct and the star schema is properly linked.
  They must all run in a single batch (no GO in between) because of the variables.
==============================================================================*/

DECLARE @BaseUnits     BIGINT;   -- total units sold (the reference number)
DECLARE @SliceUnits    BIGINT;   -- sum of the warehouse slices (Slice)
DECLARE @RollupUnits   BIGINT;   -- the grand total row from the Roll-Up
DECLARE @PivotUnits    BIGINT;   -- sum of the Pivot columns
DECLARE @QuarterUnits  BIGINT;   -- Q1 2026 (a higher level)
DECLARE @DayUnits      BIGINT;   -- the same quarter day by day (a finer level)
DECLARE @OrphanFacts   INT;      -- fact rows whose dimensions are missing
DECLARE @DateGapDays   INT;      -- missing days in Dim_Date

-- The reference number: all units sold in the fact table
SELECT @BaseUnits = SUM(f.Quantity)
FROM dbo.Fact_Operations AS f
WHERE f.Operation_Type = 'Sale';

-- Sum of the Slice results (one slice per warehouse)
SELECT @SliceUnits = SUM(s.[Units])
FROM (
    SELECT w.Warehouse_ID, SUM(f.Quantity) AS [Units]
    FROM dbo.Fact_Operations AS f
    INNER JOIN dbo.Dim_Warehouse AS w ON w.Warehouse_Key = f.Warehouse_Key
    WHERE f.Operation_Type = 'Sale'
    GROUP BY w.Warehouse_ID
) AS s;

-- The grand total row from the Roll-Up result (where GROUPING(Year) = 1)
SELECT @RollupUnits = SUM(r.[Units])
FROM (
    SELECT d.[Year], d.[Quarter], d.[Month], SUM(f.Quantity) AS [Units]
    FROM dbo.Fact_Operations AS f
    INNER JOIN dbo.Dim_Date AS d ON d.Date_Key = f.Date_Key
    WHERE f.Operation_Type = 'Sale'
    GROUP BY ROLLUP (d.[Year], d.[Quarter], d.[Month])
) AS r
WHERE r.[Year] IS NULL;

-- Sum of the Pivot columns (the four quarters, with no year filter)
SELECT @PivotUnits = ISNULL(SUM([1]), 0) + ISNULL(SUM([2]), 0)
                   + ISNULL(SUM([3]), 0) + ISNULL(SUM([4]), 0)
FROM (
    SELECT d.[Quarter], f.Quantity AS [Units]
    FROM dbo.Fact_Operations AS f
    INNER JOIN dbo.Dim_Date AS d ON d.Date_Key = f.Date_Key
    WHERE f.Operation_Type = 'Sale'
) AS src
PIVOT (SUM([Units]) FOR [Quarter] IN ([1], [2], [3], [4])) AS pvt;

-- Drill-Down: Q1 2026 from the top (time dimension) ...
SELECT @QuarterUnits = SUM(f.Quantity)
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date AS d ON d.Date_Key = f.Date_Key
WHERE f.Operation_Type = 'Sale'
  AND d.[Year]    = 2026
  AND d.[Quarter] = 1;

-- ... and the same quarter from the bottom (day by day) -> must give the same number
SELECT @DayUnits = SUM(f.Quantity)
FROM dbo.Fact_Operations AS f
INNER JOIN dbo.Dim_Date AS d ON d.Date_Key = f.Date_Key
WHERE f.Operation_Type = 'Sale'
  AND d.Full_Date >= '2026-01-01'
  AND d.Full_Date <  '2026-04-01';

-- Key integrity: no sales row is missing its product, warehouse or date
SELECT @OrphanFacts = COUNT(*)
FROM dbo.Fact_Operations AS f
WHERE f.Operation_Type = 'Sale'
  AND (   NOT EXISTS (SELECT 1 FROM dbo.Dim_Product   AS p WHERE p.Product_Key   = f.Product_Key)
       OR NOT EXISTS (SELECT 1 FROM dbo.Dim_Warehouse AS w WHERE w.Warehouse_Key = f.Warehouse_Key)
       OR NOT EXISTS (SELECT 1 FROM dbo.Dim_Date      AS d WHERE d.Date_Key      = f.Date_Key));

-- Date dimension integrity: the number of days in Dim_Date = the days between the first and last date
SELECT @DateGapDays = DATEDIFF(DAY, MIN(Full_Date), MAX(Full_Date)) + 1 - COUNT(*)
FROM dbo.Dim_Date;

-- Final result: one row per check
SELECT [Check], [Expected], [Actual], [Result]
FROM (
    SELECT 1 AS [Sort],
           '1. Slice total = base total'   AS [Check],
           @BaseUnits                      AS [Expected],
           @SliceUnits                     AS [Actual],
           CASE WHEN @SliceUnits  = @BaseUnits THEN 'PASS' ELSE 'FAIL' END AS [Result]
    UNION ALL
    SELECT 2, '2. Roll-Up grand total = base total',
           @BaseUnits, @RollupUnits,
           CASE WHEN @RollupUnits = @BaseUnits THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 3, '3. Pivot total = base total',
           @BaseUnits, @PivotUnits,
           CASE WHEN @PivotUnits  = @BaseUnits THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 4, '4. Drill-Down quarter = sum of its days',
           @QuarterUnits, @DayUnits,
           CASE WHEN @DayUnits    = @QuarterUnits THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 5, '5. Sale facts without a dimension (must be 0)',
           0, @OrphanFacts,
           CASE WHEN @OrphanFacts = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 6, '6. Missing days in Dim_Date (must be 0)',
           0, @DateGapDays,
           CASE WHEN @DateGapDays = 0 THEN 'PASS' ELSE 'FAIL' END
) AS checks
ORDER BY [Sort];
GO

/*------------------------------------------------------------------------------
  8. Files delivered with Task 5
     - Task5_OLAP_Operations.sql        (this file: the five operations + the evidence)
     - Task5_OLAP_Report.docx           (the English report section, same style as Task 3)
------------------------------------------------------------------------------*/
