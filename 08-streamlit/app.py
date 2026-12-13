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

# ------------------------------------------------------------------ palette
INK, GREY = "#1B1F3B", "#6B7090"
VIOLET, BLUE, TEAL, GREEN = "#6C5CE7", "#3A86FF", "#00B8A9", "#2EB872"
ORANGE, AMBER, PINK, RED = "#FF8A3D", "#FFB020", "#E83F8C", "#FF4D6D"
PALETTE = [VIOLET, TEAL, ORANGE, PINK, BLUE, AMBER]
SEG_COLORS = {"Severe excess, slow-moving": RED, "High excess, fast-moving": ORANGE,
              "Moderate excess, slow-moving": "#8EA2FF", "Moderate excess, fast-moving": TEAL}
SUP_COLORS = {"Short delays": TEAL, "Long delays": RED}

CSS = """
<style>
@import url('https://fonts.googleapis.com/css2?family=Public+Sans:wght@400;500;600;700&family=Sora:wght@600;700;800&display=swap');

.stApp { background: linear-gradient(180deg, #F1F2FF 0px, #FFFFFF 520px); }
html, body, .stMarkdown, p, label, li { font-family: 'Public Sans', sans-serif; }
h1, h2, h3, .kpi .v, .tile .big, .hero h1 { font-family: 'Sora', 'Public Sans', sans-serif; }

@keyframes rise   { from { opacity: 0; transform: translateY(18px); } to { opacity: 1; transform: none; } }
@keyframes grow   { from { width: 0; } }
@keyframes pulse  { 0% { box-shadow: 0 0 0 0 rgba(255,77,109,.55); } 70% { box-shadow: 0 0 0 8px rgba(255,77,109,0); } 100% { box-shadow: 0 0 0 0 rgba(255,77,109,0); } }
@keyframes flow   { 0% { background-position: 0% 50%; } 50% { background-position: 100% 50%; } 100% { background-position: 0% 50%; } }
@keyframes drift1 { 0%,100% { transform: translate(0,0) scale(1); } 50% { transform: translate(40px,22px) scale(1.15); } }
@keyframes drift2 { 0%,100% { transform: translate(0,0) scale(1); } 50% { transform: translate(-34px,-18px) scale(1.2); } }

/* ---------- hero banner */
.hero { position: relative; overflow: hidden; border-radius: 24px; padding: 30px 34px 24px; margin: 0 0 1.4rem 0;
        color: #fff; background: linear-gradient(120deg, #2B2D8F, #6C5CE7, #00B8A9, #3A86FF, #6C5CE7);
        background-size: 320% 320%; animation: flow 16s ease infinite, rise .7s both;
        box-shadow: 0 18px 40px rgba(60,60,160,.25); }
.hero h1 { color: #fff; font-weight: 800; font-size: 2.3rem; letter-spacing: -0.02em; margin: 0 0 6px 0; padding: 0; position: relative; }
.hero p  { color: rgba(255,255,255,.92); max-width: 64ch; margin: 0 0 16px 0; position: relative; }
.blob { position: absolute; border-radius: 50%; filter: blur(2px); opacity: .28; background: #fff; }
.blob.b1 { width: 220px; height: 220px; right: -50px; top: -80px; animation: drift1 11s ease-in-out infinite; }
.blob.b2 { width: 150px; height: 150px; right: 220px; bottom: -70px; background: #FFB020; animation: drift2 9s ease-in-out infinite; }
.chips { display: flex; flex-wrap: wrap; gap: 8px; position: relative; }
.chips span { background: rgba(255,255,255,.18); border: 1px solid rgba(255,255,255,.35); backdrop-filter: blur(4px);
              border-radius: 999px; padding: 4px 13px; font-size: .82rem; font-weight: 500; transition: transform .2s, background .2s; }
.chips span:hover { transform: translateY(-2px); background: rgba(255,255,255,.3); }

/* ---------- KPI cards */
.kpi { position: relative; overflow: hidden; border-radius: 18px; padding: 16px 16px 13px; margin-bottom: 1rem;
       background: linear-gradient(150deg, #FFFFFF 35%, var(--tint)); border: 1px solid var(--edge);
       box-shadow: 0 4px 14px rgba(40,40,120,.07); animation: rise .65s cubic-bezier(.2,.8,.2,1) both; animation-delay: var(--d);
       transition: transform .25s ease, box-shadow .25s ease; }
.kpi::before { content: ""; position: absolute; left: 0; right: 0; top: 0; height: 5px; background: linear-gradient(90deg, var(--c), var(--c2)); }
.kpi:hover { transform: translateY(-5px); box-shadow: 0 16px 30px var(--glow); }
.kpi .top { display: flex; align-items: center; gap: 9px; }
.kpi .ico { width: 34px; height: 34px; border-radius: 50%; display: grid; place-items: center; font-size: 1.05rem;
            background: var(--tint); border: 1px solid var(--edge); transition: transform .35s; }
.kpi:hover .ico { transform: rotate(-14deg) scale(1.18); }
.kpi .l { font-size: .84rem; font-weight: 600; color: #3B4070; line-height: 1.2; }
.kpi .v { font-size: 2rem; font-weight: 700; color: #1B1F3B; margin: 8px 0 6px; font-variant-numeric: tabular-nums; }
.pill { display: inline-flex; align-items: center; gap: 6px; border-radius: 999px; padding: 2px 10px; font-size: .74rem; font-weight: 700; }
.pill i { width: 8px; height: 8px; border-radius: 50%; background: currentColor; display: inline-block; }
.pill.ok  { background: #DDF7EA; color: #0E7A4A; }
.pill.mid { background: #FFF0CF; color: #8A5A00; }
.pill.bad { background: #FFE0E6; color: #B0213F; }
.pill.bad i { animation: pulse 1.6s infinite; }
.kpi .bar { height: 7px; border-radius: 99px; background: rgba(27,31,59,.09); margin: 11px 0 6px; overflow: hidden; }
.kpi .bar b { display: block; height: 100%; width: var(--w); border-radius: 99px;
              background: linear-gradient(90deg, var(--c), var(--c2)); animation: grow 1.3s .35s cubic-bezier(.2,.8,.2,1) both; }
.kpi .t { font-size: .74rem; color: #5A5F86; }

/* ---------- insight tiles */
.tile { border-radius: 18px; padding: 18px 20px; color: #fff; margin-bottom: 1rem; position: relative; overflow: hidden;
        background: linear-gradient(135deg, var(--c), var(--c2)); animation: rise .7s both; animation-delay: var(--d);
        box-shadow: 0 10px 24px var(--glow); transition: transform .25s; min-height: 150px; }
.tile:hover { transform: translateY(-4px) rotate(-.4deg); }
.tile .big, .tile .txt { position: relative; z-index: 1; }
.tile .txt { padding-right: 2.8rem; }
.tile .big { font-size: 2.3rem; font-weight: 800; line-height: 1.05; }
.tile .txt { font-size: .92rem; margin-top: 6px; color: rgba(255,255,255,.95); }
.tile .ghost { position: absolute; right: 14px; bottom: 6px; font-size: 3rem; opacity: .2; pointer-events: none; transition: transform .5s; }
.tile:hover .ghost { transform: scale(1.25) rotate(10deg); }
.panel { margin-bottom: 1.2rem; border-radius: 16px; padding: 4px 22px 4px; background: #fff; border-left: 6px solid #6C5CE7;
         box-shadow: 0 6px 18px rgba(60,60,140,.08); animation: rise .7s both; }

/* ---------- section headings, charts and tables */
h3 { position: relative; padding-bottom: 6px; }
h3::after { content: ""; position: absolute; left: 0; bottom: 0; height: 3px; width: 56px; border-radius: 3px;
            background: linear-gradient(90deg, #6C5CE7, #00B8A9); transition: width .4s; }
h3:hover::after { width: 140px; }
div[data-testid="stPlotlyChart"], div[data-testid="stDataFrame"] {
    background: #fff; border-radius: 18px; padding: 8px; box-shadow: 0 6px 20px rgba(60,60,140,.08);
    animation: rise .7s both; transition: transform .25s, box-shadow .25s; }
div[data-testid="stPlotlyChart"]:hover { transform: translateY(-3px); box-shadow: 0 14px 30px rgba(60,60,140,.16); }

/* ---------- navigation pills (segmented control; works on old and new Streamlit) */
[data-testid="stButtonGroup"] [role="radiogroup"] { gap: 8px; flex-wrap: wrap; background: transparent !important; border: none !important; padding: 0 !important; }
[data-testid="stButtonGroup"] button[data-variant="segmented_control"], [data-testid="stButtonGroup"] button[kind^="segmented_control"] {
    height: 42px; border-radius: 999px !important; padding: 0 22px; background: #E9EBFF !important; border: none !important;
    transition: transform .2s, background .25s, box-shadow .25s; }
[data-testid="stButtonGroup"] button[data-variant="segmented_control"]:hover, [data-testid="stButtonGroup"] button[kind^="segmented_control"]:hover {
    transform: translateY(-2px); background: #DADDFF !important; }
[data-testid="stButtonGroup"] button[aria-checked="true"], [data-testid="stButtonGroup"] button[kind="segmented_controlActive"],
[data-testid="stButtonGroup"] button[aria-checked="true"]:hover, [data-testid="stButtonGroup"] button[kind="segmented_controlActive"]:hover {
    background: linear-gradient(90deg, #6C5CE7, #3A86FF) !important; box-shadow: 0 8px 18px rgba(108,92,231,.35); }
[data-testid="stButtonGroup"] button[aria-checked="true"] p, [data-testid="stButtonGroup"] button[kind="segmented_controlActive"] p { color: #fff !important; font-weight: 700; }
[data-testid="stButtonGroup"] { margin-bottom: .6rem; }

/* ---------- sidebar */
section[data-testid="stSidebar"] { background: linear-gradient(185deg, #1B1F3B 0%, #2B2D8F 70%, #4B3FC4 100%); }
section[data-testid="stSidebar"] label p, section[data-testid="stSidebar"] h2,
section[data-testid="stSidebar"] [data-testid="stCaptionContainer"] { color: #ECEBFF !important; }
span[data-tag], span[data-baseweb="tag"] { background: linear-gradient(90deg, #6C5CE7, #3A86FF) !important; border-radius: 999px !important; }
span[data-tag] *, span[data-baseweb="tag"] span { color: #fff !important; }

@media (prefers-reduced-motion: reduce) { * { animation: none !important; transition: none !important; } }
</style>
"""
st.markdown(CSS, unsafe_allow_html=True)


# ------------------------------------------------------------------ helpers
def rgba(hex_color, a):
    h = hex_color.lstrip("#")
    return f"rgba({int(h[0:2], 16)},{int(h[2:4], 16)},{int(h[4:6], 16)},{a})"


def show(fig, height=360, margin=None):
    fig.update_layout(template="plotly_white", height=height, font_family="Public Sans, sans-serif", font_color=INK,
                      margin=margin or dict(l=10, r=10, t=46, b=10), legend=dict(orientation="h", y=-0.32, title=None),
                      title_font=dict(size=15, family="Sora, sans-serif"), colorway=PALETTE,
                      hoverlabel=dict(font_family="Public Sans, sans-serif"), transition=dict(duration=500, easing="cubic-in-out"))
    fig.update_traces(marker_cornerradius=7, selector=dict(type="bar"))
    try:
        st.plotly_chart(fig, width="stretch")
    except TypeError:                       # older Streamlit versions
        st.plotly_chart(fig, use_container_width=True)


def table(df, **kw):
    try:
        st.dataframe(df, width="stretch", hide_index=True, **kw)
    except TypeError:
        st.dataframe(df, use_container_width=True, hide_index=True, **kw)


def card(idx, icon, label, value, unit, baseline, target, higher_better, c1, c2, decimals=1):
    """KPI card: value, status in words and colour, and progress from the Task 1 baseline to the target."""
    if pd.isna(value):
        shown, status, cls, pct = "n/a", "No data in this selection", "mid", 0
    else:
        shown = f"{value:,.{decimals}f}{unit}"
        v = round(value, decimals)            # compare what is displayed, so "same as baseline" is not misread
        on_target = v >= target if higher_better else v <= target
        improving = v > baseline if higher_better else v < baseline
        status, cls = (("On target", "ok") if on_target else
                       ("Better than baseline", "mid") if improving else ("Off target", "bad"))
        pct = float(np.clip((value - baseline) / (target - baseline), 0, 1)) * 100
    way = "at least" if higher_better else "at most"
    st.markdown(f"""<div class="kpi" style="--c:{c1};--c2:{c2};--tint:{rgba(c1, .13)};--edge:{rgba(c1, .35)};--glow:{rgba(c1, .30)};--d:{idx * 0.07:.2f}s">
      <div class="top"><span class="ico">{icon}</span><span class="l">{label}</span></div>
      <div class="v">{shown}</div>
      <span class="pill {cls}"><i></i>{status}</span>
      <div class="bar"><b style="--w:{pct:.0f}%"></b></div>
      <div class="t">{pct:.0f}% of the way from baseline {baseline:,.{decimals}f}{unit} to target {way} {target:,.{decimals}f}{unit}</div>
      </div>""", unsafe_allow_html=True)


def tile(idx, icon, big, text, c1, c2):
    st.markdown(f"""<div class="tile" style="--c:{c1};--c2:{c2};--glow:{rgba(c1, .35)};--d:{idx * 0.1:.1f}s">
      <span class="ghost">{icon}</span><div class="big">{big}</div><div class="txt">{text}</div></div>""",
                unsafe_allow_html=True)


def gauge(title, value, rng, steps, target):
    if pd.isna(value):
        return
    f = go.Figure(go.Indicator(
        mode="gauge+number", value=value, number=dict(suffix="%", font=dict(family="Sora, sans-serif", size=34, color=INK)),
        title=dict(text=title, font=dict(size=14, family="Sora, sans-serif")),
        gauge=dict(axis=dict(range=rng), bar=dict(color=VIOLET, thickness=0.3), borderwidth=0,
                   steps=[dict(range=[a, b], color=c) for a, b, c in steps],
                   threshold=dict(line=dict(color=INK, width=4), thickness=0.85, value=target))))
    show(f, 250, margin=dict(l=34, r=34, t=70, b=10))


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

chips = [f"{len(wh)} of {len(wh_all)} warehouses", f"{len(cat)} of {len(cat_all)} categories",
         f"{len(sup)} of {len(sup_all)} suppliers", f"{d0:%d %b %Y} to {d1:%d %b %Y}"]
if asof is not None:
    chips.append(f"Stock as of {asof:%d %b %Y}")
st.markdown(f"""<div class="hero"><div class="blob b1"></div><div class="blob b2"></div>
  <h1>Inventory and supplier performance</h1>
  <p>Five distribution centres, 80 products and 12 suppliers, September 2025 to August 2026.
  Every figure is checked against the Task 1 baseline and target.</p>
  <div class="chips">{''.join(f'<span>{c}</span>' for c in chips)}</div></div>""", unsafe_allow_html=True)

VIEWS = ["Overview", "Inventory", "Suppliers", "Orders and returns", "Data mining findings"]
if hasattr(st, "segmented_control"):
    view = st.segmented_control("View", VIEWS, default=VIEWS[0], key="view", label_visibility="collapsed") or VIEWS[0]
else:                                       # older Streamlit versions
    view = st.radio("View", VIEWS, horizontal=True, key="view", label_visibility="collapsed")

# ------------------------------------------------------------------ overview
if view == "Overview":
    r1 = st.columns(5)
    with r1[0]: card(0, "📦", "Excess stock", k["excess_pct"], "%", 83, 50, False, RED, PINK)
    with r1[1]: card(1, "⏳", "Weeks of cover (median product)", k["weeks_cover"], "", 67, 26, False, VIOLET, BLUE, 0)
    with r1[2]: card(2, "🔄", "Inventory turnover per year", k["turnover"], "", 0.71, 1.0, True, BLUE, TEAL, 2)
    with r1[3]: card(3, "📅", "Days of inventory", k["dsi"], "", 513, 365, False, "#00A6D6", VIOLET, 0)
    with r1[4]: card(4, "↩️", "Return rate", k["return_pct"], "%", 1.0, 0.8, False, ORANGE, AMBER)
    r2 = st.columns(5)
    with r2[0]: card(5, "🚚", "On-time purchase orders", k["ontime_po"], "%", 46.6, 70, True, TEAL, GREEN)
    with r2[1]: card(6, "⏱️", "Average PO delay (days)", k["avg_delay"], "", 3.9, 2, False, AMBER, ORANGE)
    with r2[2]: card(7, "✅", "PO receipt fill rate", k["fill_rate"], "%", 92.6, 97, True, GREEN, TEAL)
    with r2[3]: card(8, "🕒", "Delayed sales orders", k["delayed_pct"], "%", 13.2, 6, False, PINK, VIOLET)
    with r2[4]: card(9, "🚫", "Cancelled sales orders", k["cancel_pct"], "%", 4.9, 2.5, False, RED, ORANGE)

    st.subheader("Where we stand against the target")
    g = st.columns(3)
    with g[0]:
        gauge("Excess stock", k["excess_pct"], [0, 100], [(0, 50, "#C9F2DD"), (50, 83, "#FFE9B8"), (83, 100, "#FFD1DA")], 50)
    with g[1]:
        gauge("On-time purchase orders", k["ontime_po"], [0, 100], [(0, 46.6, "#FFD1DA"), (46.6, 70, "#FFE9B8"), (70, 100, "#C9F2DD")], 70)
    with g[2]:
        gauge("Delayed sales orders", k["delayed_pct"], [0, 25], [(0, 6, "#C9F2DD"), (6, 13.2, "#FFE9B8"), (13.2, 25, "#FFD1DA")], 6)
    st.caption("The dark marker is the Task 1 target. Green means on target, amber better than the baseline, red no better than the baseline.")

    c1, c2 = st.columns(2)
    with c1:
        f = go.Figure()
        f.add_scatter(x=trend["Month"], y=trend["late_po_pct"], name="Late purchase orders", mode="lines+markers",
                      line=dict(color=RED, width=3, shape="spline"), marker=dict(size=8),
                      fill="tozeroy", fillcolor=rgba(RED, .10))
        f.add_scatter(x=trend["Month"], y=trend["delayed_order_pct"], name="Delayed sales orders", mode="lines+markers",
                      line=dict(color=VIOLET, width=3, shape="spline"), marker=dict(size=8),
                      fill="tozeroy", fillcolor=rgba(VIOLET, .10))
        f.update_layout(title="Late and delayed orders by month", yaxis_title="% of orders", yaxis_rangemode="tozero")
        show(f)
    with c2:
        if len(end):
            by = end.groupby("Warehouse_Name")[["stock_value", "excess_value"]].sum().div(1e6).reset_index()
            f = go.Figure()
            f.add_bar(x=by["Warehouse_Name"], y=by["stock_value"] - by["excess_value"], name="Stock within 26 weeks of demand", marker_color=TEAL)
            f.add_bar(x=by["Warehouse_Name"], y=by["excess_value"], name="Excess stock", marker_color=RED)
            f.update_layout(barmode="stack", yaxis_title="INR million", title=f"Stock value by warehouse on {asof:%d %b %Y}")
            show(f)
        else:
            st.info("No inventory snapshot up to the selected end date.")
    if len(end):
        st.caption(f"Stock value INR {k['stock_value']/1e6:,.0f}M, of which INR {k['excess_value']/1e6:,.0f}M is above "
                   "26 weeks of demand. Products with a missing unit cost are left out of every value.")

# ------------------------------------------------------------------ inventory
if view == "Inventory":
    seg = inv_seg[inv_seg["Warehouse_Name"].isin(wh) & inv_seg["Category"].isin(cat)].copy()
    st.caption("Segments come from the Task 7 K-Means model (200 product-warehouse pairs with inventory records, "
               "values as of 31 August 2026).")
    c1, c2 = st.columns(2)
    with c1:
        v = seg.dropna(subset=["excess_value_end"]).groupby(["segment", "Warehouse_Name"])["excess_value_end"].sum().div(1e6).reset_index()
        f = px.bar(v, x="excess_value_end", y="segment", color="Warehouse_Name", orientation="h", color_discrete_sequence=PALETTE,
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
        f.update_traces(marker=dict(size=10, opacity=.85, line=dict(width=1, color="#fff")), selector=dict(mode="markers"))
        if len(s):
            f.add_scatter(x=[s["weekly_demand"].min(), s["weekly_demand"].max()], y=[26, 26], mode="lines",
                          line=dict(color=GREY, dash="dash", width=2), name="26-week limit")
        show(f)
    t = bd.stock_trend(ops, wh, cat, d0, d1)
    if len(t):
        f = px.line(t, x="Date", y=t["value"] / 1e6, color="Warehouse_Name", color_discrete_sequence=PALETTE,
                    labels={"y": "Stock value, INR million", "Warehouse_Name": "Warehouse"}, title="Weekly stock value")
        f.update_traces(line=dict(width=3))
        show(f, 320)
    st.subheader("Largest excess positions")
    top = (seg.dropna(subset=["excess_value_end"]).nlargest(15, "excess_value_end")
              [["Product_Name", "Warehouse_Name", "segment", "weeks_of_cover", "stock_value_end", "excess_value_end"]]
              .rename(columns={"Product_Name": "Product", "Warehouse_Name": "Warehouse", "segment": "Segment",
                               "weeks_of_cover": "Weeks of cover", "stock_value_end": "Stock value (INR M)",
                               "excess_value_end": "Excess value (INR M)"}))
    top["Weeks of cover"] = top["Weeks of cover"].round(0)
    top["Stock value (INR M)"] = (top["Stock value (INR M)"] / 1e6).round(2)
    top["Excess value (INR M)"] = (top["Excess value (INR M)"] / 1e6).round(2)
    table(top)

# ------------------------------------------------------------------ suppliers
if view == "Suppliers":
    pos = bd.po_frame(ops, wh, cat, sup, d0, d1)
    card_df = bd.supplier_scorecard(pos, sup_seg)
    if card_df.empty:
        st.info("No delivered purchase orders in this selection.")
    else:
        c1, c2 = st.columns(2)
        with c1:
            f = px.scatter(card_df, x="late_rate", y="avg_delay_days", size="delivered_pos", color="segment",
                           color_discrete_map=SUP_COLORS, hover_name="Supplier_Name", size_max=38,
                           labels={"late_rate": "Late purchase orders, %", "avg_delay_days": "Average delay, days",
                                   "delivered_pos": "Delivered POs", "segment": "Task 7 segment"},
                           title="Frequency against size of delays")
            f.update_traces(marker=dict(opacity=.8, line=dict(width=2, color="#fff")))
            show(f)
        with c2:
            r = card_df.dropna(subset=["reliability"])
            f = px.scatter(r, x="reliability", y="late_rate", color="segment", color_discrete_map=SUP_COLORS,
                           hover_name="Supplier_Name",
                           labels={"reliability": "Reliability score", "late_rate": "Late purchase orders, %", "segment": "Task 7 segment"},
                           title="Reliability score against late rate")
            f.update_traces(marker=dict(size=14, opacity=.85, line=dict(width=2, color="#fff")))
            show(f)
        st.subheader("Supplier scorecard")
        sc = card_df.rename(columns={"Supplier_Name": "Supplier", "delivered_pos": "Delivered POs", "late_rate": "Late %",
                                     "avg_delay_days": "Avg delay (days)", "fill_rate": "Fill rate %",
                                     "reliability": "Reliability", "segment": "Segment"}).drop(columns="Supplier_Key")
        sc["Reliability"] = sc["Reliability"].map(lambda x: "n/a" if pd.isna(x) else f"{x:.2f}")
        table(sc.sort_values("Avg delay (days)", ascending=False).round(2))

    st.subheader("Purchase orders with the highest late-risk score")
    st.caption("Scores come from the Task 7 Random Forest and are out-of-fold historical scores on delivered orders, "
               "not forecasts. The model is weak at order level, so use them to see which suppliers drive the risk.")
    risk = po_risk[po_risk["Supplier_Name"].isin(sup) & po_risk["order_date"].between(d0, d1)]
    risk = risk.assign(order_date=risk["order_date"].dt.strftime("%Y-%m-%d"))
    table(risk.nlargest(15, "late_risk_score")[["Source_ID", "Supplier_Name", "order_date", "planned_days", "delay_days", "late", "late_risk_score"]]
          .rename(columns={"Source_ID": "PO", "Supplier_Name": "Supplier", "order_date": "Order date",
                           "planned_days": "Planned days", "delay_days": "Delay (days)", "late": "Late (1 = yes)",
                           "late_risk_score": "Risk score"}))

# ------------------------------------------------------------------ orders and returns
if view == "Orders and returns":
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
                           color_discrete_map={"Delayed": VIOLET, "Cancelled": PINK},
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
            f.add_scatter(x=trend["Month"], y=trend["units_returned"], name="Units returned", mode="lines+markers",
                          line=dict(color=ORANGE, width=3, shape="spline"), marker=dict(size=9),
                          fill="tozeroy", fillcolor=rgba(ORANGE, .14))
            f.update_layout(title="Units returned by month", yaxis_title="Units", yaxis_rangemode="tozero")
            show(f, 320)

# ------------------------------------------------------------------ data mining
if view == "Data mining findings":
    st.caption("Results of Task 7. These are fixed model outputs and do not change with the filters.")
    m = models[models["Model"] != "Baseline (majority class)"]
    long_ = sup_seg[sup_seg["segment"] == "Long delays"]
    top2 = inv_seg.groupby("segment")["excess_value_end"].sum().nlargest(2)
    tot_ex = inv_seg["excess_value_end"].sum()
    t1, t2, t3 = st.columns(3)
    with t1:
        tile(0, "🏭", f"{len(long_)} suppliers",
             f"form the long-delay segment ({', '.join(str(int(x)) for x in long_['Supplier_Key'])}). They handle "
             f"{long_['n_po'].sum() / sup_seg['n_po'].sum() * 100:.0f}% of purchase orders and average "
             f"{long_['avg_delay_days'].mean():.1f} days late.", RED, PINK)
    with t2:
        tile(1, "📦", f"{top2.sum() / tot_ex * 100:.0f}% of excess",
             f"sits in two segments: {top2.index[0].lower()} and {top2.index[1].lower()}.", VIOLET, BLUE)
    with t3:
        tile(2, "🎯", f"ROC-AUC {m['ROC-AUC'].max():.2f}",
             "is the best any model reaches at predicting late orders, only a little above random (0.50). "
             "The supplier is the signal that matters.", TEAL, GREEN)

    f = go.Figure()
    for col, name, colr in (("ROC-AUC", "Test split", VIOLET), ("CV ROC-AUC (mean)", "5-fold cross-validation", TEAL),
                            ("Time-split ROC-AUC", "Time-based split", ORANGE)):
        f.add_bar(x=m["Model"], y=m[col], name=name, marker_color=colr)
    f.add_hline(y=0.5, line_dash="dash", line_color=GREY, annotation_text="Random guessing = 0.5")
    f.update_layout(title="Model A: can we predict which purchase orders arrive late?", yaxis_range=[0.4, 0.7],
                    yaxis_title="ROC-AUC", barmode="group")
    show(f)

    st.subheader("Recommendations")
    st.markdown("""<div class="panel"><ol style="line-height:1.65;padding-left:1.2rem;margin:.9rem 0">
<li><b>Suppliers.</b> Put the long-delay suppliers on a performance plan with penalties, buffer lead times or a second source,
and set expected delivery dates from observed lead times.</li>
<li><b>Inventory.</b> Pause or cut replenishment for the severe-excess, slow-moving pairs, and review order quantities and
reorder points for the high-excess, fast-moving pairs.</li>
<li><b>Target.</b> Fixing the worst suppliers alone moves late purchase orders from about 53% to 48%. Reaching the 30% target
needs better delivery dates for every supplier.</li></ol></div>""", unsafe_allow_html=True)
    st.subheader("Model A comparison")
    table(models.round(3))
