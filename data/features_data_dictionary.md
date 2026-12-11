# features_for_mining.csv: data dictionary

Grain: one row per product x warehouse x month. 4,800 rows, 400 product-warehouse pairs x 12 months (2025-09 to 2026-08).

| Column | Type | Definition | Missing values |
|---|---|---|---|
| `Product_Key` | key | Product key from Dim_Product. Part of the grain. | Never missing. |
| `Warehouse_Key` | key | Warehouse key from Dim_Warehouse. Part of the grain. | Never missing. |
| `Year_Month` | text (YYYY-MM) | Calendar month of the operation date (Date_Key through Dim_Date). Part of the grain. | Never missing. September 2025 to August 2026. |
| `Year` | integer | Year taken from Year_Month. | Never missing. |
| `Month` | integer 1-12 | Month number taken from Year_Month. | Never missing. |
| `Product_Name` | text | Descriptive label from Dim_Product. | Never missing. |
| `Category` | text | Product category from Dim_Product. | Never missing. |
| `Sub_Category` | text | Product sub-category from Dim_Product. | Never missing. |
| `Warehouse_Name` | text | Warehouse name from Dim_Warehouse. | Never missing. |
| `units_sold` | integer | Sum of Quantity over Sale rows in the cell, excluding Cancelled sales. Zero-quantity sales add 0. | 0 when the cell has no sale. Never missing. |
| `avg_unit_price` | float | Mean Unit_Price over the valid sales in the cell. Unit_Price is a list price fixed per product, so it equals the product price. | Filled with the product list price when the cell has no sale. Never missing. |
| `units_returned` | integer | Sum of Quantity over Return rows in the cell, by the return date. | 0 when the cell has no return. Never missing. |
| `return_rate` | float, as a fraction (0.02 = 2%); can exceed 1 | units_returned / units_sold in the same product-warehouse-month. Returns carry no link to the original sale, so a return can fall in a later month than its sale and the ratio can exceed 1 (maximum 3.0). It is a cell-level ratio, not a probability. | Missing (NaN) when units_sold = 0 because the rate is undefined. Cells with returns but no sales (37) therefore have no rate. |
| `stock_on_hand_avg` | float | Mean Stock_On_Hand over the weekly inventory snapshots in the month. | Missing when the pair has no snapshots at all (half of the pairs) or every snapshot in the month lacks a value. |
| `stock_on_hand_end` | float | Last recorded Stock_On_Hand of the month. | Same as stock_on_hand_avg. |
| `lead_time_days` | float | Mean of delivery date minus order date, in days, over the purchases in the cell. Dates come from Dim_Date, not from subtracting the keys. | Missing when the cell has no purchase, or its purchases have no delivery date. |

## Rules applied

- Cancelled sales are not counted as sold units.
- The 8 returns dated September 2026 are left out, because September 2026 has no sales, purchases or inventory.
- Delivery dates are real dates from Dim_Date; the Date_Key integers are never subtracted.

## Cautions for the mining stage

- `return_rate` is NaN when `units_sold` = 0: the rate is undefined, it is not 0%. Filter on `units_sold > 0` or handle it explicitly, and do not fill it with 0. Returns are matched to sales only by month, so a rate above 1 can occur.
- A missing `stock_on_hand_avg` or `stock_on_hand_end` means no snapshot was recorded for that product-warehouse pair, it does not mean the stock was zero. A real zero stock is stored as 0. Do not fill with 0; use the rows with stock data or impute deliberately.
- Do not average `return_rate` across cells to get a group or overall rate: small cells inflate it (the mean of the cell rates is about 1.5%). Use sum(units_returned) / sum(units_sold) instead, which gives 1.04% over the 12 months. The notebook column `return_rate_pct` in the monthly table is that ratio of sums, in percent.
- `lead_time_days` exists only where a purchase with a delivery date falls in the cell. Missing means no purchase, not zero days.
