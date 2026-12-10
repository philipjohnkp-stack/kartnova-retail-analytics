"""Phase 2 - profile every staged source and catalogue the data-quality issues.

Reads the staging tables loaded by sql/01_load.sql (nothing is modified) and writes
  docs/Data_Profiling_Report.xlsx   one row per table + one row per column (nulls, blanks, distinct, patterns, outliers ...)
  docs/Data_Quality_Issues.xlsx     one row per issue: number, dataset, column, problem, count, severity, example, fix
Counts are on the RAW staged rows (before de-duplication) unless the 'Count basis' column says otherwise.

Run:  ~/kartnova_env/bin/python -I scripts/02_profile_data.py      (MySQL socket: env KN_SOCKET)
"""
import datetime as dt
import os
import re
import warnings
from pathlib import Path

import pandas as pd
import pymysql

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parent.parent
SOCKET = os.environ.get("KN_SOCKET", os.path.expanduser("~/kartnova_mysql/mysql.sock"))


def load(table):
    c = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")
    try:
        return pd.read_sql(f"select * from {table}", c)
    finally:
        c.close()


def sig(v):
    if v is None or (isinstance(v, float) and pd.isna(v)):
        return "<NULL>"
    return re.sub(r"[a-z]", "a", re.sub(r"[A-Z]", "A", re.sub(r"[0-9]", "9", str(v)))) or "<EMPTY>"


def s(series):
    """Trimmed text, NULL -> ''."""
    return series.fillna("").astype(str).str.strip()


def num(txt):
    """Leading number after stripping currency symbols / commas / '%' / units; None if there isn't one."""
    t = re.sub(r"(?i)rs\.?|₹|,|%|pcs", "", str(txt or "")).strip()
    m = re.match(r"^-?\d+(\.\d+)?$", t)
    return float(t) if m else None


def parse_date(t, us=False):
    """Same layouts as fn_parse_date() in sql/02_cleaning.sql. Returns date, None (blank) or 'UNPARSED'."""
    t = (t or "").strip()
    if not t:
        return None
    try:
        if re.fullmatch(r"\d{5}", t):
            return dt.date(1899, 12, 30) + dt.timedelta(days=int(t))
        for rx, fmt in ((r"\d{4}-\d{2}-\d{2}", "%Y-%m-%d"), (r"\d{2}-[A-Za-z]{3}-\d{4}", "%d-%b-%Y"),
                        (r"\d{2}-[A-Za-z]{3}-\d{2}", "%d-%b-%y"), (r"\d{2}/\d{2}/\d{2}", "%d/%m/%y"),
                        (r"\d{2}-\d{2}-\d{4}", "%d-%m-%Y")):
            if re.fullmatch(rx, t):
                return dt.datetime.strptime(t, fmt).date()
        if re.fullmatch(r"\d{2}/\d{2}/\d{4}", t):
            return dt.datetime.strptime(t, "%m/%d/%Y" if us else "%d/%m/%Y").date()
    except ValueError:
        return "UNPARSED"
    return "UNPARSED"


def fmt_name(t):
    t = str(t or "").strip()
    if re.fullmatch(r"\d{5}", t):
        return "Excel serial"
    return sig(t).replace("9999", "yyyy").replace("99", "dd/mm") if t else "blank"


ISSUES = []


def issue(dataset, column, problem, count, severity, fix, example="", basis="raw staged rows"):
    ISSUES.append(dict(Dataset=dataset, Column=column, Problem=problem, Count=int(count), Severity=severity,
                       Example=str(example)[:120], Count_basis=basis, Proposed_Fix=fix))


def ex(series, n=2, width=40):
    vals = [str(v).replace("\r", "").replace("\n", " ")[:width] for v in series.dropna().unique()[:n]]
    return " | ".join(f"'{v}'" for v in vals)


# ----------------------------------------------------------------------------------------------------------------
orders, cm, cd = load("stg_orders"), load("stg_customers_master"), load("stg_customers_delta")
prod, ret, stores, tgt = load("stg_products"), load("stg_returns"), load("stg_stores"), load("stg_targets_wide")
TABLES = {"stg_orders": orders, "stg_customers_master": cm, "stg_customers_delta": cd, "stg_products": prod,
          "stg_returns": ret, "stg_stores": stores, "stg_targets_wide": tgt}

# ============================== ORDERS ==========================================================================
O = orders
oid = s(O.order_id).str.upper()
is_data = oid.str.match(r"^KN[NSEW]\d{9}$")
D = O[is_data].copy()
D["oid"], D["ln"] = oid[is_data], s(D.line_no).astype(int)
D["key"] = D.oid + "|" + D.ln.astype(str)

junk = O[~is_data]
jid = s(junk.order_id)
issue("orders", "order_id", "Footer / summary row ('--- End of export: 456 rows ---', '*** End of Report ***') at the end of a file",
      jid.str.match(r"^(---|\*\*\*)").sum(), "Medium", "Delete rows whose order_id does not match KN[NSEW]+9 digits", ex(jid[jid.str.match(r"^(---|\*\*\*)")]))
issue("orders", "order_id / product_name", "West 'TOTAL' row (blank key columns, TOTAL in product_name, row count in quantity)",
      (s(junk.product_name).str.upper() == "TOTAL").sum(), "Medium", "Delete (not an order line)", "',,,,,,,TOTAL,548'")
issue("orders", "order_id", "Header row repeated inside the data (order_id / Order No)",
      jid.str.lower().isin(["order_id", "order no"]).sum(), "Medium", "Delete rows whose order_id is a column name", ex(jid[jid.str.lower().isin(["order_id", "order no"])]))
issue("orders", "order_id", "Completely blank line in the export", ((jid == "") & (s(junk.product_name) == "")).sum(), "Low",
      "Delete blank rows", "(empty line)")
issue("orders", "order_id / store_code / customer_id", "Test order from QA (TEST-0001, customer TEST001, store QA-TEST)",
      jid.str.upper().str.startswith("TEST").sum(), "High", "Delete test records (would inflate sales)", "TEST-0001 / TEST001 / QA-TEST")
issue("orders", "order_id", "Leading/trailing spaces or lower case in order_id", (is_data & (O.order_id != oid)).sum(), "Medium",
      "UPPER(TRIM(order_id))", ex(O.order_id[is_data & (O.order_id != oid)]))
dup_total = len(D) - D.key.nunique()
issue("orders", "order_id + line_no", "Duplicate order lines: the same line in two monthly files (late re-export) or twice in one file",
      dup_total, "High", "Keep one row per (order_id, line_no): latest file_month, then highest stg_id", f"{dup_total:,} surplus rows",
      basis="surplus rows (data rows − unique keys)")
cross = D.groupby("key").file_month.nunique()
issue("orders", "order_id + line_no", "...of which the line appears in two DIFFERENT monthly files (status/price can differ between copies)",
      (cross > 1).sum(), "High", "Latest file wins (most recent status)", "e.g. KNN250400161 in 2025-04 and 2025-05 files", basis="distinct order lines")

dstat = D.order_date.map(fmt_name)
for label, mask, sev, fix in [
    ("dd/mm/yyyy with slashes", D.order_date.str.match(r"^\d{2}/\d{2}/\d{4}$", na=False), "Medium", "fn_parse_date"),
    ("dd-mm-yyyy with dashes", D.order_date.str.match(r"^\d{2}-\d{2}-\d{4}$", na=False), "Medium", "fn_parse_date"),
    ("dd-Mon-yy (e.g. 30-Apr-25)", D.order_date.str.match(r"^\d{2}-[A-Za-z]{3}-\d{2}$", na=False), "Medium", "fn_parse_date"),
]:
    issue("orders", "order_date", f"Mixed date layout: {label}", mask.sum(), sev, fix, ex(D.order_date[mask]), basis="data rows")
issue("orders", "order_date", "Excel serial number stored instead of a date (e.g. 45762)", D.order_date.str.match(r"^\d{5}$", na=False).sum(),
      "High", "DATE_ADD('1899-12-30', INTERVAL n DAY)", ex(D.order_date[D.order_date.str.match(r"^\d{5}$", na=False)]), basis="data rows")
issue("orders", "order_date", "Two-digit year (dd/mm/yy)", D.order_date.str.match(r"^\d{2}/\d{2}/\d{2}$", na=False).sum(), "Medium",
      "'%d/%m/%y' (all dates fall in 2025/26)", ex(D.order_date[D.order_date.str.match(r"^\d{2}/\d{2}/\d{2}$", na=False)]), basis="data rows")
id_month = "20" + D.oid.str[3:5] + "-" + D.oid.str[5:7]
D["d_eu"] = D.order_date.map(lambda t: parse_date(t, False))
D["m_eu"] = D.d_eu.map(lambda d: d.strftime("%Y-%m") if hasattr(d, "strftime") else "x")
us_rows = D[(D.m_eu != id_month)]
issue("orders", "order_date / delivery_date", "US-format dates (MM/DD/YYYY) from store W-PUN-02 in the Aug-25..Jan-26 files",
      len(us_rows), "High", "fn_parse_date(..., TRUE) for W-PUN-02 rows in those files (validated: month agrees with the month in the order id)",
      ex(us_rows.order_date), basis="data rows where the dd/mm reading disagrees with the order id month")
issue("orders", "customer_id", "Customer id variants: 'CUST-01234', lower case, missing zero padding ('C1234')",
      (~s(D.customer_id).str.match(r"^C\d{5}$") & (s(D.customer_id) != "")).sum(), "High", "Strip 'CUST-', UPPER, 'C' + LPAD(digits,5,'0')",
      ex(D.customer_id[~s(D.customer_id).str.match(r"^C\d{5}$") & (s(D.customer_id) != "")], 3), basis="data rows")
issue("orders", "customer_id", "Blank customer_id = guest checkout (legitimate, keep as NULL)", (s(D.customer_id) == "").sum(), "Low",
      "Keep NULL, flag as guest in analysis", "", basis="data rows")
issue("orders", "store_code", "Store code lower case or with trailing space", (D.store_code.fillna("") != D.store_code.fillna("").str.strip().str.upper()).sum(),
      "Medium", "UPPER(TRIM(store_code))", ex(D.store_code[D.store_code.fillna("") != D.store_code.fillna("").str.strip().str.upper()], 3), basis="data rows")
sku_bad = ~D.sku.fillna("").str.match(r"^KN-[A-Z]{2}-\d{4}$")
issue("orders", "sku", "SKU with spaces, lower case or missing hyphens ('KNEL0012')", sku_bad.sum(), "High",
      "UPPER(TRIM()) and REGEXP_REPLACE('^KN([A-Z]{2})([0-9]{4})$','KN-$1-$2')", ex(D.sku[sku_bad], 3), basis="data rows")
CANON = {"channel": {"Website", "App", "Store"},
         "payment_mode": {"UPI", "Credit Card", "Debit Card", "COD", "Net Banking", "Wallet", "EMI", "Cash"},
         "order_status": {"Delivered", "Shipped", "Pending", "Cancelled", "Returned", "RTO"}}
for col, canon in (("channel", 3), ("payment_mode", 8), ("order_status", 6)):
    raw = D[col].fillna("")
    n_sp = raw.nunique()
    norm = raw.str.strip().str.lower().nunique()
    off = (~raw.isin(CANON[col])).sum()
    issue("orders", col, f"{n_sp} spellings of {canon} valid values ({norm} after trim/lower-case); count = rows not already in the standard spelling", off,
          "Medium", f"CASE mapping to the {canon} standard values", ex(raw[~raw.isin(CANON[col])].drop_duplicates().reset_index(drop=True), 4), basis="data rows")
q = D.quantity.fillna("")
issue("orders", "quantity", "Quantity stored as text with a unit ('2 pcs') or decimal ('1.0')", (q.str.contains("pcs|\\.", regex=True)).sum(), "Medium",
      "Extract the leading integer", ex(q[q.str.contains("pcs|\\.", regex=True)]), basis="data rows")
qn = q.map(num)
issue("orders", "quantity", "Quantity blank or zero", ((qn.isna()) | (qn == 0)).sum(), "High",
      "Recover from another copy of the line if possible, else 1 (modal value) + dq_flag", "'' | '0'", basis="data rows")
issue("orders", "quantity", "Negative quantity (sign error)", (qn < 0).sum(), "High", "ABS() + dq_flag (all other fields look like normal sales)", ex(q[qn < 0]), basis="data rows")
issue("orders", "quantity", "Bulk quantity (120 units of one SKU) - suspicious but possible", (qn >= 100).sum(), "Low", "Keep, flag as 'BULK_QTY'", ex(q[qn >= 100]), basis="data rows")
up = D.unit_price.fillna("")
issue("orders", "unit_price", "Price stored as text: '₹1,299', 'Rs. 1299', '1,299.00'", (up.str.contains("[₹,]|Rs", regex=True)).sum(), "High",
      "Strip currency symbol, 'Rs.' and commas, then CAST(DECIMAL)", ex(up[up.str.contains("[₹,]|Rs", regex=True)], 3), basis="data rows")
issue("orders", "unit_price", "Unit price blank", (up.str.strip() == "").sum(), "High", "Fill from the catalogue MRP (price valid on the order date) + dq_flag", "''", basis="data rows")
dc = D.discount.fillna("")
issue("orders", "discount", "Discount in three scales: '10%', '0.1' (fraction), '10' (whole number); count = rows with '%' or a fraction", (dc.str.contains("%") | ((dc.map(num) > 0) & (dc.map(num) <= 1) & dc.str.contains("\\."))).sum(), "High",
      "Strip '%'; if 0 < value <= 1 with a decimal point multiply by 100", ex(dc[dc.str.contains("%|\\.", regex=True)], 4), basis="data rows")
issue("orders", "discount", "Discount blank", (dc.str.strip() == "").sum(), "Medium", "Treat as 0% + dq_flag", "''", basis="data rows")
issue("orders", "discount", "Impossible discount > 100% ('110%')", (dc.map(num) > 100).sum(), "High", "Treat as 10% (typo for 10%) + dq_flag", ex(dc[dc.map(num) > 100]), basis="data rows")
sh = D.shipping_fee.fillna("")
issue("orders", "shipping_fee", "Shipping as 'Free' or '₹49' text", (sh.str.contains("Free|₹", regex=True)).sum(), "Medium", "Free -> 0; strip symbol", ex(sh[sh.str.contains("Free|₹", regex=True)]), basis="data rows")
south_multi = D[(D.region == "South") & (D.ln > 1) & (sh.map(num).fillna(0) > 0)]
issue("orders", "shipping_fee", "Order-level shipping repeated on every line (South) -> would be counted once per line",
      len(south_multi), "High", "Keep the fee on line 1 only; 0 on lines > 1", "South lines 2-4 carry the same fee", basis="lines > 1 with a fee")
pin = D.ship_pincode.fillna("")
issue("orders", "ship_pincode", "PIN code with a space ('411 028'), 5 digits or the text 'NA'", ((pin != "") & ~pin.str.match(r"^\d{6}$")).sum(), "Low",
      "Remove spaces; set invalid values to NULL + dq_flag", ex(pin[(pin != "") & ~pin.str.match(r"^\d{6}$")], 3), basis="data rows")
issue("orders", "(structure)", "South files: different column names AND column order (Order No, Cust ID, Rate (Rs), ...) + UTF-8 BOM", 12, "High",
      "Map columns explicitly in the LOAD DATA column list", "Order No,Line,Order Dt,Cust ID,Item Code,...", basis="files")
issue("orders", "(structure)", "East files use ';' as delimiter and LF line endings (others ',' / CRLF)", 12, "High",
      "Per-file FIELDS TERMINATED BY / LINES TERMINATED BY in the load script", "KNE250400001;1;2025-04-01;...", basis="files")

# ============================== CUSTOMERS =======================================================================
cm_ids = s(cm.customer_id).str.upper()
issue("customers_master", "(sheet)", "Title rows above the header, plus 4 completely blank rows", 4 + 3, "Low",
      "Header = row 4; blank rows dropped when exporting the staging CSV", "'KartNova CRM - Customer Master ...'", basis="rows in .xlsx")
issue("customers_master", "customer_id", "Lower-case customer_id ('c01234')", (cm.customer_id != cm.customer_id.str.upper()).sum(), "Medium", "UPPER(TRIM())", ex(cm.customer_id[cm.customer_id != cm.customer_id.str.upper()]))
issue("customers_master", "customer_id", "Customer exported twice in the master (duplicate customer_id)", cm_ids.duplicated().sum(), "High",
      "Keep one row per id", f"{cm_ids[cm_ids.duplicated()].head(2).tolist()}", basis="surplus rows")
overlap = set(cd.cust_id.str.upper()) & set(cm_ids)
issue("customers_delta", "cust_id", "Delta record updates an ID already in the master", len(overlap), "Medium", "Delta wins (newer: last_modified)", "", basis="distinct ids")
issue("customers_delta", "cust_id", "Delta records for brand-new customers (sign-ups after the master export)", len(set(cd.cust_id.str.upper()) - set(cm_ids)), "Low", "Append to dim_customer", "", basis="distinct ids")

ALL = pd.concat([cm.rename(columns={"customer_name": "name", "date_of_birth": "dob", "mobile": "phone", "signup_date": "signup_dt", "loyalty_tier": "tier", "marketing_opt_in": "opt_in", "customer_id": "cust_id"})[
    ["cust_id", "name", "gender", "dob", "email", "phone", "city", "state", "signup_dt", "tier", "opt_in"]].assign(src="master"),
    cd[["cust_id", "name", "gender", "dob", "email", "phone", "city", "state", "signup_dt", "tier", "opt_in"]].assign(src="delta")], ignore_index=True)
nm = ALL.name.fillna("")
issue("customers", "name", "Extra / leading / trailing spaces in name", (nm != nm.str.strip().str.replace(r" +", " ", regex=True)).sum(), "Low", "TRIM + collapse double spaces", ex(nm[nm != nm.str.strip().str.replace(r" +", " ", regex=True)]), basis="master + delta rows")
issue("customers", "name", "'Last, First' order (e.g. 'Menon, Naveen')", nm.str.contains(",").sum(), "Low", "Swap to 'First Last'", ex(nm[nm.str.contains(",")]), basis="master + delta rows")
issue("customers", "name", "Honorific prefix (Mr./Ms./Mrs./Dr.) in name", nm.str.match(r"^\s*(Mr|Ms|Mrs|Dr)\.?\s", case=False).sum(), "Low", "Remove prefix", ex(nm[nm.str.match(r"^\s*(Mr|Ms|Mrs|Dr)\.?\s", case=False)]), basis="master + delta rows")
nm_up = nm[nm.str.strip().str.len() > 3]
issue("customers", "name", "Name in ALL CAPS or all lower case", ((nm_up == nm_up.str.upper()) | (nm_up == nm_up.str.lower())).sum(), "Low", "Proper-case", ex(nm_up[(nm_up == nm_up.str.upper())]), basis="master + delta rows")
g = ALL.gender.fillna("")
issue("customers", "gender", "15 spellings of Male/Female/Other/Unknown ('M','f','MALE','U','Prefer not to say', blank)", g.nunique(), "Medium", "Map to Male / Female / Other / Unknown", ex(pd.Series(g.unique())), basis="distinct spellings")
dobp = ALL.dob.map(lambda t: parse_date(t))
issue("customers", "dob", "Five different date layouts incl. dd/mm/yy two-digit years", ALL.dob.fillna("").str.match(r"^\d{2}/\d{2}/\d{2}$").sum(), "High", "fn_parse_date; if result is in the future subtract 100 years", ex(ALL.dob[ALL.dob.fillna("").str.match(r"^\d{2}/\d{2}/\d{2}$")]), basis="master + delta rows (2-digit-year rows)")
issue("customers", "dob", "Placeholder birth date 01-01-1900", ALL.dob.fillna("").isin(["01-01-1900", "1900-01-01", "01/01/1900"]).sum(), "Medium", "Set to NULL + dq_flag", "01-01-1900", basis="master + delta rows")
issue("customers", "dob", "Blank date of birth", (ALL.dob.fillna("").str.strip() == "").sum(), "Low", "Keep NULL", "", basis="master + delta rows")
em = ALL.email.fillna("")
issue("customers", "email", "Invalid e-mail (no '@' or no domain dot)", ((em.str.strip() != "") & ~em.str.strip().str.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")).sum(), "Medium", "NULL + dq_flag", ex(em[(em.str.strip() != "") & ~em.str.strip().str.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")]), basis="master + delta rows")
issue("customers", "email", "E-mail with upper case or surrounding spaces", ((em != em.str.strip().str.lower()) & (em.str.strip() != "")).sum(), "Low", "LOWER(TRIM())", ex(em[(em != em.str.strip().str.lower()) & (em.str.strip() != "")]), basis="master + delta rows")
issue("customers", "email", "Blank e-mail", (em.str.strip() == "").sum(), "Low", "Keep NULL", "", basis="master + delta rows")
ph = ALL.phone.fillna("")
digits = ph.str.replace(r"\D", "", regex=True)
d10 = digits.str[-10:]
issue("customers", "mobile", "Mobile in 6 formats: '+91 98765 43210', '98765-43210', '+919876543210', leading 0 ...", ((ph != "") & ~ph.str.match(r"^\d{10}$")).sum(), "Medium", "Digits only, RIGHT 10", ex(ph[(ph != "") & ~ph.str.match(r"^\d{10}$")], 3), basis="master + delta rows")
issue("customers", "mobile", "Invalid mobile after cleaning (9 digits or not starting 6-9)", ((digits != "") & ~((digits.str.len() >= 10) & d10.str.match(r"^[6-9]\d{9}$"))).sum(), "Medium", "NULL + dq_flag", ex(ph[(digits != "") & ~((digits.str.len() >= 10) & d10.str.match(r"^[6-9]\d{9}$"))]), basis="master + delta rows")
cty = ALL.city.fillna("").str.strip()
issue("customers", "city", "Alias / abbreviation / old city names: Bombay, Bangalore, BLR, Hyd, Kovai, Poona, Lko, ...", cty.nunique(), "Medium", "map_city_alias table -> 23 canonical cities", ex(pd.Series(cty.unique()), 6), basis="distinct spellings (case-sensitive)")
st = ALL.state.fillna("").str.strip()
issue("customers", "state", "State as abbreviation (MH, KA, TN ...) or in a different case", ((st.str.len() <= 2) | (st != st.str.title())).sum(), "Medium", "Map codes to full state names; proper-case", ex(st[st.str.len() <= 2], 4), basis="master + delta rows")
t = ALL.tier.fillna("")
issue("customers", "loyalty_tier", "Tier spellings ('gold ', 'Plat.', '-', 'None', blank) and legacy 'Bronze'", t.nunique(), "Medium", "Platinum / Gold / Silver / None ('Bronze' -> None, legacy)", ex(pd.Series(t.unique()), 6), basis="distinct spellings")
issue("customers", "marketing_opt_in", "Opt-in as Y/N/Yes/No/TRUE/FALSE/1/0/blank", ALL.opt_in.fillna("").nunique(), "Low", "Map to 1 / 0 (blank -> NULL)", ex(pd.Series(ALL.opt_in.fillna("").unique()), 6), basis="distinct spellings")
sdp = ALL.signup_dt.map(lambda t: parse_date(t))
issue("customers", "signup_date", "Two signup date layouts (dd-mm-yyyy and yyyy-mm-dd)", ALL.signup_dt.fillna("").str.match(r"^\d{2}-\d{2}-\d{4}$").sum(), "Low", "fn_parse_date", ex(ALL.signup_dt[ALL.signup_dt.fillna("").str.match(r"^\d{2}-\d{2}-\d{4}$")]), basis="master + delta rows")
# duplicate registrations: link IDs sharing a VALID e-mail or a VALID mobile, count surplus IDs per connected group
uniq = ALL.assign(cust_id=ALL.cust_id.str.strip().str.upper()).drop_duplicates("cust_id", keep="last").copy()
uniq["em"] = uniq.email.fillna("").str.strip().str.lower()
uniq.loc[~uniq.em.str.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$"), "em"] = ""
uniq["mb"] = uniq.phone.fillna("").str.replace(r"\D", "", regex=True).str[-10:]
uniq.loc[~uniq.mb.str.match(r"^[6-9]\d{9}$"), "mb"] = ""
parent = {c: c for c in uniq.cust_id}
def find(x):
    while parent[x] != x:
        parent[x] = parent[parent[x]]
        x = parent[x]
    return x
for key in ("em", "mb"):
    for _, grp in uniq[uniq[key] != ""].groupby(key):
        ids = list(grp.cust_id)
        for other in ids[1:]:
            parent[find(other)] = find(ids[0])
n_people = len({find(c) for c in uniq.cust_id})
issue("customers", "email / mobile", "Same person registered under two customer IDs (same valid e-mail or mobile)", len(uniq) - n_people, "High",
      "master_customer_id = ID with the EARLIEST signup in the group", f"{len(uniq):,} ids = {n_people:,} real people", basis="surplus customer ids")
issue("customers", "email", "Placeholder e-mail 'na' (not an address) - must NOT be used to match duplicate customers", (ALL.email.fillna("").str.strip().str.lower() == "na").sum(), "High",
      "Invalid e-mail -> NULL + dq_flag before duplicate matching", "'na'", basis="master + delta rows")

# ============================== PRODUCTS ========================================================================
P = prod
psk = P.sku.str.strip().str.upper()
issue("products", "sku", "SKU with trailing space or lower case", (P.sku != psk).sum(), "Medium", "UPPER(TRIM())", ex(P.sku[P.sku != psk]))
issue("products", "sku", "Price-revision rows: the same SKU twice with different last_updated", psk.duplicated().sum(), "High", "Keep the row with the latest last_updated (older rows -> product_price_history)", ex(psk[psk.duplicated()], 3), basis="surplus rows")
issue("products", "category", "30 spellings for 8 categories ('Toys', 'Sports', 'GROCERY', 'Books and Stationery' ...)", P.category.fillna("").nunique(), "Medium", "Derive from the SKU code (KN-EL- = Electronics ...)", ex(P.category.drop_duplicates(), 5), basis="distinct spellings")
issue("products", "sub_category", "Sub-category case / spacing differences ('mobiles' vs 'Mobiles')", (P.sub_category.fillna("") != P.sub_category.fillna("").str.strip().str.title()).sum(), "Low", "TRIM + proper-case (keep canonical spelling)", ex(P.sub_category[P.sub_category.fillna("").str.islower()], 3))
issue("products", "mrp", "MRP as text with '₹' and thousands comma ('₹ 20,449.00')", P.mrp.fillna("").str.contains("[₹,]", regex=True).sum(), "High", "Strip everything except digits and '.'", ex(P.mrp[P.mrp.fillna("").str.contains("[₹,]", regex=True)], 3))
pm, pc = P.mrp.map(num), P.cost_price.fillna("").map(lambda x: num(x))
pm = P.mrp.fillna("").map(lambda x: float(re.sub(r"[^0-9.]", "", x)) if re.sub(r"[^0-9.]", "", x) else None)
issue("products", "cost_price", "Cost price blank (margin cannot be computed)", (P.cost_price.fillna("").str.strip() == "").sum(), "High", "Keep NULL, dq_flag 'NO_COST'; excluded from margin", ex(psk[P.cost_price.fillna("").str.strip() == ""], 3))
issue("products", "cost_price", "Cost price higher than MRP (negative margin / typo)", (pc > pm).sum(), "Medium", "Keep, dq_flag 'COST_GT_MRP'", ex(psk[pc > pm], 3))
issue("products", "launch_date", "Two date layouts (dd-mm-yyyy and yyyy-mm-dd)", P.launch_date.fillna("").str.match(r"^\d{2}-\d{2}-\d{4}$").sum(), "Low", "fn_parse_date", ex(P.launch_date[P.launch_date.fillna("").str.match(r"^\d{2}-\d{2}-\d{4}$")]))
issue("products", "status", "Status spellings ('active', 'ACTIVE', 'DISC')", (P.status.fillna("") != P.status.fillna("").map({"Active": "Active", "Discontinued": "Discontinued"}).fillna("")).sum(), "Low", "Map to Active / Discontinued", ex(P.status[~P.status.isin(["Active", "Discontinued"])], 3))
issue("products", "brand", "Brand blank", (P.brand.fillna("").str.strip() == "").sum(), "Low", "Keep NULL", "")

# ============================== RETURNS =========================================================================
R = ret
rid = s(R.return_id)
issue("returns", "return_id", "Blank rows in the returns log", (rid == "").sum(), "Low", "Delete blank rows", "(empty)")
issue("returns", "return_id", "Exact duplicate return records (same return_id repeated)", rid[rid != ""].duplicated().sum(), "High", "Keep first occurrence", ex(rid[(rid != "") & rid.duplicated()], 3), basis="surplus rows")
oref = s(R.order_ref)
issue("returns", "order_ref", "Order reference as 'ORD#KNS250400057' or lower case", (oref.str.contains("#") | (oref != oref.str.upper())).sum() - (oref == "").sum() * 0, "Medium", "Strip 'ORD#', UPPER", ex(oref[oref.str.contains("#")], 2))
issue("returns", "sku", "SKU with trailing space, lower case or no hyphens", (~R.sku.fillna("").str.match(r"^KN-[A-Z]{2}-\d{4}$") & (rid != "")).sum(), "Medium", "Same SKU normalisation as orders", ex(R.sku[~R.sku.fillna("").str.match(r"^KN-[A-Z]{2}-\d{4}$") & (rid != "")], 3))
issue("returns", "return_date", "Three date layouts (yyyy-mm-dd, dd/mm/yyyy, dd-Mon-yyyy)", (~R.return_date.fillna("").str.match(r"^\d{4}-\d{2}-\d{2}$") & (rid != "")).sum(), "Low", "fn_parse_date", ex(R.return_date[R.return_date.fillna("").str.match(r"^\d{2}/")], 2))
issue("returns", "return_reason", "28 free-text spellings of 6 standard reasons", R.return_reason.fillna("").nunique(), "Medium", "Map to the 6 standard reasons", ex(R.return_reason.dropna().drop_duplicates(), 5), basis="distinct spellings")
issue("returns", "refund_amt", "Refund as text: '₹1,043.10', '1,299'", R.refund_amt.fillna("").str.contains("[₹,]", regex=True).sum(), "High", "Strip symbols, CAST(DECIMAL)", ex(R.refund_amt[R.refund_amt.fillna("").str.contains("[₹,]", regex=True)], 3))
issue("returns", "item_condition", "Case differences (RESALEABLE / resaleable)", (R.item_condition.fillna("") != R.item_condition.fillna("").str.title()).sum() - (rid == "").sum(), "Low", "Proper-case", ex(R.item_condition[R.item_condition.fillna("").str.islower()], 3))

# ============================== STORES / TARGETS ================================================================
S = stores
issue("stores", "store_code", "QA test store 'QA-TEST' in the master", (S.store_code.str.strip().str.upper() == "QA-TEST").sum(), "High", "Exclude from dim_store", "QA-TEST")
issue("stores", "region", "Region as letter / lower case ('N', 'south', 'S')", (~S.region.isin(["North", "South", "East", "West"])).sum() - 1, "Medium", "Map by first letter", ex(S.region[~S.region.isin(["North", "South", "East", "West"])], 4))
issue("stores", "city", "City alias ('N. Delhi', 'Bangalore', 'Calcutta', 'BBSR', 'Amdavad', upper case)", (S.city != S.city.map(lambda c: c)).sum() + S.city.isin(["N. Delhi", "Bangalore", "Calcutta", "BBSR", "Amdavad", "CHENNAI", "PATNA", "KOLKATA"]).sum(), "Medium", "map_city_alias", ex(S.city[S.city.isin(["N. Delhi", "Bangalore", "Calcutta", "BBSR", "Amdavad"])], 5))
issue("stores", "opened_on", "Mixed date layouts (yyyy-mm-dd vs dd/mm/yyyy)", S.opened_on.str.match(r"^\d{2}/").sum(), "Low", "fn_parse_date", ex(S.opened_on[S.opened_on.str.match(r"^\d{2}/")]))
issue("targets", "(layout)", "Targets are WIDE (one column per month) and in ₹ lakh; the .xlsx also has a 'Total' row and a formula column", 4, "High", "Unpivot to (region, month_start, target_lakh, target_inr = lakh × 100,000)", "Apr-25 ... Mar-26", basis="regions")

# ---------- cross-table: referential integrity (using normalised keys) --------------------------------------------
cust_ids = set(cm_ids) | set(cd.cust_id.str.upper())
oc = D.customer_id.fillna("").str.strip().str.upper().str.replace(r"^CUST-", "C", regex=True)
oc = oc.map(lambda v: "C" + re.sub(r"\D", "", v).zfill(5) if re.sub(r"\D", "", v) else "")
orphan_c = oc[(oc != "") & ~oc.isin(cust_ids)]
issue("orders", "customer_id", "Orphan customer: ID exists in no CRM file (master + delta)", len(orphan_c), "Medium", "Keep the sales (real money), flag 'ORPHAN_CUSTOMER'", ex(orphan_c.drop_duplicates(), 4), basis="data rows incl. duplicates")
ret_ord = oref.str.replace(r"^ORD#", "", regex=True).str.upper()
rr = R[rid != ""].assign(o=ret_ord[rid != ""]).drop_duplicates("return_id")
issue("returns", "order_ref", "Orphan return: order id not present in the sales files", (~rr.o.isin(set(D.oid))).sum(), "High", "Remove returns whose order line does not exist (log the count)", ex(rr.o[~rr.o.isin(set(D.oid))], 3), basis="distinct return ids")

lastcopy = D.sort_values(["file_month", "stg_id"], ascending=[False, False]).drop_duplicates("key").assign(cust=oc.reindex(D.index))
lastcopy = lastcopy[lastcopy.cust.fillna("") != ""]
multi = lastcopy.groupby("oid").cust.nunique()
issue("orders", "customer_id", "Lines of ONE order carry different customer ids (an out-of-range C09xxx id next to the real customer)", (multi > 1).sum(), "High",
      "An order has one customer: replace the orphan id by the order's single CRM-known customer + flag CUSTOMER_FROM_ORDER", ex(multi[multi > 1].index.to_series().reset_index(drop=True), 2),
      basis="distinct orders (latest copy of each line)")
issues_df = pd.DataFrame(ISSUES)
issues_df.insert(0, "Issue Number", [f"DQ-{i:02d}" for i in range(1, len(issues_df) + 1)])
issues_df = issues_df.rename(columns={"Count_basis": "Count basis", "Proposed_Fix": "Proposed Fix"})

# After sql/02_cleaning.sql has run, enrich every issue with what the SQL actually did (table dq_rule_log).
try:
    _c = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")
    rl = pd.read_sql("select dq_id, clean_table, rule, rows_affected from dq_rule_log", _c)
    _c.close()
    rl = rl.rename(columns={"dq_id": "Issue Number", "clean_table": "Clean table", "rule": "SQL rule applied", "rows_affected": "Rows affected (SQL)"})
    issues_df = issues_df.merge(rl, on="Issue Number", how="left")
    def _status(r):
        rule = str(r["SQL rule applied"]).lower()
        if r["SQL rule applied"] is None or rule == "nan":
            return "Open"
        if "flag" in rule or "kept" in rule:
            return "Flagged & kept"
        if "delete" in rule or "removed" in rule or "exclude" in rule:
            return "Removed"
        return "Fixed"
    issues_df["Status"] = issues_df.apply(_status, axis=1)
except Exception as exc:                      # first run, before the clean tables exist
    print("dq_rule_log not available yet:", exc)

# ============================== COLUMN PROFILE ==================================================================
NUMERIC = {"quantity", "unit_price", "discount", "shipping_fee", "mrp", "cost_price", "refund_amt"}
rows = []
for tname, df in TABLES.items():
    for col in [c for c in df.columns if c not in ("stg_id", "loaded_at")]:
        v = df[col]
        nulls = int(v.isna().sum())
        txt = v.dropna().astype(str)
        blanks = int((txt.str.strip() == "").sum())
        nn = txt[txt.str.strip() != ""]
        norm = nn.str.strip().str.lower()
        vc = nn.value_counts()
        pats = nn.map(sig).value_counts()
        rec = dict(Table=tname, Column=col, Rows=len(df), Nulls=nulls, Blanks=blanks, Non_blank=len(nn),
                   Distinct_raw=nn.nunique(), Distinct_trim_lower=norm.nunique(),
                   Whitespace_padded=int((nn != nn.str.strip()).sum()),
                   Non_ascii=int(nn.map(lambda x: any(ord(c) > 126 for c in x)).sum()),
                   Min_len=int(nn.str.len().min()) if len(nn) else 0, Max_len=int(nn.str.len().max()) if len(nn) else 0,
                   Top_values="; ".join(f"{k[:25]}={n}" for k, n in vc.head(4).items()),
                   Top_patterns="; ".join(f"{k[:25]}={n}" for k, n in pats.head(4).items()),
                   Patterns=len(pats))
        if col in NUMERIC and len(nn):
            nums = nn.map(lambda x: float(re.sub(r"[^0-9.\-]", "", x)) if re.sub(r"[^0-9.\-]", "", x) not in ("", "-", ".") else None).dropna()
            q1, q3 = nums.quantile(.25), nums.quantile(.75)
            iqr = q3 - q1
            rec.update(Num_min=nums.min(), Num_median=nums.median(), Num_p99=nums.quantile(.99), Num_max=nums.max(),
                       Negative=int((nums < 0).sum()), Zero=int((nums == 0).sum()),
                       IQR_outliers=int(((nums < q1 - 3 * iqr) | (nums > q3 + 3 * iqr)).sum()))
        rows.append(rec)
col_prof = pd.DataFrame(rows)
tab_prof = pd.DataFrame([dict(Table=t, Rows=len(df), Columns=len([c for c in df.columns if c not in ("stg_id", "loaded_at")]),
                              Fully_blank_rows=int((df.drop(columns=[c for c in ("stg_id", "loaded_at", "region", "file_month", "source_file") if c in df.columns]).replace("", None).isna().all(axis=1)).sum()))
                         for t, df in TABLES.items()])

# validity profile: key-format and date checks that the generic profile cannot express
valid = []
def vrow(table, check, n, of): valid.append(dict(Table=table, Check=check, Failing=int(n), Out_of=int(of), Pct=round(100 * n / of, 2) if of else 0))
vrow("stg_orders", "order_id matches KN[NSEW]+9 digits (after trim/upper)", (~is_data).sum(), len(O))
vrow("stg_orders", "order_date parses (EU layouts)", (D.d_eu == "UNPARSED").sum(), len(D))
vrow("stg_orders", "future order_date (> 2026-03-31) after parse", sum(1 for d in D.d_eu if hasattr(d, "year") and d > dt.date(2026, 3, 31)), len(D))
vrow("stg_orders", "quantity not a positive number", ((qn.isna()) | (qn <= 0)).sum(), len(D))
vrow("stg_orders", "negative unit_price", (up.map(num) < 0).sum(), len(D))
vrow("stg_customers_master", "customer_id format C+5 digits (after upper)", (~cm_ids.str.match(r"^C\d{5}$")).sum(), len(cm))
vrow("stg_customers_master", "customer_id unique", cm_ids.duplicated().sum(), len(cm))
vrow("stg_products", "sku unique after trim/upper", psk.duplicated().sum(), len(P))
vrow("stg_products", "mrp positive", (pm <= 0).sum(), len(P))
vrow("stg_returns", "return_id unique", rid[rid != ""].duplicated().sum(), (rid != "").sum())
vrow("stg_returns", "return_id present", (rid == "").sum(), len(R))
valid_df = pd.DataFrame(valid)

DOCS = ROOT / "docs"
DOCS.mkdir(exist_ok=True)
with pd.ExcelWriter(DOCS / "Data_Profiling_Report.xlsx", engine="xlsxwriter") as xw:
    for name, df in (("Summary", tab_prof), ("Column_Profile", col_prof), ("Validity_Checks", valid_df)):
        df.to_excel(xw, sheet_name=name, index=False)
        ws, wb = xw.sheets[name], xw.book
        hdr = wb.add_format({"bold": True, "bg_color": "#1F4E78", "font_color": "white", "border": 1, "text_wrap": True, "valign": "top"})
        for i, c in enumerate(df.columns):
            ws.write(0, i, c, hdr)
            ws.set_column(i, i, min(60, max(10, int(df[c].astype(str).str.len().quantile(.9)) + 2, len(str(c)) + 2)))
        ws.freeze_panes(1, 2 if name == "Column_Profile" else 1)
        ws.autofilter(0, 0, len(df), len(df.columns) - 1)
with pd.ExcelWriter(DOCS / "Data_Quality_Issues.xlsx", engine="xlsxwriter") as xw:
    issues_df.to_excel(xw, sheet_name="Issues", index=False)
    ws, wb = xw.sheets["Issues"], xw.book
    hdr = wb.add_format({"bold": True, "bg_color": "#1F4E78", "font_color": "white", "border": 1})
    wrap = wb.add_format({"text_wrap": True, "valign": "top"})
    for i, c in enumerate(issues_df.columns):
        ws.write(0, i, c, hdr)
    for i, w in enumerate([11, 16, 22, 70, 9, 9, 40, 28, 55, 16, 60, 12, 14]):
        ws.set_column(i, i, w, wrap)
    for sev, colr in (("High", "#F8CBAD"), ("Medium", "#FFE699"), ("Low", "#E2EFDA")):
        ws.conditional_format(1, 5, len(issues_df), 5, {"type": "cell", "criteria": "==", "value": f'"{sev}"', "format": wb.add_format({"bg_color": colr})})
    ws.freeze_panes(1, 2)
    ws.autofilter(0, 0, len(issues_df), len(issues_df.columns) - 1)
    summ = issues_df.groupby(["Dataset", "Severity"]).size().unstack(fill_value=0)
    summ["Total"] = summ.sum(axis=1)
    summ.to_excel(xw, sheet_name="Summary")

print(f"Issues catalogued: {len(issues_df)}   (High={int((issues_df.Severity == 'High').sum())}, Medium={int((issues_df.Severity == 'Medium').sum())}, Low={int((issues_df.Severity == 'Low').sum())})")
print(f"Column profile rows: {len(col_prof)}   Tables: {len(tab_prof)}")
print(issues_df[["Issue Number", "Dataset", "Column", "Count", "Severity", "Count basis"]].to_string(index=False, max_colwidth=40))
