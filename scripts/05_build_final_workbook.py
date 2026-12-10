"""Phase 6 - export the model tables to KartNova_Analytics_Final.xlsx (exports/ AND project root).

Sheets: FactSales, DimCustomer, DimProduct, DimDate, DataQualitySummary.
Run:  ~/kartnova_env/bin/python -I scripts/05_build_final_workbook.py
"""
import os
import shutil
import warnings
from pathlib import Path

import pandas as pd
import pymysql

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parent.parent
SOCKET = os.environ.get("KN_SOCKET", os.path.expanduser("~/kartnova_mysql/mysql.sock"))
conn = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")
q = lambda s: pd.read_sql(s, conn)

tables = {"FactSales": q("select * from FactSales order by order_id, line_no"),
          "DimCustomer": q("select * from DimCustomer order by customer_key"),
          "DimProduct": q("select * from DimProduct order by sku"),
          "DimDate": q("select * from DimDate order by date_key")}
for df in tables.values():                      # Excel has no date-only type from pandas objects -> real datetimes
    for c in df.columns:
        if df[c].dtype == object and len(df) and hasattr(df[c].dropna().iloc[0] if df[c].notna().any() else None, "year"):
            df[c] = pd.to_datetime(df[c])

val = q("select status, count(*) n from dq_validation group by status")
vals = dict(zip(val.status, val.n))
rules = q("select * from dq_rule_log")
issues = pd.read_excel(ROOT / "docs" / "Data_Quality_Issues.xlsx", sheet_name="Issues")
sales = q("select round(sum(net_revenue)/1e5,2) net_lakh, count(distinct case when is_revenue=1 then order_id end) orders, "
          "count(distinct case when is_revenue=1 and master_customer_id not in ('GUEST','UNKNOWN') then master_customer_id end) customers, "
          "round(sum(refund_amount)/1e5,2) refunds_lakh from FactSales").iloc[0]
rows = [("Source rows staged (orders)", q("select count(*) n from stg_orders").n[0]), ("FactSales rows (clean order lines)", len(tables["FactSales"])),
        ("DimCustomer rows (incl. GUEST, UNKNOWN)", len(tables["DimCustomer"])), ("DimProduct rows", len(tables["DimProduct"])), ("DimDate rows", len(tables["DimDate"])),
        ("FactReturn rows", q("select count(*) n from FactReturn").n[0]),
        ("Data-quality issues detected", len(issues)), ("...fixed", int((issues.Status == "Fixed").sum())),
        ("...flagged and kept (real data, not deleted)", int((issues.Status == "Flagged & kept").sum())),
        ("...rows removed (junk / duplicates / test / orphans)", int((issues.Status == "Removed").sum())),
        ("Validation checks PASS / FAIL / INFO", f"{vals.get('PASS', 0)} / {vals.get('FAIL', 0)} / {vals.get('INFO', 0)}"),
        ("Net sales FY25-26 (lakh, excl. Cancelled & RTO)", float(sales.net_lakh)), ("Revenue orders", int(sales.orders)),
        ("Buying customers (real people)", int(sales.customers)), ("Refunds (lakh)", float(sales.refunds_lakh))]
dqs = pd.DataFrame(rows, columns=["Metric", "Value"])
by_sev = issues.groupby(["Dataset", "Severity"]).size().unstack(fill_value=0).reset_index()

def write(path):
    with pd.ExcelWriter(path, engine="xlsxwriter", datetime_format="yyyy-mm-dd", date_format="yyyy-mm-dd") as xw:
        wb = xw.book
        hdr = wb.add_format({"bold": True, "bg_color": "#1F4E78", "font_color": "white", "border": 1})
        for name, df in {**tables, "DataQualitySummary": dqs}.items():
            df.to_excel(xw, sheet_name=name, index=False)
            ws = xw.sheets[name]
            for i, c in enumerate(df.columns):
                ws.write(0, i, c, hdr)
                ws.set_column(i, i, min(45, max(10, len(str(c)) + 2, int(df[c].astype(str).str.len().quantile(.9)) + 2 if len(df) else 10)))
            ws.freeze_panes(1, 0)
            ws.autofilter(0, 0, len(df), len(df.columns) - 1)
        ws = xw.sheets["DataQualitySummary"]
        by_sev.to_excel(xw, sheet_name="DataQualitySummary", index=False, startrow=len(dqs) + 3)
        ws.write(len(dqs) + 2, 0, "Issues by dataset and severity", wb.add_format({"bold": True}))
        ws.set_column(0, 0, 55)

exports = ROOT / "exports"
exports.mkdir(exist_ok=True)
p1, p2 = exports / "KartNova_Analytics_Final.xlsx", ROOT / "KartNova_Analytics_Final.xlsx"
write(p1)
shutil.copy2(p1, p2)
for p in (p1, p2):
    x = pd.ExcelFile(p)
    print(p.relative_to(ROOT), f"{p.stat().st_size/1024:.0f} KB", {s: len(x.parse(s)) for s in x.sheet_names[:4]})
conn.close()
