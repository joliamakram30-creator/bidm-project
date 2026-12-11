# BIDM — Python EDA of warehouse operations data

Course project for Business Intelligence and Data Mining (BIDM).

One year of warehouse operations for a distribution business: sales, returns, purchases and weekly inventory snapshots across five distribution centres in India, September 2025 to August 2026.

This repository covers the Python EDA stage: loading and merging the star schema, data quality checks, distributions and outliers, trends over time, relationships between variables, and the monthly feature table the mining stage builds on.

## Repository structure

data/       the five source tables, the features table and its dictionary
notebooks/  01 load and describe, 02 trends, relationships and features
outputs/    charts produced by notebook 01
src/        placeholder
## Data

The five CSVs form a star schema: Fact_Operations (18,695 rows) with Dim_Date, Dim_Product, Dim_Supplier and Dim_Warehouse.

Merged, the fact table and its dimensions give 18,695 rows and 41 columns. Inventory snapshots are 56.7% of the rows, sales 32.1%, and the rest are purchases and returns.

## Notebooks

01_load_and_describe.ipynb — loads the five tables, merges them, runs data quality checks (duplicates, keys, missing values), describes the numeric and categorical distributions, flags IQR outliers, and saves 15 charts to outputs/figures/.

02_trends_relationships_features.ipynb — monthly trends, correlations between the numeric variables, group comparisons by category, warehouse and operation type, return rates, and the aggregation that produces the feature table. 10 charts, inline.

## The feature table

data/features_for_mining.csv — one row per product x warehouse x month, 4,800 rows (400 pairs x 12 months). Columns: units sold, average unit price, units returned, return rate, stock on hand (average and end of month) and lead time in days.

data/features_data_dictionary.md explains every column, the rules applied, and the cautions the mining stage has to respect. For example, return_rate is undefined rather than zero when nothing was sold in a month.

## Running the notebooks

Open them in order from Jupyter or VS Code, with data/ in place. Each notebook resolves the project root itself, so it runs from inside notebooks/ or from the project root.

Requirements: Python 3, pandas, numpy, matplotlib.

## Authors

Julia Makram and Mariam Nagy — BIDM project
