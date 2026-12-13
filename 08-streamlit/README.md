# Task 8: Streamlit dashboard

Interactive dashboard for the BIDM supply chain project. It reads the warehouse tables in `../data/` and the Task 7 outputs in `../07-data-mining/outputs/`, so it must stay inside the repository next to those folders.

## Run locally

From the repository root:

```bash
pip install -r 08-streamlit/requirements.txt
streamlit run 08-streamlit/app.py
```

## What it shows

The interface uses a colour-coded KPI grid, animated gauges and charts, and a pill navigation bar. Only the selected view is drawn, so every chart fits its card. Motion is switched off automatically for visitors who prefer reduced motion.

Sidebar filters: warehouses, product categories, suppliers (purchase orders only) and an order date range.

| View | Content |
|---|---|
| Overview | 10 KPI cards, each against its Task 1 baseline and target; late and delayed orders by month; stock and excess by warehouse |
| Inventory | Task 7 inventory segments: excess by segment and warehouse, cover against demand, weekly stock value, 15 largest excess positions |
| Suppliers | Live supplier scorecard, delay frequency against size, reliability against late rate, highest late-risk purchase orders |
| Orders and returns | Delayed and cancelled orders by warehouse and category, units sold and returned by month |
| Data mining findings | Model A comparison, supplier and inventory findings from Task 7, recommendations |

## KPI definitions (same as Task 1)

With no filters the ten KPIs reproduce the Task 1 baselines: excess stock 83.0%, weeks of cover 66.9, turnover 0.71, days of inventory 513, return rate 1.0%, on-time POs 46.6%, average PO delay 3.9 days, fill rate 92.6%, delayed orders 13.2%, cancelled orders 4.9%.

- Stock, excess and weeks of cover use the last inventory snapshot up to the end date (31 August 2026 by default). Excess is stock above 26 weeks of average weekly demand, valued at unit cost. Demand is the full-year average of non-cancelled sales.
- Products with a missing unit cost (7, 23, 51, 62) are left out of every value.
- Turnover and days of inventory use cost of goods sold over the selected dates, annualised, against average inventory value in the same dates.
- Status on each card: on target, better than baseline, or off target (also off target when equal to the baseline).
- The Data mining tab shows fixed Task 7 results and does not change with the filters.

## Deploy on Streamlit Community Cloud

1. Push the repository to GitHub (including `.streamlit/config.toml` at the root, `08-streamlit/`, `data/` and `07-data-mining/outputs/`).
2. On share.streamlit.io choose the repository, branch `main` and main file path `08-streamlit/app.py`.
3. If the build cannot find streamlit or plotly, add `streamlit` and `plotly` to the root `requirements.txt` as well.
