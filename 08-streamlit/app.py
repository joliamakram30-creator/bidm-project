"""BIDM Task 8: interactive Streamlit dashboard (supply chain inventory data warehouse).

Run from the repository root:  streamlit run 08-streamlit/app.py
"""
import warnings

import numpy as np
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
import streamlit as st

import bidm_data as bd

warnings.filterwarnings("ignore")
st.set_page_config(page_title="Inventory and supplier performance", page_icon="📦", layout="wide")

# ------------------------------------------------------------------ look and feel
INK, BLUE, TEAL, AMBER, RED, GREY = "#14202E", "#1F5FA8", "#1B7F79", "#C98A12", "#B3263E", "#7A8794"
SEG_COLORS = {"Severe excess, slow-moving": RED, "High excess, fast-moving": "#E08A1E",
              "Moderate excess, slow-moving": "#8FA6BF", "Moderate excess, fast-moving": TEAL}
SUP_COLORS = {"Short delays": TEAL, "Long delays": RED}

st.markdown(f"""
<style>
@import url('https://fonts.googleapis.com/css2?family=Public+Sans:wght@400;500;600;700&display=swap');
h1, h2, h3, .kpi, .kpi * {{ font-family: 'Public Sans', sans-serif; }}
h1 {{ font-weight: 700; letter-spacing: -0.01em; margin-bottom: 0; }}
.sub {{ color: {GREY}; margin: 0 0 1.2rem 0; max-width: 62ch; }}
.kpi {{ border-left: 4px solid var(--c); padding: 0.35rem 0 0.35rem 0.8rem; margin-bottom: 1.1rem; }}
.kpi .l {{ font-size: 0.82rem; color: {GREY}; font-weight: 500; }}
.kpi .v {{ font-size: 1.85rem; font-weight: 700; color: {INK}; line-height: 1.15; font-variant-numeric: tabular-nums; }}
.kpi .t {{ font-size: 0.78rem; color: {GREY}; }}
.kpi .s {{ font-size: 0.78rem; font-weight: 600; color: var(--c); }}
</style>
""", unsafe_allow_html=True)


def show(fig, height=360):
    fig.update_layout(template="plotly_white", height=height, font_family="Public Sans",
                      margin=dict(l=10, r=10, t=40, b=10), legend=dict(orientation="h", y=-0.2, title=None),
                      title_font_size=15)
    try:
        st.plotly_chart(fig, width="stretch")
    except TypeError:                       # older Streamlit versions
        st.plotly_chart(fig, use_container_width=True)


def table(df, **kw):
    try:
        st.dataframe(df, width="stretch", hide_index=True, **kw)
    except TypeError:
        st.dataframe(df, use_container_width=True, hide_index=True, **kw)


def card(label, value, unit, baseline, target, higher_better, decimals=1):
    """KPI card: value, Task 1 baseline and target, and a status in words and colour."""
    if pd.isna(value):
        shown, status, color = "n/a", "No data in this selection", GREY
    else:
        shown = f"{value:,.{decimals}f}{unit}"
        v = round(value, decimals)            # compare what is displayed, so "same as baseline" is not misread
        on_target = v >= target if higher_better else v <= target
        improving = v > baseline if higher_better else v < baseline
        status, color = (("On target", TEAL) if on_target else
                         ("Better than baseline", AMBER) if improving else ("Off target", RED))
    arrow = "at least" if higher_better else "at most"
    st.markdown(f"""<div class="kpi" style="--c:{color}">
      <div class="l">{label}</div><div class="v">{shown}</div>
      <div class="s">{status}</div>
      <div class="t">Baseline {baseline:,.{decimals}f}{unit}, target {arrow} {target:,.{decimals}f}{unit}</div></div>""",
                unsafe_allow_html=True)


# ------------------------------------------------------------------ data and filters
data = st.cache_data(bd.load_all)()
ops, inv_seg, sup_seg, po_risk, models = (data[k] for k in ("ops", "inv_seg", "sup_seg", "po_risk", "models"))
dmin, dmax = bd.date_bounds(ops)

st.sidebar.header("Filters")
wh_all = sorted(ops["Warehouse_Name"].dropna().unique())
cat_all = sorted(ops["Category"].dropna().unique())
sup_all = sorted(ops["Supplier_Name"].dropna().unique())
wh = st.sidebar.multiselect("Warehouses", wh_all, default=wh_all)
cat = st.sidebar.multiselect("Product categories", cat_all, default=cat_all)
sup = st.sidebar.multiselect("Suppliers (purchase orders only)", sup_all, default=sup_all)
dr = st.sidebar.date_input("Order date range", value=(dmin.date(), dmax.date()),
                           min_value=dmin.date(), max_value=dmax.date())
st.sidebar.caption("The date range applies to orders, purchase orders, returns and the stock trend. "
                   "Stock position and excess use the last snapshot up to the end date, measured against "
                   "average weekly demand over the full year.")

if len(dr) != 2:
    st.info("Pick an end date to complete the range.")
    st.stop()
if not (wh and cat and sup):
    st.warning("Select at least one warehouse, one category and one supplier.")
    st.stop()
d0, d1 = pd.Timestamp(dr[0]), pd.Timestamp(dr[1])

k = bd.kpis(ops, wh, cat, sup, d0, d1)
trend = bd.monthly_trends(ops, wh, cat, sup, d0, d1)
end, asof = bd.inventory_view(ops, wh, cat, d1)

st.title("Inventory and supplier performance")
st.markdown('<p class="sub">Five distribution centres, 80 products and 12 suppliers, September 2025 to August 2026. '
            "Every figure is checked against the Task 1 baseline and target.</p>", unsafe_allow_html=True)

tab_ov, tab_inv, tab_sup, tab_ord, tab_dm = st.tabs(
    ["Overview", "Inventory", "Suppliers", "Orders and returns", "Data mining findings"])

# ------------------------------------------------------------------ overview
with tab_ov:
    r1 = st.columns(5)
    with r1[0]: card("Excess stock", k["excess_pct"], "%", 83, 50, False)
    with r1[1]: card("Weeks of cover (median product)", k["weeks_cover"], "", 67, 26, False, 0)
    with r1[2]: card("Inventory turnover per year", k["turnover"], "", 0.71, 1.0, True, 2)
    with r1[3]: card("Days of inventory", k["dsi"], "", 513, 365, False, 0)
    with r1[4]: card("Return rate", k["return_pct"], "%", 1.0, 0.8, False)
    r2 = st.columns(5)
    with r2[0]: card("On-time purchase orders", k["ontime_po"], "%", 46.6, 70, True)
    with r2[1]: card("Average PO delay (days)", k["avg_delay"], "", 3.9, 2, False)
    with r2[2]: card("PO receipt fill rate", k["fill_rate"], "%", 92.6, 97, True)
    with r2[3]: card("Delayed sales orders", k["delayed_pct"], "%", 13.2, 6, False)
    with r2[4]: card("Cancelled sales orders", k["cancel_pct"], "%", 4.9, 2.5, False)

    c1, c2 = st.columns(2)
    with c1:
        f = go.Figure()
        f.add_scatter(x=trend["Month"], y=trend["late_po_pct"], name="Late purchase orders", line=dict(color=RED, width=3))
        f.add_scatter(x=trend["Month"], y=trend["delayed_order_pct"], name="Delayed sales orders", line=dict(color=BLUE, width=3))
        f.update_layout(title="Late and delayed orders by month", yaxis_title="% of orders", yaxis_rangemode="tozero")
        show(f)
    with c2:
        if len(end):
            by = end.groupby("Warehouse_Name")[["stock_value", "excess_value"]].sum().div(1e6).reset_index()
            f = go.Figure()
            f.add_bar(x=by["Warehouse_Name"], y=by["stock_value"] - by["excess_value"], name="Stock within 26 weeks of demand", marker_color=TEAL)
            f.add_bar(x=by["Warehouse_Name"], y=by["excess_value"], name="Excess stock", marker_color=RED)
            f.update_layout(barmode="stack", yaxis_title="INR million",
                            title=f"Stock value by warehouse on {asof:%d %b %Y}")
            show(f)
        else:
            st.info("No inventory snapshot up to the selected end date.")
    if len(end):
        st.caption(f"Stock value INR {k['stock_value']/1e6:,.0f}M, of which INR {k['excess_value']/1e6:,.0f}M is above "
                   "26 weeks of demand. Products with a missing unit cost are left out of every value.")

# ------------------------------------------------------------------ inventory
with tab_inv:
    seg = inv_seg[inv_seg["Warehouse_Name"].isin(wh) & inv_seg["Category"].isin(cat)].copy()
    st.caption("Segments come from the Task 7 K-Means model (200 product-warehouse pairs with inventory records, "
               "values as of 31 August 2026).")
    c1, c2 = st.columns(2)
    with c1:
        v = seg.dropna(subset=["excess_value_end"]).groupby(["segment", "Warehouse_Name"])["excess_value_end"].sum().div(1e6).reset_index()
        f = px.bar(v, x="excess_value_end", y="segment", color="Warehouse_Name", orientation="h",
                   color_discrete_sequence=[BLUE, TEAL, AMBER, RED, GREY],
                   labels={"excess_value_end": "Excess stock, INR million", "segment": "", "Warehouse_Name": "Warehouse"},
                   title="Where the excess stock sits")
        f.update_yaxes(categoryorder="total ascending")
        show(f)
    with c2:
        s = seg.dropna(subset=["weeks_of_cover"])
        f = px.scatter(s, x="weekly_demand", y="weeks_of_cover", color="segment", color_discrete_map=SEG_COLORS,
                       hover_data=["Product_Name", "Warehouse_Name"], log_x=True, log_y=True,
                       labels={"weekly_demand": "Weekly demand (units, log scale)", "weeks_of_cover": "Weeks of cover (log scale)", "segment": "Segment"},
                       title="Each product-warehouse pair by speed and cover")
        f.add_hline(y=26, line_dash="dash", line_color=GREY, annotation_text="26-week limit")
        show(f)
    t = bd.stock_trend(ops, wh, cat, d0, d1)
    if len(t):
        f = px.line(t, x="Date", y=t["value"] / 1e6, color="Warehouse_Name", color_discrete_sequence=[BLUE, TEAL, AMBER, RED, GREY],
                    labels={"y": "Stock value, INR million", "Warehouse_Name": "Warehouse"}, title="Weekly stock value")
        show(f, 320)
    st.subheader("Largest excess positions")
    top = (seg.dropna(subset=["excess_value_end"]).nlargest(15, "excess_value_end")
              [["Product_Name", "Warehouse_Name", "segment", "weeks_of_cover", "stock_value_end", "excess_value_end"]]
              .rename(columns={"Product_Name": "Product", "Warehouse_Name": "Warehouse", "segment": "Segment",
                               "weeks_of_cover": "Weeks of cover", "stock_value_end": "Stock value (INR)",
                               "excess_value_end": "Excess value (INR)"}))
    table(top.round(0))

# ------------------------------------------------------------------ suppliers
with tab_sup:
    pos = bd.po_frame(ops, wh, cat, sup, d0, d1)
    card_df = bd.supplier_scorecard(pos, sup_seg)
    if card_df.empty:
        st.info("No delivered purchase orders in this selection.")
    else:
        c1, c2 = st.columns(2)
        with c1:
            f = px.scatter(card_df, x="late_rate", y="avg_delay_days", size="delivered_pos", color="segment",
                           color_discrete_map=SUP_COLORS, hover_name="Supplier_Name",
                           labels={"late_rate": "Late purchase orders, %", "avg_delay_days": "Average delay, days",
                                   "delivered_pos": "Delivered POs", "segment": "Task 7 segment"},
                           title="Frequency against size of delays")
            show(f)
        with c2:
            r = card_df.dropna(subset=["reliability"])
            f = px.scatter(r, x="reliability", y="late_rate", color="segment", color_discrete_map=SUP_COLORS,
                           hover_name="Supplier_Name",
                           labels={"reliability": "Reliability score", "late_rate": "Late purchase orders, %", "segment": "Task 7 segment"},
                           title="Reliability score against late rate")
            show(f)
        st.subheader("Supplier scorecard")
        sc = card_df.rename(columns={"Supplier_Name": "Supplier", "delivered_pos": "Delivered POs", "late_rate": "Late %",
                                     "avg_delay_days": "Avg delay (days)", "fill_rate": "Fill rate %",
                                     "reliability": "Reliability", "segment": "Segment"}).drop(columns="Supplier_Key")
        table(sc.sort_values("Avg delay (days)", ascending=False).round(2))

    st.subheader("Purchase orders with the highest late-risk score")
    st.caption("Scores come from the Task 7 Random Forest and are out-of-fold historical scores on delivered orders, "
               "not forecasts. The model is weak at order level, so use them to see which suppliers drive the risk.")
    risk = po_risk[po_risk["Supplier_Name"].isin(sup) & po_risk["order_date"].between(d0, d1)]
    table(risk.nlargest(15, "late_risk_score")[["Source_ID", "Supplier_Name", "order_date", "planned_days", "delay_days", "late", "late_risk_score"]]
          .rename(columns={"Source_ID": "PO", "Supplier_Name": "Supplier", "order_date": "Order date",
                           "planned_days": "Planned days", "delay_days": "Delay (days)", "late": "Late (1 = yes)",
                           "late_risk_score": "Risk score"}))

# ------------------------------------------------------------------ orders and returns
with tab_ord:
    sales = bd.sales_frame(ops, wh, cat, d0, d1)
    if sales.empty:
        st.info("No sales orders in this selection.")
    else:
        c1, c2 = st.columns(2)
        for col, by, title in ((c1, "Warehouse_Name", "by warehouse"), (c2, "Category", "by product category")):
            with col:
                m = (sales.groupby(by)["Status"].value_counts(normalize=True).mul(100).rename("pct").reset_index())
                m = m[m["Status"].isin(["Delayed", "Cancelled"])]
                f = px.bar(m, x=by, y="pct", color="Status", barmode="group",
                           color_discrete_map={"Delayed": BLUE, "Cancelled": RED},
                           labels={"pct": "% of orders", by: ""}, title=f"Delayed and cancelled orders {title}")
                show(f, 320)
        c3, c4 = st.columns(2)
        with c3:
            f = go.Figure()
            f.add_bar(x=trend["Month"], y=trend["units_sold"], name="Units sold", marker_color=BLUE)
            f.update_layout(title="Units sold by month", yaxis_title="Units")
            show(f, 320)
        with c4:
            f = go.Figure()
            f.add_scatter(x=trend["Month"], y=trend["units_returned"], name="Units returned", line=dict(color=RED, width=3))
            f.update_layout(title="Units returned by month", yaxis_title="Units", yaxis_rangemode="tozero")
            show(f, 320)

# ------------------------------------------------------------------ data mining
with tab_dm:
    st.caption("Results of Task 7. These are fixed model outputs and do not change with the filters.")
    m = models[models["Model"] != "Baseline (majority class)"]
    f = go.Figure()
    for col, name, colr in (("ROC-AUC", "Test split", BLUE), ("CV ROC-AUC (mean)", "5-fold cross-validation", TEAL),
                            ("Time-split ROC-AUC", "Time-based split", AMBER)):
        f.add_bar(x=m["Model"], y=m[col], name=name, marker_color=colr)
    f.add_hline(y=0.5, line_dash="dash", line_color=GREY, annotation_text="Random guessing = 0.5")
    f.update_layout(title="Model A: can we predict which purchase orders arrive late?", yaxis_range=[0.4, 0.7],
                    yaxis_title="ROC-AUC", barmode="group")
    show(f)
    long_ = sup_seg[sup_seg["segment"] == "Long delays"]
    top2 = inv_seg.groupby("segment")["excess_value_end"].sum().nlargest(2)
    tot_ex = inv_seg["excess_value_end"].sum()
    st.markdown(f"""
**What the models say**
- **Suppliers drive lateness, individual orders are hard to predict.** The best model reaches a ROC-AUC of
  {m['ROC-AUC'].max():.2f}, only a little above random. The supplier is the one signal that matters.
- **{len(long_)} suppliers form the long-delay segment** ({', '.join(str(int(x)) for x in long_['Supplier_Key'])}). They handle
  {long_['n_po'].sum() / sup_seg['n_po'].sum() * 100:.0f}% of the purchase orders and average
  {long_['avg_delay_days'].mean():.1f} days late, against {sup_seg[sup_seg['segment'] != 'Long delays']['avg_delay_days'].mean():.1f} for the others.
- **Two inventory segments hold {top2.sum() / tot_ex * 100:.0f}% of the excess stock:** {top2.index[0].lower()} and {top2.index[1].lower()}.

**Recommendations**
1. Put the long-delay suppliers on a performance plan with penalties, buffer lead times or a second source, and set
   expected delivery dates from observed lead times.
2. Pause or cut replenishment for the severe-excess, slow-moving pairs, and review order quantities and reorder points
   for the high-excess, fast-moving pairs.
3. Fixing the worst suppliers alone moves late purchase orders from about 53% to 48%. Reaching the 30% target needs
   better delivery dates for every supplier.
""")
    st.subheader("Model A comparison")
    table(models.round(3))
