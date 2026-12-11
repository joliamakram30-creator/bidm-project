# BIDM: supply chain inventory data warehouse

Course project for Business Intelligence and Data Mining (BIDM).

An end-to-end BI pipeline on one year of warehouse operations data for a distribution business: sales, returns, purchases and weekly inventory snapshots across five distribution centres in India, September 2025 to August 2026.

## What the project covers

The work is split into ten tasks, one folder each:

- 01-business-problem: business problem and market research
- 02-data-warehouse-design: star schema design
- 03-etl-cleaning: ETL script, cleaning report and cleaned data
- 04-database-implementation: tables, keys and loaded data
- 05-olap: OLAP analysis
- 06-python-eda: Python exploratory and statistical analysis
- 07-data-mining: data mining
- 08-streamlit: Streamlit dashboard
- 09-power-bi: Power BI dashboard
- 10-report-presentation: final report and presentation

## Task 6: Python EDA

The code for the Python stage is at the top level of the repository.

notebooks/01_load_and_describe.ipynb loads the five tables, merges them, runs data quality checks on duplicates, keys and missing values, describes the numeric and categorical distributions, flags IQR outliers, and saves 15 charts to outputs/figures.

notebooks/02_trends_relationships_features.ipynb covers monthly trends, correlations between the numeric variables, chi-square tests of the operation mix across warehouses and categories, group comparisons, return rates, and the aggregation that produces the feature table. It has 10 charts, inline.

data/ holds the five source tables, plus features_for_mining.csv and its data dictionary. outputs/figures holds the charts from both notebooks. requirements.txt lists the Python packages.

## The feature table

features_for_mining.csv has one row per product, warehouse and month: 4,800 rows, 400 pairs across 12 months. The columns are units sold, average unit price, units returned, return rate, stock on hand (average and end of month) and lead time in days.

features_data_dictionary.md explains every column, the rules applied, and the cautions the mining stage has to respect. For example, return_rate is undefined rather than zero when nothing was sold in a month.

## Running the notebooks

Install the dependencies first:

pip install -r requirements.txt

Then open the notebooks in order from Jupyter or VS Code, with the data folder in place. Each notebook resolves the project root itself, so it runs from inside the notebooks folder or from the project root.
