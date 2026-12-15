# Stage 6: Python analysis

The notebooks, data and charts for this stage sit at the top level of the repository: `notebooks/` for the two notebooks, `data/` for the source tables and the feature table, and `outputs/figures/` for the charts.

## Files in this folder

- `build_star.py` rebuilds the star schema tables in pandas, following the ETL script in `03-etl-cleaning/`.
- `VERIFICATION.md` records the checks run against the database.

## Running build_star.py

The script reads seven clean source CSVs (Products, Warehouses, Suppliers, Inventory, Sales_Orders, Purchase_Orders, Returns). These files are not included in this repository.

```bash
python 06-python-eda/build_star.py <folder with the 7 CSVs> [output folder]
```

If no folder is given, it looks in `06-python-eda/clean_source_csv/` and writes the tables to `06-python-eda/star_schema_rebuilt/`. The tables it produces are already in `data/`.
