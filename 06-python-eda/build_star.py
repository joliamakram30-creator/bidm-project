"""
Rebuild of the SupplyChain_Inventory_DW star schema in pandas, following
SupplyChain_Inventory_DW_ETL.sql section by section.

Input : the seven clean source CSVs (clean.* exports, already cleaned and
        already flagged: Record_Flag / Conflict_Fields / Invalid_Date present).
Output: Fact_Operations.csv, Dim_Product.csv, Dim_Warehouse.csv,
        Dim_Supplier.csv, Dim_Date.csv
"""
import csv, glob, os, re, datetime as dt
import pandas as pd
import numpy as np

import sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
# Usage: python build_star.py [folder_with_clean_csvs] [output_folder]
# Default input: 06-python-eda/clean_source_csv/ (put the seven clean CSVs there:
# Products, Warehouses, Suppliers, Inventory, Sales_Orders, Purchase_Orders, Returns).
SRC = sys.argv[1] if len(sys.argv) > 1 else str(HERE / "clean_source_csv")
OUT = sys.argv[2] if len(sys.argv) > 2 else str(HERE / "star_schema_rebuilt")
if not os.path.isdir(SRC):
    sys.exit(f"Input folder not found: {SRC}\nThe seven clean source CSVs are not part of the repository. "
             "Pass their folder as the first argument.")
os.makedirs(OUT, exist_ok=True)

LOG = []
def log(msg):
    LOG.append(msg)
    print(msg)

def rd(name):
    hits = glob.glob(os.path.join(SRC, name + ".csv")) + glob.glob(os.path.join(SRC, name + "-*.csv"))
    if not hits:
        sys.exit(f"Missing input file for {name!r} in {SRC} (expected {name}.csv or {name}-*.csv)")
    path = hits[0]
    # 'NULL' is this export's representation of a SQL NULL (e.g. a delivery date
    # that never happened, Conflict_Fields on a trusted row).
    df = pd.read_csv(path, dtype=str, keep_default_na=False, encoding="utf-8-sig")
    df = df.replace({"NULL": None})
    return df

# ---------------------------------------------------------------- helpers
def fn_ProperCase(s):
    """Port of dbo.fn_ProperCase: lower, then capitalise the first letter and
    every letter after a space, hyphen or slash."""
    if s is None or s == "":
        return None
    s = s.strip().lower()
    if s == "":
        return None
    out = []
    cap = True
    for ch in s:
        out.append(ch.upper() if cap else ch)
        cap = ch in (" ", "-", "/")
    return "".join(out)

def txt(v):
    """NULLIF(LTRIM(RTRIM(v)),'')"""
    if v is None:
        return None
    v = str(v).strip()
    return v if v != "" else None

def parse_date(v):
    """Port of dbo.fn_ParseDate for the formats actually present here.
    Returns (date or None). Every date in these files is ISO yyyy-mm-dd."""
    v = txt(v)
    if v is None:
        return None
    if len(v) > 10 and v[10] in (" ", "T") and re.match(r"^\d{4}[-/]\d{2}[-/]\d{2}", v):
        v = v[:10]
    v = v.replace("/", "-")
    m = re.match(r"^(\d{4})-(\d{1,2})-(\d{1,2})$", v)
    if not m:
        return None
    y, mo, d = (int(x) for x in m.groups())
    if not (1900 <= y <= 2100 and 1 <= mo <= 12 and 1 <= d <= 31):
        return None
    try:
        return dt.date(y, mo, d)
    except ValueError:          # e.g. 2018-02-30 -> NULL, never an error
        return None

def to_int(v):
    """TRY_CAST(TRY_CAST(v AS DECIMAL(18,2)) AS INT)"""
    v = txt(v)
    if v is None:
        return None
    try:
        return int(float(v))
    except ValueError:
        return None

def nonneg_int(v):
    i = to_int(v)
    return None if (i is not None and i < 0) else i

def to_dec2(v):
    v = txt(v)
    if v is None:
        return None
    try:
        return round(float(v), 2)
    except ValueError:
        return None

def dkey(d):
    return None if d is None else d.year * 10000 + d.month * 100 + d.day

# ---------------------------------------------------------------- load clean tables
products   = rd("Products")
warehouses = rd("Warehouses")
suppliers  = rd("Suppliers")
inventory  = rd("Inventory")
sales      = rd("Sales_Orders")
purchase   = rd("Purchase_Orders")
returns    = rd("Returns")

# ---------------------------------------------------------------- section 4: clean
cl_products = pd.DataFrame({
    "product_id":   products["product_id"].map(txt),
    "product_name": products["product_name"].map(txt),
    "category":     products["category"].map(fn_ProperCase),
    "sub_category": products["sub_category"].map(fn_ProperCase),
    "unit_cost":    products["unit_cost"].map(to_dec2),
    "unit_price":   products["unit_price"].map(to_dec2),
    "supplier_id":  products["supplier_id"].map(txt),
})
cl_products["Record_Flag"] = products["Record_Flag"]
cl_products["Conflict_Fields"] = products["Conflict_Fields"]

cl_warehouses = pd.DataFrame({
    "warehouse_id":   warehouses["warehouse_id"].map(txt),
    "warehouse_name": warehouses["warehouse_name"].map(
        lambda s: None if fn_ProperCase(s) is None
        else fn_ProperCase(s).replace(" Dc", " DC").replace(" Ncr", " NCR")),
    "location":       warehouses["location"].map(txt),
    "capacity":       warehouses["capacity"].map(nonneg_int),
})
cl_warehouses["Record_Flag"] = warehouses["Record_Flag"]
cl_warehouses["Conflict_Fields"] = warehouses["Conflict_Fields"]

cl_suppliers = pd.DataFrame({
    "supplier_id":       suppliers["supplier_id"].map(txt),
    "supplier_name":     suppliers["supplier_name"].map(txt),
    "country":           suppliers["country"].map(fn_ProperCase),
    "lead_time_days":    suppliers["lead_time_days"].map(nonneg_int),
    # reliability_score is DECIMAL(3,2) and rejected when <0 or >1
    "reliability_score": suppliers["reliability_score"].map(
        lambda v: (lambda d: None if d is None or d < 0 or d > 1 else d)(to_dec2(v))),
})
cl_suppliers["Record_Flag"] = suppliers["Record_Flag"]
cl_suppliers["Conflict_Fields"] = suppliers["Conflict_Fields"]

cl_inventory = pd.DataFrame({
    "inventory_id": inventory["inventory_id"].map(txt),
    "product_id":   inventory["product_id"].map(txt),
    "warehouse_id": inventory["warehouse_id"].map(txt),
    "date":         inventory["date"].map(parse_date),
    "stock_on_hand": inventory["stock_on_hand"].map(nonneg_int),
    "reorder_point": inventory["reorder_point"].map(nonneg_int),
    "safety_stock":  inventory["safety_stock"].map(nonneg_int),
})
cl_inventory["Record_Flag"] = inventory["Record_Flag"]
cl_inventory["Conflict_Fields"] = inventory["Conflict_Fields"]
cl_inventory["Invalid_Date"] = inventory["Invalid_Date"].astype(int)

cl_sales = pd.DataFrame({
    "order_id":      sales["order_id"].map(txt),
    "product_id":    sales["product_id"].map(txt),
    "warehouse_id":  sales["warehouse_id"].map(txt),
    "customer_id":   sales["customer_id"].map(txt),
    "order_date":    sales["order_date"].map(parse_date),
    "ship_date":     sales["ship_date"].map(parse_date),
    "delivery_date": sales["delivery_date"].map(parse_date),
    "quantity":      sales["quantity"].map(nonneg_int),
    "status":        sales["status"].map(fn_ProperCase),
})
cl_sales["Record_Flag"] = sales["Record_Flag"]
cl_sales["Conflict_Fields"] = sales["Conflict_Fields"]
cl_sales["Invalid_Date"] = sales["Invalid_Date"].astype(int)

cl_purchase = pd.DataFrame({
    "po_id":          purchase["po_id"].map(txt),
    "product_id":     purchase["product_id"].map(txt),
    "supplier_id":    purchase["supplier_id"].map(txt),
    "warehouse_id":   purchase["warehouse_id"].map(txt),
    "order_date":     purchase["order_date"].map(parse_date),
    "expected_delivery_date": purchase["expected_delivery_date"].map(parse_date),
    "actual_delivery_date":   purchase["actual_delivery_date"].map(parse_date),
    "quantity_ordered":  purchase["quantity_ordered"].map(nonneg_int),
    "quantity_received": purchase["quantity_received"].map(nonneg_int),
    "status":         purchase["status"].map(fn_ProperCase),
})
cl_purchase["Record_Flag"] = purchase["Record_Flag"]
cl_purchase["Conflict_Fields"] = purchase["Conflict_Fields"]
cl_purchase["Invalid_Date"] = purchase["Invalid_Date"].astype(int)

cl_returns = pd.DataFrame({
    "return_id":   returns["return_id"].map(txt),
    "order_id":    returns["order_id"].map(txt),
    "product_id":  returns["product_id"].map(txt),
    "return_date": returns["return_date"].map(parse_date),
    "reason":      returns["reason"].map(fn_ProperCase),
    "quantity":    returns["quantity"].map(nonneg_int),
})
cl_returns["Record_Flag"] = returns["Record_Flag"]
cl_returns["Conflict_Fields"] = returns["Conflict_Fields"]
cl_returns["Invalid_Date"] = returns["Invalid_Date"].astype(int)

CLEAN = {"Products": cl_products, "Warehouses": cl_warehouses, "Suppliers": cl_suppliers,
         "Inventory": cl_inventory, "Sales_Orders": cl_sales,
         "Purchase_Orders": cl_purchase, "Returns": cl_returns}

# ---- checks on the flags the source files already carry (4b / 4c)
for name, df in CLEAN.items():
    flags = df["Record_Flag"].value_counts().to_dict()
    log(f"clean.{name}: {len(df)} rows  flags={flags}")
    orig = df[df.Record_Flag == "Original"]
    key = {"Products": "product_id", "Warehouses": "warehouse_id", "Suppliers": "supplier_id",
           "Inventory": "inventory_id", "Sales_Orders": "order_id",
           "Purchase_Orders": "po_id", "Returns": "return_id"}[name]
    dupkeys = orig[key].duplicated().sum()
    log(f"   trusted rows with a repeated business key ({key}): {dupkeys}")
    if dupkeys:
        log("   !! the script's guard would stop the load here")

# ---------------------------------------------------------------- Dim_Supplier
dim_supplier_rows = [{"Supplier_Key": -1, "Supplier_ID": "UNKNOWN",
                      "Supplier_Name": "Unknown Supplier", "Country": None,
                      "Lead_Time_Days": None, "Reliability_Score": None}]
sup_orig = cl_suppliers[cl_suppliers.Record_Flag == "Original"]
for k, (_, r) in enumerate(sup_orig.iterrows(), start=1):
    dim_supplier_rows.append({"Supplier_Key": k, "Supplier_ID": r.supplier_id,
                              "Supplier_Name": r.supplier_name, "Country": r.country,
                              "Lead_Time_Days": r.lead_time_days,
                              "Reliability_Score": r.reliability_score})
dim_supplier = pd.DataFrame(dim_supplier_rows)

# ---------------------------------------------------------------- Dim_Warehouse
def split_location(loc):
    """'City, State, Country' -> 3 parts | 'City, State' -> Country='India'
       'City, India' -> State NULL | 'City' -> State NULL, Country='India'"""
    loc = "" if loc is None else str(loc).strip()
    parts = loc.split(",")
    city = parts[0].strip() or None
    if len(parts) == 1:
        return city, None, "India"
    rest = [p.strip() for p in parts[1:]]
    if len(rest) == 1:
        state = None if rest[0].upper() == "INDIA" else (rest[0] or None)
        return city, state, "India"
    state = rest[0] or None
    country = ", ".join(rest[1:]).strip() or "India"
    return city, state, country

dim_wh_rows = [{"Warehouse_Key": -1, "Warehouse_ID": "UNKNOWN",
                "Warehouse_Name": "Unknown Warehouse", "City": None,
                "State": None, "Country": None, "Capacity": None}]
wh_orig = cl_warehouses[cl_warehouses.Record_Flag == "Original"]
for k, (_, r) in enumerate(wh_orig.iterrows(), start=1):
    city, state, country = split_location(r.location)
    dim_wh_rows.append({"Warehouse_Key": k, "Warehouse_ID": r.warehouse_id,
                        "Warehouse_Name": r.warehouse_name, "City": city,
                        "State": state, "Country": country, "Capacity": r.capacity})
dim_warehouse = pd.DataFrame(dim_wh_rows)

# ---------------------------------------------------------------- Dim_Product
dim_prod_rows = [{"Product_Key": -1, "Product_ID": "UNKNOWN",
                  "Product_Name": "Unknown Product", "Category": None,
                  "Sub_Category": None, "Unit_Cost": None, "Unit_Price": None,
                  "Supplier_ID": None, "Supplier_Name": None}]
sup_trusted = cl_suppliers[cl_suppliers.Record_Flag == "Original"].set_index("supplier_id")
prod_orig = cl_products[cl_products.Record_Flag == "Original"]
k = 0
for _, r in prod_orig.iterrows():
    k += 1
    sname = sup_trusted["supplier_name"].get(r.supplier_id) if r.supplier_id in sup_trusted.index else None
    dim_prod_rows.append({"Product_Key": k, "Product_ID": r.product_id,
                          "Product_Name": r.product_name, "Category": r.category,
                          "Sub_Category": r.sub_category, "Unit_Cost": r.unit_cost,
                          "Unit_Price": r.unit_price, "Supplier_ID": r.supplier_id,
                          "Supplier_Name": sname})
# transaction product IDs with no dimension row (conflicting / unknown masters)
present = {r["Product_ID"] for r in dim_prod_rows}
txn_pids = set()
for df in (cl_sales, cl_purchase, cl_inventory, cl_returns):
    txn_pids |= set(df.loc[df.Record_Flag == "Original", "product_id"].dropna())
conflict_pids = set(cl_products.loc[cl_products.Record_Flag == "Conflict", "product_id"])
for pid in sorted(txn_pids - present):
    k += 1
    dim_prod_rows.append({"Product_Key": k, "Product_ID": pid,
                          "Product_Name": "Conflicting Product ID" if pid in conflict_pids else "Unknown Product",
                          "Category": None, "Sub_Category": None, "Unit_Cost": None,
                          "Unit_Price": None, "Supplier_ID": None, "Supplier_Name": None})
dim_product = pd.DataFrame(dim_prod_rows)

# ---------------------------------------------------------------- Dim_Date
all_dates = []
for df, cols in ((cl_inventory, ["date"]),
                 (cl_sales, ["order_date", "delivery_date"]),
                 (cl_purchase, ["order_date", "actual_delivery_date", "expected_delivery_date"]),
                 (cl_returns, ["return_date"])):
    for c in cols:
        d = df[c].dropna()
        if len(d):
            all_dates += [d.min(), d.max()]
min_d, max_d = min(all_dates), max(all_dates)
log(f"Dim_Date span: {min_d} .. {max_d}")

MONTHS = ["January", "February", "March", "April", "May", "June", "July",
          "August", "September", "October", "November", "December"]
dim_date_rows = []
d = min_d
while d <= max_d:
    dim_date_rows.append({"Date_Key": d.year * 10000 + d.month * 100 + d.day,
                          "Full_Date": d.isoformat(), "Year": d.year,
                          "Quarter": (d.month - 1) // 3 + 1, "Month": d.month,
                          "Month_Name": MONTHS[d.month - 1], "Day": d.day})
    d += dt.timedelta(days=1)
dim_date = pd.DataFrame(dim_date_rows)

# ---------------------------------------------------------------- Fact_Operations
prod_key = dict(zip(dim_product.Product_ID, dim_product.Product_Key))
wh_key   = dict(zip(dim_warehouse.Warehouse_ID, dim_warehouse.Warehouse_Key))
sup_key  = dict(zip(dim_supplier.Supplier_ID, dim_supplier.Supplier_Key))

FACT_COLS = ["Operation_Key", "Operation_Type", "Source_ID", "Product_Key", "Warehouse_Key",
             "Supplier_Key", "Date_Key", "Delivery_Date_Key", "Expected_Delivery_Date_Key",
             "Quantity", "Quantity_Received", "Stock_On_Hand", "Reorder_Point",
             "Safety_Stock", "Status", "Record_Flag"]
fact_rows = []
def add(op_type, source_id, pkey, wkey, skey, dkeyv, ddk, edk, qty, qrec,
        soh, rop, ss, status):
    fact_rows.append({"Operation_Type": op_type, "Source_ID": source_id,
                      "Product_Key": pkey, "Warehouse_Key": wkey, "Supplier_Key": skey,
                      "Date_Key": dkeyv, "Delivery_Date_Key": ddk,
                      "Expected_Delivery_Date_Key": edk, "Quantity": qty,
                      "Quantity_Received": qrec, "Stock_On_Hand": soh,
                      "Reorder_Point": rop, "Safety_Stock": ss, "Status": status,
                      "Record_Flag": "Original"})

excluded = {"Sale": 0, "Purchase": 0, "Return": 0, "Inventory": 0}

# 1) Sale
for _, r in cl_sales[cl_sales.Record_Flag == "Original"].iterrows():
    if r.order_date is None:
        excluded["Sale"] += 1
        continue
    add("Sale", r.order_id, prod_key.get(r.product_id, -1), wh_key.get(r.warehouse_id, -1),
        None, dkey(r.order_date), dkey(r.delivery_date), None,
        r.quantity, None, None, None, None, r.status)

# 2) Purchase
for _, r in cl_purchase[cl_purchase.Record_Flag == "Original"].iterrows():
    if r.order_date is None:
        excluded["Purchase"] += 1
        continue
    add("Purchase", r.po_id, prod_key.get(r.product_id, -1), wh_key.get(r.warehouse_id, -1),
        sup_key.get(r.supplier_id, -1) if r.supplier_id is not None else -1,
        dkey(r.order_date), dkey(r.actual_delivery_date), dkey(r.expected_delivery_date),
        r.quantity_ordered, r.quantity_received, None, None, None, r.status)

# 3) Return - warehouse comes from the original sales order
so_orig = cl_sales[cl_sales.Record_Flag == "Original"].set_index("order_id")
for _, r in cl_returns[cl_returns.Record_Flag == "Original"].iterrows():
    if r.return_date is None:
        excluded["Return"] += 1
        continue
    wh_id = so_orig["warehouse_id"].get(r.order_id) if r.order_id in so_orig.index else None
    add("Return", r.return_id, prod_key.get(r.product_id, -1),
        wh_key.get(wh_id, -1) if wh_id is not None else -1,
        None, dkey(r.return_date), None, None, r.quantity, None, None, None, None, r.reason)

# 4) Inventory
for _, r in cl_inventory[cl_inventory.Record_Flag == "Original"].iterrows():
    if r.date is None:
        excluded["Inventory"] += 1
        continue
    add("Inventory", r.inventory_id, prod_key.get(r.product_id, -1),
        wh_key.get(r.warehouse_id, -1), None, dkey(r.date), None, None,
        None, None, r.stock_on_hand, r.reorder_point, r.safety_stock, None)

fact = pd.DataFrame(fact_rows, columns=FACT_COLS)
fact["Operation_Key"] = range(1, len(fact) + 1)
fact = fact[FACT_COLS]

log(f"fact rows excluded for a missing/invalid primary date: {excluded}")

# ---------------------------------------------------------------- write
def write(df, name, int_cols=(), dec_cols=()):
    """Write CSV with SQL-type fidelity: INT columns as plain integers,
    DECIMAL columns to 2 dp, NULL as an empty field."""
    out = df.copy()
    path = os.path.join(OUT, name + ".csv")
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow(list(out.columns))
        for row in out.itertuples(index=False):
            vals = []
            for col, v in zip(out.columns, row):
                if v is None or (isinstance(v, float) and np.isnan(v)) or v is pd.NaT:
                    vals.append("")
                elif col in int_cols:
                    vals.append(str(int(v)))
                elif col in dec_cols:
                    vals.append(f"{float(v):.2f}")
                else:
                    vals.append(str(v))
            w.writerow(vals)
    log(f"wrote {path}  ({len(out)} rows)")
    return path

FACT_INTS = ["Operation_Key", "Product_Key", "Warehouse_Key", "Supplier_Key", "Date_Key",
             "Delivery_Date_Key", "Expected_Delivery_Date_Key", "Quantity",
             "Quantity_Received", "Stock_On_Hand", "Reorder_Point", "Safety_Stock"]
write(fact, "Fact_Operations", int_cols=FACT_INTS)
write(dim_product, "Dim_Product", int_cols=["Product_Key"], dec_cols=["Unit_Cost", "Unit_Price"])
write(dim_warehouse, "Dim_Warehouse", int_cols=["Warehouse_Key", "Capacity"])
write(dim_supplier, "Dim_Supplier", int_cols=["Supplier_Key", "Lead_Time_Days"],
      dec_cols=["Reliability_Score"])
write(dim_date, "Dim_Date", int_cols=["Date_Key", "Year", "Quarter", "Month", "Day"])

# ---------------------------------------------------------------- verification
print("\n===== VERIFICATION =====")
targets = {"Fact_Operations": 18695, "Dim_Product": 81, "Dim_Warehouse": 6,
           "Dim_Supplier": 13, "Dim_Date": 423}
got = {"Fact_Operations": len(fact), "Dim_Product": len(dim_product),
       "Dim_Warehouse": len(dim_warehouse), "Dim_Supplier": len(dim_supplier),
       "Dim_Date": len(dim_date)}
for t in ["Fact_Operations", "Dim_Product", "Dim_Warehouse", "Dim_Supplier", "Dim_Date"]:
    ok = "OK" if got[t] == targets[t] else f"MISMATCH (diff {got[t]-targets[t]:+d})"
    print(f"{t:16} built={got[t]:>6}  target={targets[t]:>6}  {ok}")
print("\nFact rows per Operation_Type:")
print(fact.Operation_Type.value_counts().reindex(["Sale", "Purchase", "Return", "Inventory"]).to_string())
print("\nOriginal source rows per table:", {k: int((v.Record_Flag == 'Original').sum()) for k, v in CLEAN.items()})
print("\nFact reconciliation (Original - null primary date = fact rows):")
src = {"Sale": len(cl_sales[cl_sales.Record_Flag == "Original"]),
       "Purchase": len(cl_purchase[cl_purchase.Record_Flag == "Original"]),
       "Return": len(cl_returns[cl_returns.Record_Flag == "Original"]),
       "Inventory": len(cl_inventory[cl_inventory.Record_Flag == "Original"])}
for op in ["Sale", "Purchase", "Return", "Inventory"]:
    f = int((fact.Operation_Type == op).sum())
    print(f"  {op:10} source={src[op]:>6} excluded={excluded[op]:>3} fact={f:>6} "
          f"{'OK' if src[op]-excluded[op]==f else 'MISMATCH'}")
print(f"  TOTAL      source={sum(src.values())} excluded={sum(excluded.values())} fact={len(fact)}")

print("\nKey integrity:")
print("  duplicate (Operation_Type, Source_ID):", int(fact.duplicated(["Operation_Type", "Source_ID"]).sum()))
print("  Product_Key not in Dim_Product:  ", int((~fact.Product_Key.isin(dim_product.Product_Key)).sum()))
print("  Warehouse_Key not in Dim_Warehouse:", int((~fact.Warehouse_Key.isin(dim_warehouse.Warehouse_Key)).sum()))
sk = fact.Supplier_Key.dropna()
print("  Supplier_Key not in Dim_Supplier: ", int((~sk.isin(dim_supplier.Supplier_Key)).sum()))
print("  Date_Key not in Dim_Date:         ", int((~fact.Date_Key.isin(dim_date.Date_Key)).sum()))
for c in ["Delivery_Date_Key", "Expected_Delivery_Date_Key"]:
    v = fact[c].dropna()
    print(f"  {c} not in Dim_Date: {int((~v.isin(dim_date.Date_Key)).sum())} (nulls {int(fact[c].isna().sum())})")
print("  fact rows using the UNKNOWN product (-1):  ", int((fact.Product_Key == -1).sum()))
print("  fact rows using the UNKNOWN warehouse (-1):", int((fact.Warehouse_Key == -1).sum()))
print("  purchase rows with Supplier_Key -1:        ", int(((fact.Operation_Type == "Purchase") & (fact.Supplier_Key == -1)).sum()))
print("  purchase rows with a NULL Supplier_Key:    ", int(((fact.Operation_Type == "Purchase") & fact.Supplier_Key.isna()).sum()))
po_exp_src = len(cl_purchase[(cl_purchase.Record_Flag == "Original") & cl_purchase.order_date.notna() & cl_purchase.expected_delivery_date.notna()])
po_exp_fact = int(((fact.Operation_Type == "Purchase") & fact.Expected_Delivery_Date_Key.notna()).sum())
print(f"  POs with an expected date: source={po_exp_src} fact={po_exp_fact} {'OK' if po_exp_src==po_exp_fact else 'MISMATCH'}")
print("\nDimension keys:", {k: (int(v.iloc[0]), int(v.iloc[-1])) for k, v in
      {"Dim_Product": dim_product.Product_Key, "Dim_Warehouse": dim_warehouse.Warehouse_Key,
       "Dim_Supplier": dim_supplier.Supplier_Key, "Dim_Date": dim_date.Date_Key}.items()})
print("\nDim_Warehouse:")
print(dim_warehouse.to_string(index=False))
print("\nDim_Supplier:")
print(dim_supplier.to_string(index=False))

with open("/tmp/build_log.txt", "w") as fh:
    fh.write("\n".join(LOG))
