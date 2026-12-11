# BIDM: Python EDA of warehouse operations data

Course project for Business Intelligence and Data Mining (BIDM).

One year of warehouse operations for a distribution business: sales, returns, purchases and weekly inventory snapshots across five distribution centres in India, September 2025 to August 2026.

This repository covers the Python EDA stage: loading and merging the star schema, data quality checks, distributions and outliers, trends over time, relationships between variables, and the monthly feature table the mining stage builds on.

## Repository structure

- data folder: the five source tables, the features table and its dictionary
- notebooks folder: 01 load and describe, 02 trends, relationships and features
- outputs folder: charts produced by the notebooks
- requirements.txt: the Python packages needed to run them

## Data

The five CSVs form a star schema: Fact_Operations (18,695 rows) with Dim_Date, Dim_Product, Dim_Supplier and Dim_Warehouse.

Merged, the fact table and its dimensions give 18,695 rows and 41 columns. Inventory snapshots are 56.7% of the rows, sales 32.1%, and the rest are purchases and returns.

## Notebooks

01_load_and_describe.ipynb loads the five tables, merges them, runs data quality checks on duplicates, keys and missing values, describes the numeric and categorical distributions, flags IQR outliers, and saves 15 charts to outputs/figures.

02_trends_relationships_features.ipynb covers monthly trends, correlations between the numeric variables, chi-square tests of the operation mix across warehouses and categories, group comparisons, return rates, and the aggregation that produces the feature table. It has 10 charts, inline.

## The feature table

features_for_mining.csv has one row per product, warehouse and month: 4,800 rows, 400 pairs across 12 months. The columns are units sold, average unit price, units returned, return rate, stock on hand (average and end of month) and lead time in days.

features_data_dictionary.md explains every column, the rules applied, and the cautions the mining stage has to respect. For example, return_rate is undefined rather than zero when nothing was sold in a month.

## Running the notebooks

Install the dependencies first:

pip install -r requirements.txt

Then open the notebooks in order from Jupyter or VS Code, with the data folder in place. Each notebook resolves the project root itself, so it runs from inside the notebooks folder or from the project root.

## Authors

Julia Makram and Mariam Nagy. BIDM project
