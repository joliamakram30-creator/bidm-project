# Supply chain analytics for inventory efficiency and supplier reliability

**Business Intelligence and Data Mining (BIDM), final project**

Twelve months of warehouse operations data for a distribution business: sales, returns, purchase orders and weekly inventory snapshots across five distribution centres in India, twelve suppliers and eighty products, September 2025 to August 2026.

The project answers one question. Why does the business hold so much stock while its orders still arrive late, and what should it fix first?

## Start here

**Live dashboard:** https://bidm-project.streamlit.app/

**Final report:** [BIDM_Final_Report_Redesigned.pdf](BIDM_Final_Report_Redesigned.pdf), 44 pages.

## The answer in four numbers

- **83%** of recorded stock value, INR 580 million of INR 699 million, sits above 26 weeks of demand.
- **0.71** inventory turns a year, against a Stage 1 target of 1.0.
- **129** product and warehouse pairs hold 88% of the excess, so the problem has a short list.
- **4 of 12** suppliers produce 55% of all delivery delay days.

Removing about INR 461 million of stock would bring excess down to the 50% Stage 1 target. Supplier work alone cannot reach the late-order target, which is why the recommendations pair stock policy with supplier management and data repair.

## Team

| # | Name | Seat number |
|---|---|---|
| 1 | Aml Youssef Elsaid Abd Elaal | 57922 |
| 2 | Sama Elsayed Abdellhafez Abdellatef | 29644 |
| 3 | Maram Ashraf Elsayed Mohamed | 29685 |
| 4 | Mariam Nagy Kamel Nasr | 57928 |
| 5 | Mariam Esmail Saber Abu Afia | 57905 |
| 6 | Habiba Bastami Zayed Mohamed | 57838 |
| 7 | Basmala Tarek Mohamed Ibrahim | 29617 |
| 8 | Piatres Mina Shohdy | 57956 |
| 9 | Aliaa Morsi Gamal Mohammed | 29660 |
| 10 | Julia Makram Zarif Wiliam | 57924 |
| 11 | Rahaf Abdelmoniem Mohammed | 29631 |
| 12 | Esraa Mahmoud Ahmed Salem | 57911 |
| 13 | Samar Samy Abdelmaged Ali | 29646 |

## What the final report contains

The report is the full record of the project, 44 pages, in this order.

| Section | What it covers |
|---|---|
| Executive summary | The findings and the recommendations, in two pages |
| 1. The business problem and objectives | The KPI baselines every later stage is measured against, and the objectives |
| 2. Data foundation: the star schema | One fact table and four dimensions, the grain of a fact row, and the design choices |
| 3. Extract, transform and load | What the pipeline does, the row accounting, and the data quality findings that matter downstream |
| 4. Database implementation | What the script builds, the keys and constraints, and what was actually loaded |
| 5. OLAP | The cube under analysis, five OLAP operations, and six consistency checks |
| 6. Python analysis | Two definitional decisions made before any analysis, trends, relationships, and the feature table handed to the mining stage |
| 7. Data mining | Model A on late purchase orders, Model B on supplier segments, Model C on inventory segments, a negative result on sales order delays, and the supplementary returns analysis |
| 8. Dashboards: Streamlit and Power BI | The Streamlit application, the Power BI report, and how the two divide the work |
| 9. Business insights and strategic recommendations | Insights from the OLAP views, from the models and from the dashboards, the recommendations, and whether the targets can be reached |
| 10. Action plan | Weeks 1 to 2, weeks 3 to 6, months 2 to 6 and months 4 to 12, each with a check before moving on |
| 11. Limitations and next steps | Data limitations, method limitations, and what to do next |
| Appendices A to D | KPI definitions, data quality notes, a map of this repository, and the ten largest excess positions |

## How the project is built

The work runs in order, each stage taking the output of the one before it.

| Stage | Folder | What it contains |
|---|---|---|
| 1 | `01-business-problem/` | Business problem, market research and the KPI baselines every later stage is measured against |
| 2 | `02-data-warehouse-design/` | Star schema design: grain, dimensions, facts and keys |
| 3 | `03-etl-cleaning/` | ETL script in SQL, cleaning report, and the reported and cleaned data |
| 4 | `04-database-implementation/` | Database build: tables, keys and the loaded data |
| 5 | `05-olap/` | OLAP operations and report: roll-up, drill-down, slice and dice |
| 6 | `06-python-eda/` | Python exploratory and statistical analysis. The code itself lives at the repository root |
| 7 | `07-data-mining/` | Three data mining models: late purchase order classification, supplier segmentation, inventory segmentation |
| 8 | `08-streamlit/` | Interactive Streamlit dashboard |
| 9 | `09-power bi/` | Power BI dashboard (`PowerBI_Dashboard.pbix`) and its model inputs |

Stage 6 is the one stage whose code does not sit inside its own folder. The Python analysis runs from the repository root: the two notebooks are in `notebooks/`, the tables they read are in `data/`, and the charts they save are in `outputs/figures/`. The `06-python-eda/` folder holds that stage's own README, `build_star.py` which rebuilds the star schema tables from the clean source CSVs (not bundled), and `VERIFICATION.md` with the checks run against the database.

The shared source tables are in `data/`, together with the feature table used by the mining stage and its data dictionary. `.streamlit/config.toml` holds the dashboard theme.

## The data

Five tables: `Dim_Date`, `Dim_Product`, `Dim_Supplier`, `Dim_Warehouse` and `Fact_Operations`, holding one year of purchase, sales and return operations plus weekly inventory snapshots for 80 products across 5 warehouses.

Inventory snapshots exist for 200 of the 400 possible product and warehouse pairs, so every stock and excess figure describes the recorded half of the network. That limit is stated in the report, and it is why the recommendations start with repairing data quality rather than with a network-wide stock cut.

`data/features_for_mining.csv` is the analysis table built from the five sources: one row per product, warehouse and month, 4,800 rows. `data/features_data_dictionary.md` explains every column and the cautions the mining stage has to respect. For example, return rate is left undefined rather than set to zero in a month where nothing was sold.

## Key results

The KPIs below are the Task 1 baselines. The targets are the Stage 1 targets proposed in the report. Average purchase order delay is net of early arrivals (a signed average); late orders alone were late by 9.0 days on average.

| KPI | Baseline | Stage 1 target |
|---|---|---|
| Excess stock, share of inventory value | 83.0% | 50% or less |
| Inventory turnover | 0.71 | 1.0 |
| Days of inventory | 513 | 365 or less |
| Delayed orders | 13.2% | 6% or less |
| On-time purchase orders | 46.6% | 70% or more |
| Average purchase order delay | 3.9 days | 2 days or less |
| Order cancellation rate | 4.9% | 2.5% or less |
| Purchase order fill rate | 92.6% | 97% or more |

Two further baselines: weeks of cover 66.9, and return rate 1.0%. The return rate depends on the definition: 1.0% is the Task 1 baseline, 1.04% divides by non-cancelled sales (Python and Streamlit), and 1.02% divides by all sales (Power BI). See Appendix A of the report. The Streamlit app shows ten KPI cards, the eight above plus weeks of cover and return rate.

What the analysis found:

- **Inventory.** 83% of inventory value sits above 26 weeks of demand. The clustering finds four inventory segments from weeks of cover and weekly demand, and two of them hold 129 of the 200 recorded positions and 88.4% of all excess stock: 57 severe excess slow movers and 72 high excess fast movers. The two groups need opposite actions, so they are treated separately in the recommendations.
- **Suppliers.** Suppliers 8, 9, 10 and 11 receive 37% of delivered purchase orders but produce 43% of late orders and 55% of delay days. Their late rate is 62.5% against 48.0% for the other eight, and their average delay, net of early arrivals, is 6.3 days against 2.5 (counting late orders only, 11.5 days against 7.1). Fixing them alone moves the late rate from 53.4% to about 48.0%, short of the 30% target, so supplier work is necessary and not sufficient.
- **Modelling.** The supplier and inventory clusters are strong enough to prioritise human review. The order-level classifiers are not: the best ROC-AUC is about 0.59 on the test set and 0.55 on later orders, against 0.50 for random guessing. The recommendation is therefore to use scorecards and segments, not automatic approve or reject.
- **Recommendations.** Seven, in order of priority: R1 reconcile purchasing and inventory data, R2 stop adding to the excess, R3 run an active clearance programme, R4 reduce stock at Bengaluru and Chennai first, R5 put suppliers 8, 9, 10 and 11 on an improvement plan, R6 set realistic expected dates for every supplier, and R7 record why customer orders fail. The action plan runs weeks 1 to 2, weeks 3 to 6, months 2 to 6 and months 4 to 12, with one guardrail: keep the share of snapshots below safety stock at or under 1%. Targets for delayed and cancelled orders cannot be promised from the current data.

## Running the code

**Python analysis (stage 6)**

```bash
pip install -r requirements.txt
```

The root `requirements.txt` covers stages 6 and 8. For the data mining notebooks also install `07-data-mining/requirements.txt` (adds seaborn and scikit-learn). Then open the notebooks in order, `notebooks/01_load_and_describe.ipynb` and `notebooks/02_trends_relationships_features.ipynb`, from Jupyter or VS Code. Each notebook resolves the project root itself, so it runs from inside the notebooks folder or from the project root. `06-python-eda/build_star.py` rebuilds the star schema tables from the seven clean source CSVs (not included in this repository; see its header for the expected folder), and `06-python-eda/VERIFICATION.md` records the checks run against the database.

**Data mining (stage 7)**

`07-data-mining/Task7_Data_Mining_main.ipynb` is the main deliverable and runs on the five tables bundled in `07-data-mining/data/`. `07-data-mining/Task7_Supplementary_Returns.ipynb` is the supplementary returns analysis. `07-data-mining/requirements.txt` lists the packages.

**Streamlit dashboard (stage 8)**

```bash
pip install -r 08-streamlit/requirements.txt
streamlit run 08-streamlit/app.py
```

The app reads `data/` and `07-data-mining/outputs/`, so it has to stay inside the repository next to those folders. It has five views: overview, inventory, suppliers, orders and returns, and data mining findings. The deployed version is at https://bidm-project.streamlit.app/ and deploys from this repository, branch `main`, main file path `08-streamlit/app.py`.

**Power BI dashboard (stage 9)**

Open `09-power bi/PowerBI_Dashboard.pbix` in Power BI Desktop. The folder also carries the four dimension tables and the model comparison file the dashboard reads.

## Tools

Python with pandas, numpy, matplotlib, seaborn and scikit-learn for the analysis and the models. SQL for the ETL, the database build and the OLAP operations. Streamlit and plotly for the interactive dashboard. Power BI for the second dashboard.
