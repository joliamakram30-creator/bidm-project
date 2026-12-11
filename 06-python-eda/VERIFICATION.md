# Star schema rebuild: verification note

Built in pandas from the seven clean source CSVs, following `SupplyChain_Inventory_DW_ETL.sql` section by section (clean rules, flags, surrogate keys, the four fact inserts).

## Row counts against the live database

| Table | Built | Live target | Match |
|---|---|---|---|
| Fact_Operations | 18,695 | 18,695 | yes |
| Dim_Product | 81 | 81 | yes |
| Dim_Warehouse | 6 | 6 | yes |
| Dim_Supplier | 13 | 13 | yes |
| Dim_Date | 423 | 423 | yes |

## Fact_Operations by Operation_Type

| Operation_Type | Rows |
|---|---|
| Sale | 6,000 |
| Purchase | 1,800 |
| Return | 295 |
| Inventory | 10,600 |
| **Total** | **18,695** |

Reconciliation the way the script checks it (Original source rows minus rows with a missing or invalid primary date):

| Operation_Type | Original source rows | Excluded (no primary date) | Fact rows |
|---|---|---|---|
| Sale | 6,000 | 0 | 6,000 |
| Purchase | 1,800 | 0 | 1,800 |
| Return | 295 | 0 | 295 |
| Inventory | 10,600 | 0 | 10,600 |

Integrity checks, all clean: no duplicate `(Operation_Type, Source_ID)`; every Product_Key, Warehouse_Key, Supplier_Key, Date_Key and non-null delivery key exists in its dimension; zero fact rows fall back to an UNKNOWN member (-1) for product, warehouse or supplier, because every referenced ID resolves.

## What the trust rules did on these files

These CSVs are already the `clean.*` exports: they carry `Record_Flag`, `Conflict_Fields` and `Invalid_Date`, and the flagging has already been applied. On these files:

- All 18,695 transaction rows, 80 products, 5 warehouses and 12 suppliers are flagged `Original`. There are no `Duplicate` and no `Conflict` records.
- `Invalid_Date` is 0 on every row, and no row is missing a required key.
- No business key repeats among the trusted rows, so the script's pre-load guards would pass.

So the conflict and trust rules load everything here. That is why the fact count equals the source row count exactly. The rules are still implemented in the rebuild (duplicates, conflicts, invalid dates, missing keys, the UNKNOWN members, the conflicting-ID placeholder names), they simply have no records to act on in this dataset.

## Judgment calls and things I could not reproduce

1. **`NULL` text in the CSVs.** Several cells hold the literal string `NULL`: 177 sales `delivery_date`, 90 purchase `actual_delivery_date`, most suppliers' `lead_time_days`, `Conflict_Fields` on trusted rows, and one `reliability_score`. I read these as SQL NULL. That is what makes the files consistent with their own `Invalid_Date = 0`: if `NULL` were real text in a date column, the script's date parser would fail it and flag those 267 rows `Invalid_Date = 1`, which they are not. It also matches the meaning (goods not yet delivered, POs not yet received).
2. **Surrogate key values.** The script uses `IDENTITY` with no `ORDER BY`, so SQL Server does not guarantee the order it numbers rows. I assigned keys in source-file order, which is the physical order of the exported clean tables and almost certainly the order the live load used. Dim_Product keys land as P0001 to P00080 for keys 1 to 80, which is consistent with that. If the live load happened in a different order, the joins are still correct but individual integer keys could differ from the live database. The UNKNOWN members are exactly -1 in all three dimensions, as in the script.
3. **No access to the live SQL Server.** The five target counts came from you, not from a query I ran, so the counts are the only test I could apply. I could not compare rows key by key.
4. **Not rebuilt:** `vw_Current_Stock` and the five `Report_*` tables. They were not in the ask, and they are views/derived tables she can recompute from these five.

## Notes on the contents

- **Dim_Date** runs 2025-09-01 to 2026-10-28, 423 days. The latest date comes from purchase order actual delivery dates; the earliest is the first inventory snapshot, sales order and purchase order date.
- **Dim_Warehouse** splits `location` into City / State / Country: Ahmedabad, Gujarat, India; Mumbai, Maharashtra, India; Bengaluru, Karnataka, India; Delhi NCR with a NULL State and Country India (single-part location); Chennai, Tamil Nadu, India.
- **Dim_Product** has all 80 products plus UNKNOWN. Three products (P0016, P0047, P0060) have a blank supplier, so their Supplier_ID and Supplier_Name are NULL. Four products have a NULL unit_cost. No product needed the "Conflicting Product ID" placeholder.
- **Returns** carry no warehouse of their own, so the warehouse comes from the original sales order on the return, as the script does. All 295 returns matched an order.
- **Nulls inside the fact table:** 177 Sale rows and 90 Purchase rows have a NULL Delivery_Date_Key because that delivery has not happened. Every purchase row carries a Supplier_Key, and 1,800 of 1,800 purchase rows carry the Expected_Delivery_Date_Key.

## Column layouts

- Fact_Operations: Operation_Key, Operation_Type, Source_ID, Product_Key, Warehouse_Key, Supplier_Key, Date_Key, Delivery_Date_Key, Expected_Delivery_Date_Key, Quantity, Quantity_Received, Stock_On_Hand, Reorder_Point, Safety_Stock, Status, Record_Flag
- Dim_Product: Product_Key, Product_ID, Product_Name, Category, Sub_Category, Unit_Cost, Unit_Price, Supplier_ID, Supplier_Name
- Dim_Warehouse: Warehouse_Key, Warehouse_ID, Warehouse_Name, City, State, Country, Capacity
- Dim_Supplier: Supplier_Key, Supplier_ID, Supplier_Name, Country, Lead_Time_Days, Reliability_Score
- Dim_Date: Date_Key, Full_Date, Year, Quarter, Month, Month_Name, Day

Money columns are written to 2 decimals and key/integer columns as plain integers, matching the SQL types. NULL is an empty field.
