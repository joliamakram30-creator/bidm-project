"""Data loading and KPI calculations for the BIDM dashboard.

No Streamlit imports here, so everything can be tested on its own.
KPI definitions follow Task 1 (business problem) and the Task 7 outputs.
"""
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).resolve().parent
N_WEEKS = 365 / 7
EXCESS_WEEKS = 26


def _first_existing(candidates, probe):
    for c in candidates:
        if (c / probe).exists():
            return c
    raise FileNotFoundError(f"Could not find {probe} in: " + ", ".join(str(c) for c in candidates))


# Works inside the repo (08-streamlit/ next to data/ and 07-data-mining/) or with local copies.
DATA = _first_existing([HERE.parent / "data", HERE / "data"], "Fact_Operations.csv")
MINING = _first_existing([HERE.parent / "07-data-mining" / "outputs", HERE / "mining_outputs"],
                         "supplier_segments.csv")


def load_all():
    """Read the warehouse tables and the Task 7 outputs; return one dict of DataFrames."""
    fact = pd.read_csv(DATA / "Fact_Operations.csv")
    dates = pd.read_csv(DATA / "Dim_Date.csv", parse_dates=["Full_Date"]).set_index("Date_Key")["Full_Date"]
    prod = pd.read_csv(DATA / "Dim_Product.csv")[
        ["Product_Key", "Product_Name", "Category", "Sub_Category", "Unit_Cost", "Unit_Price"]]
    wh = pd.read_csv(DATA / "Dim_Warehouse.csv")[["Warehouse_Key", "Warehouse_Name"]]
    sup = pd.read_csv(DATA / "Dim_Supplier.csv")[["Supplier_Key", "Supplier_Name"]]

    fact["Date"] = fact["Date_Key"].map(dates)
    fact["Delivery_Date"] = fact["Delivery_Date_Key"].map(dates)
    fact["Expected_Date"] = fact["Expected_Delivery_Date_Key"].map(dates)
    ops = (fact.merge(prod, on="Product_Key", how="left")
               .merge(wh, on="Warehouse_Key", how="left")
               .merge(sup, on="Supplier_Key", how="left"))
    ops["Month"] = ops["Date"].dt.to_period("M").dt.to_timestamp()

    return {
        "ops": ops,
        "inv_seg": pd.read_csv(MINING / "inventory_segments.csv"),
        "sup_seg": pd.read_csv(MINING / "supplier_segments.csv"),
        "po_risk": pd.read_csv(MINING / "po_late_risk.csv", parse_dates=["order_date"]),
        "models": pd.read_csv(MINING / "A_model_comparison.csv"),
    }


def date_bounds(ops):
    """Study period = dates of sales, purchases and inventory (a few returns fall after it)."""
    d = ops.loc[ops["Operation_Type"] != "Return", "Date"]
    return d.min(), d.max()


# ---------------------------------------------------------------- filtered views
def _base(ops, wh, cat):
    return ops[ops["Warehouse_Name"].isin(wh) & ops["Category"].isin(cat)]


def sales_frame(ops, wh, cat, d0, d1):
    o = _base(ops, wh, cat)
    return o[(o["Operation_Type"] == "Sale") & o["Date"].between(d0, d1)]


def return_frame(ops, wh, cat, d0, d1):
    o = _base(ops, wh, cat)
    return o[(o["Operation_Type"] == "Return") & o["Date"].between(d0, d1)]


def po_frame(ops, wh, cat, sup, d0, d1):
    """All purchase orders in the filter, with delay columns (NaN where not yet delivered)."""
    o = _base(ops, wh, cat)
    p = o[(o["Operation_Type"] == "Purchase") & o["Date"].between(d0, d1) & o["Supplier_Name"].isin(sup)].copy()
    p["delay_days"] = (p["Delivery_Date"] - p["Expected_Date"]).dt.days
    p["late"] = np.where(p["delay_days"].notna(), (p["delay_days"] > 0).astype(float), np.nan)
    return p


def pair_demand(ops, wh, cat):
    """Average weekly demand per product-warehouse pair over the whole year (cancelled orders excluded)."""
    s = _base(ops, wh, cat)
    s = s[(s["Operation_Type"] == "Sale") & (s["Status"] != "Cancelled")]
    return (s.groupby(["Product_Key", "Warehouse_Key"])["Quantity"].sum() / N_WEEKS).rename("weekly_demand")


def inventory_view(ops, wh, cat, d1):
    """Stock position of every product-warehouse pair on the last snapshot date up to d1."""
    o = _base(ops, wh, cat)
    inv = o[(o["Operation_Type"] == "Inventory") & o["Stock_On_Hand"].notna() & (o["Date"] <= d1)]
    if inv.empty:
        return inv.iloc[0:0], None
    asof = inv["Date"].max()
    end = (inv[inv["Date"] == asof]
           .drop_duplicates(["Product_Key", "Warehouse_Key"], keep="last")
           .merge(pair_demand(ops, wh, cat).reset_index(), on=["Product_Key", "Warehouse_Key"], how="left"))
    end["weekly_demand"] = end["weekly_demand"].fillna(0)
    end["stock_value"] = end["Stock_On_Hand"] * end["Unit_Cost"]
    end["excess_units"] = (end["Stock_On_Hand"] - EXCESS_WEEKS * end["weekly_demand"]).clip(lower=0)
    end["excess_value"] = end["excess_units"] * end["Unit_Cost"]
    end["weeks_cover"] = end["Stock_On_Hand"] / end["weekly_demand"].replace(0, np.nan)
    return end, asof


def stock_trend(ops, wh, cat, d0, d1):
    o = _base(ops, wh, cat)
    inv = o[(o["Operation_Type"] == "Inventory") & o["Stock_On_Hand"].notna() & o["Date"].between(d0, d1)].copy()
    inv["value"] = inv["Stock_On_Hand"] * inv["Unit_Cost"]
    return inv.groupby(["Date", "Warehouse_Name"])["value"].sum().reset_index()


# ---------------------------------------------------------------- KPIs
def _ratio(a, b):
    return a / b if b else np.nan


def kpis(ops, wh, cat, sup, d0, d1):
    """All headline KPIs for the current filters. Inventory KPIs describe the last snapshot up to d1."""
    sales = sales_frame(ops, wh, cat, d0, d1)
    sold = sales[sales["Status"] != "Cancelled"]
    rets = return_frame(ops, wh, cat, d0, d1)
    pos = po_frame(ops, wh, cat, sup, d0, d1)
    delivered = pos[pos["delay_days"].notna()]
    got = pos[pos["Quantity_Received"].notna()]

    end, asof = inventory_view(ops, wh, cat, d1)
    pdem = (pair_demand(ops, wh, cat).groupby("Product_Key").sum()) if len(end) else pd.Series(dtype=float)
    pstock = end.groupby("Product_Key")["Stock_On_Hand"].sum() if len(end) else pd.Series(dtype=float)
    woc = (pstock / pdem.reindex(pstock.index).replace(0, np.nan)).median() if len(end) else np.nan

    o = _base(ops, wh, cat)
    inv = o[(o["Operation_Type"] == "Inventory") & o["Stock_On_Hand"].notna() & o["Date"].between(d0, d1)]
    avg_inv = (inv["Stock_On_Hand"] * inv["Unit_Cost"]).groupby(inv["Date"]).sum().mean()
    days = max((d1 - d0).days + 1, 1)
    cogs = (sold["Quantity"] * sold["Unit_Cost"]).sum() * 365 / days

    return {
        "excess_pct": _ratio(end["excess_value"].sum(), end["stock_value"].sum()) * 100 if len(end) else np.nan,
        "weeks_cover": woc,
        "turnover": _ratio(cogs, avg_inv),
        "dsi": _ratio(avg_inv, cogs) * 365,
        "ontime_po": (delivered["delay_days"] <= 0).mean() * 100 if len(delivered) else np.nan,
        "avg_delay": delivered["delay_days"].mean() if len(delivered) else np.nan,
        "fill_rate": _ratio(got["Quantity_Received"].sum(), got["Quantity"].sum()) * 100,
        "delayed_pct": (sales["Status"] == "Delayed").mean() * 100 if len(sales) else np.nan,
        "cancel_pct": (sales["Status"] == "Cancelled").mean() * 100 if len(sales) else np.nan,
        "return_pct": _ratio(rets["Quantity"].sum(), sold["Quantity"].sum()) * 100,
        "stock_value": end["stock_value"].sum() if len(end) else np.nan,
        "excess_value": end["excess_value"].sum() if len(end) else np.nan,
        "asof": asof,
        "n_sales": len(sales),
        "n_po": len(pos),
    }


def monthly_trends(ops, wh, cat, sup, d0, d1):
    pos = po_frame(ops, wh, cat, sup, d0, d1)
    delivered = pos[pos["delay_days"].notna()]
    sales = sales_frame(ops, wh, cat, d0, d1)
    rets = return_frame(ops, wh, cat, d0, d1)
    m = pd.DataFrame({
        "late_po_pct": delivered.groupby("Month")["late"].mean() * 100,
        "avg_delay": delivered.groupby("Month")["delay_days"].mean(),
        "delayed_order_pct": sales.groupby("Month")["Status"].apply(lambda s: (s == "Delayed").mean() * 100),
        "cancelled_order_pct": sales.groupby("Month")["Status"].apply(lambda s: (s == "Cancelled").mean() * 100),
        "units_sold": sales[sales["Status"] != "Cancelled"].groupby("Month")["Quantity"].sum(),
        "units_returned": rets.groupby("Month")["Quantity"].sum(),
    })
    return m.reset_index().rename(columns={"index": "Month"})


def supplier_scorecard(pos, sup_seg):
    d = pos[pos["delay_days"].notna()]
    card = d.groupby(["Supplier_Key", "Supplier_Name"]).agg(
        delivered_pos=("late", "size"), late_rate=("late", lambda s: s.mean() * 100),
        avg_delay_days=("delay_days", "mean")).reset_index()
    fill = pos[pos["Quantity_Received"].notna()].groupby("Supplier_Key").apply(
        lambda g: g["Quantity_Received"].sum() / g["Quantity"].sum() * 100, include_groups=False).rename("fill_rate")
    card = card.merge(fill, on="Supplier_Key", how="left")
    card["Supplier_Key"] = card["Supplier_Key"].astype(int)
    return card.merge(sup_seg[["Supplier_Key", "reliability", "segment"]], on="Supplier_Key", how="left")
