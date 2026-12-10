"""Day 1 - export the three .xlsx sources to staging CSVs (CSV UTF-8, CRLF line endings).

  raw_data/customers/crm_customer_master_2026-01-02.xlsx  sheet CRM_Export -> staging/customers_master.csv
  raw_data/products/product_catalogue_FY2025-26.xlsx       sheet Catalogue  -> staging/product_catalogue.csv
  raw_data/reference/regional_sales_targets_FY2025-26.xlsx sheet Targets    -> staging/regional_targets_wide.csv

Values are written exactly as Excel shows them (text stays text, date cells become ISO yyyy-mm-dd);
NO cleaning happens here - that is the job of sql/02_cleaning.sql. Fully blank rows, the title rows
and the 'Total' row are dropped. Run:  ~/kartnova_env/bin/python scripts/01_export_staging_csv.py
"""
import csv
import datetime as dt
import sys
from pathlib import Path

import openpyxl

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "staging"
OUT.mkdir(exist_ok=True)


def as_text(v):
    """Render a cell the way it would appear in a 'Save as CSV'."""
    if v is None:
        return ""
    if isinstance(v, (dt.datetime, dt.date)):
        return v.strftime("%Y-%m-%d")
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, float):
        return str(int(v)) if v == int(v) else repr(v)
    return str(v)


def export(xlsx, sheet, header_row, out_name, keep=lambda row: True):
    wb = openpyxl.load_workbook(ROOT / xlsx, data_only=True)
    ws = wb[sheet]
    rows = list(ws.iter_rows(min_row=header_row, values_only=True))
    header, body = rows[0], rows[1:]
    body = [[as_text(v) for v in r] for r in body]
    kept = [r for r in body if any(c.strip() for c in r) and keep(r)]
    with open(OUT / out_name, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh, lineterminator="\r\n")
        w.writerow(header)
        w.writerows(kept)
    print(f"{out_name:28s} source rows={len(body):5d}  written={len(kept):5d}  (dropped {len(body) - len(kept)} blank/total rows)")
    return header, kept


export("raw_data/customers/crm_customer_master_2026-01-02.xlsx", "CRM_Export", 4, "customers_master.csv")
export("raw_data/products/product_catalogue_FY2025-26.xlsx", "Catalogue", 4, "product_catalogue.csv")

# Targets: the FY Total column is a formula; cached values may be missing, so recompute it.
wb = openpyxl.load_workbook(ROOT / "raw_data/reference/regional_sales_targets_FY2025-26.xlsx", data_only=True)
ws = wb["Targets"]
rows = list(ws.iter_rows(min_row=4, values_only=True))
header = [str(h) for h in rows[0]]
out = []
for r in rows[1:]:
    if not r[0] or str(r[0]).strip().lower() == "total":
        continue
    months = [as_text(v) for v in r[1:13]]
    total = r[13] if isinstance(r[13], (int, float)) else round(sum(float(m) for m in months), 2)
    out.append([as_text(r[0])] + months + [as_text(total)])
with open(OUT / "regional_targets_wide.csv", "w", newline="", encoding="utf-8") as fh:
    w = csv.writer(fh, lineterminator="\r\n")
    w.writerow(header)
    w.writerows(out)
print(f"{'regional_targets_wide.csv':28s} region rows written={len(out)}")
sys.exit(0)
