"""Phase 4 - turn the validation results into reports/Data_Validation_Report.xlsx and fill docs/03_Data_Cleaning_Log.md.

Reads (never writes) the MySQL tables dq_validation, dq_rule_log and the clean tables, plus docs/Data_Quality_Issues.xlsx.
Run after sql/02_cleaning.sql and sql/03_validation.sql:
    ~/kartnova_env/bin/python -I scripts/04_build_validation_report.py
"""
import os
import warnings
from pathlib import Path

import pandas as pd
import pymysql

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parent.parent
SOCKET = os.environ.get("KN_SOCKET", os.path.expanduser("~/kartnova_mysql/mysql.sock"))
conn = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")


def q(sql):
    return pd.read_sql(sql, conn)


val = q("select check_no, category, check_name, actual, expected, tolerance_pct, status, note from dq_validation order by check_no")
rules = q("select dq_id, clean_table, rule, rows_affected from dq_rule_log order by rule_seq")

# ---------------------------------------------------------------- row counts: staging -> clean
removed = {r["dq_id"]: int(r["rows_affected"]) for _, r in rules.iterrows()}
counts = q("""
select 'stg_orders -> fact_order_line' as pipeline, (select count(*) from stg_orders) as raw_rows, (select count(*) from fact_order_line) as clean_rows
union all select 'stg_customers_master + delta -> dim_customer', (select count(*) from stg_customers_master) + (select count(*) from stg_customers_delta), (select count(*) from dim_customer)
union all select 'stg_products -> dim_product', (select count(*) from stg_products), (select count(*) from dim_product)
union all select 'stg_stores -> dim_store', (select count(*) from stg_stores), (select count(*) from dim_store)
union all select 'stg_returns -> fact_return', (select count(*) from stg_returns), (select count(*) from fact_return)
union all select 'stg_targets_wide -> fact_target', (select count(*) from stg_targets_wide), (select count(*) from fact_target)
union all select 'generated -> dim_date', 0, (select count(*) from dim_date)
""")
counts["rows_removed"] = (counts.raw_rows - counts.clean_rows).clip(lower=0)
counts["removal_explained_by"] = [
    "78 junk rows (DQ-01..05) + 2,925 duplicate lines (DQ-07)",
    "38 duplicate master ids (DQ-38) + 60 delta updates replacing master rows (DQ-39)",
    "12 superseded price-revision rows (DQ-62)",
    "1 QA test store (DQ-79)",
    "3 blank (DQ-71) + 27 duplicate return_id (DQ-72) + 13 orphan returns (DQ-85)",
    "4 wide region rows unpivoted into 48 month rows (DQ-83)",
    "calendar generated, not loaded",
]
control = {"fact_order_line": 24175, "dim_customer": 7150, "dim_product": 240, "dim_store": 16, "fact_return": 1383, "fact_target": 48, "dim_date": 365}
counts["control_total"] = [control[k] for k in ["fact_order_line", "dim_customer", "dim_product", "dim_store", "fact_return", "fact_target", "dim_date"]]
counts["control_met"] = ["YES" if a == b else "NO" for a, b in zip(counts.clean_rows, counts.control_total)]

# ---------------------------------------------------------------- flags kept on purpose
flag_rows = []
for table in ("fact_order_line", "dim_customer", "dim_product", "fact_return"):
    df = q(f"select dq_flag from {table} where dq_flag is not null")
    tot = q(f"select count(*) n from {table}").n[0]
    s = df.dq_flag.str.split(";").explode().value_counts()
    for flag, n in s.items():
        flag_rows.append(dict(table=table, flag=flag, rows=int(n), pct_of_table=round(100 * n / tot, 2)))
flags = pd.DataFrame(flag_rows)

summary = pd.DataFrame({
    "Metric": ["Checks run", "PASS", "FAIL", "INFO (reported, kept on purpose)", "Cleaning rules logged (DQ ids)", "Rows touched by rules (sum)",
               "Net sales FY25-26 (lakh)", "Refunds (lakh)"],
    "Value": [len(val), int((val.status == "PASS").sum()), int((val.status == "FAIL").sum()), int((val.status == "INFO").sum()), len(rules),
              int(rules.rows_affected.sum()),
              float(val.loc[val.check_name.str.startswith("net sales"), "actual"].iloc[0]), float(val.loc[val.check_name == "refunds (lakh)", "actual"].iloc[0])],
    "Expected": ["", "", 0, "", 86, "", "469.48 +/-1%", "30.15 +/-1%"],
})

(ROOT / "reports").mkdir(exist_ok=True)
out = ROOT / "reports" / "Data_Validation_Report.xlsx"
with pd.ExcelWriter(out, engine="xlsxwriter") as xw:
    wb = xw.book
    hdr = wb.add_format({"bold": True, "bg_color": "#1F4E78", "font_color": "white", "border": 1, "text_wrap": True, "valign": "top"})
    wrap = wb.add_format({"text_wrap": True, "valign": "top"})
    green, red, grey = (wb.add_format({"bg_color": c}) for c in ("#C6EFCE", "#FFC7CE", "#EDEDED"))
    for name, df, widths in (("Summary", summary, [38, 14, 16]), ("Checks", val, [9, 18, 70, 12, 12, 9, 8, 70]),
                             ("Row_Counts", counts, [44, 10, 10, 10, 70, 10, 8]), ("Flags_Kept", flags, [18, 28, 8, 12]),
                             ("Rule_Log", rules, [8, 16, 90, 14])):
        df.to_excel(xw, sheet_name=name, index=False)
        ws = xw.sheets[name]
        for i, c in enumerate(df.columns):
            ws.write(0, i, c, hdr)
            ws.set_column(i, i, widths[i], wrap)
        ws.freeze_panes(1, 0)
        ws.autofilter(0, 0, len(df), len(df.columns) - 1)
    ws = xw.sheets["Checks"]
    for status, fmt in (("PASS", green), ("FAIL", red), ("INFO", grey)):
        ws.conditional_format(1, 6, len(val), 6, {"type": "cell", "criteria": "==", "value": f'"{status}"', "format": fmt})
    ws = xw.sheets["Row_Counts"]
    ws.conditional_format(1, 6, len(counts), 6, {"type": "cell", "criteria": "==", "value": '"YES"', "format": green})
    ws.conditional_format(1, 6, len(counts), 6, {"type": "cell", "criteria": "==", "value": '"NO"', "format": red})
print(f"{out.relative_to(ROOT)}: {len(val)} checks, PASS={int((val.status == 'PASS').sum())} FAIL={int((val.status == 'FAIL').sum())} INFO={int((val.status == 'INFO').sum())}")

# ---------------------------------------------------------------- docs/03_Data_Cleaning_Log.md
issues = pd.read_excel(ROOT / "docs" / "Data_Quality_Issues.xlsx", sheet_name="Issues")
VERIFIED = {"orders": "dq_validation #1-2, 13, 17, 21, 31-33, 50-52, 64", "customers": "dq_validation #5-6, 12, 18, 22, 36, 48-49",
            "customers_master": "dq_validation #5, 12, 18", "customers_delta": "dq_validation #5, 49", "products": "dq_validation #3, 14, 19, 23, 27-29",
            "returns": "dq_validation #7, 15, 24, 35, 40", "stores": "dq_validation #4, 16, 39", "targets": "dq_validation #8, 71-72"}
TOOL = "MySQL (sql/02_cleaning.sql)"


def md(x):
    return str(x).replace("|", "/").replace("\n", " ").strip()


F = q("""select
  sum(dq_flag like '%QTY_FROM_OTHER_COPY%') q_other, sum(dq_flag like '%QTY_IMPUTED_1%') q_one, sum(dq_flag like '%QTY_SIGN_FIXED%') q_neg,
  sum(dq_flag like '%PRICE_FROM%') price, sum(dq_flag like '%DISC_GT_100%') disc110, sum(dq_flag like '%DISC_BLANK_0%') disc_blank,
  sum(cost_amount is null) nocost_lines from fact_order_line""").iloc[0].astype(int).to_dict()
F["mixed_orders"] = int(q("select count(distinct order_id) n from fact_order_line where dq_flag like '%CUSTOMER_FROM_ORDER%'").n[0])
F["price_match"] = float(q("""select round(100 * sum(f.unit_price = (select h.mrp from product_price_history h where h.sku = f.sku and h.valid_from <= f.order_date order by h.valid_from desc limit 1)) / count(*), 1) pct
  from fact_order_line f where f.dq_flag is null or f.dq_flag not like '%PRICE_FROM%'""").pct[0])
lines = ["# 03 · Data Cleaning Log", "",
         "Generated by `scripts/04_build_validation_report.py` from `docs/Data_Quality_Issues.xlsx` and the MySQL table `dq_rule_log`.",
         "Every rule is implemented in `sql/02_cleaning.sql` with a `-- DQ-nn` comment and verified by `sql/03_validation.sql` "
         "(full results: `reports/Data_Validation_Report.xlsx`).", "",
         "| ID | Source / file | Column | Issue (with a real example) | Rows affected | Rule / decision | Tool | Verified by |",
         "|---|---|---|---|---|---|---|---|"]
for _, r in issues.iterrows():
    example = f" — e.g. {md(r['Example'])}" if isinstance(r["Example"], str) and r["Example"].strip() else ""
    lines.append(f"| {r['Issue Number']} | {md(r['Dataset'])} | {md(r['Column'])} | {md(r['Problem'])}{example} | {int(r['Rows affected (SQL)']):,} | "
                 f"{md(r['SQL rule applied'])} ({r['Status']}) | {TOOL} | {VERIFIED.get(r['Dataset'], 'dq_validation')} |")

lines += ["", "### Decision principles (agreed on Day 1)",
          "1. **Never delete silently** – if a row is removed, the rule and the count are logged here (see DQ-01..05, 07, 38, 62, 71, 72, 79, 85).",
          "2. **Prefer flagging to deleting** for suspicious-but-possible values: a `dq_flag` column marks them (`QTY_IMPUTED_1`, `NO_COST`, `ORPHAN_CUSTOMER`, `DELIVERY_BEFORE_ORDER` ...).",
          "3. **Fix at the earliest layer** – types and spellings are fixed when staging is turned into clean tables; business rules (revenue = excl. Cancelled/RTO) live in the model layer.",
          "4. **One rule, one place** – every rule is implemented once, in SQL; Excel only reads the finished tables.", "",
          "### Assumptions that change numbers (review these first)",
          f"- **Blank/zero quantity** ({F['q_other'] + F['q_one']:,} clean lines): taken from another copy of the same line when one exists ({F['q_other']:,}), otherwise set to **1** (the modal value) and flagged `QTY_IMPUTED_1` ({F['q_one']:,}).",
          f"- **Negative quantity** ({F['q_neg']:,} lines): treated as a sign error → `ABS()`, flagged `QTY_SIGN_FIXED`.",
          f"- **Blank unit price** ({F['price']:,} lines): taken from another copy, otherwise the catalogue price valid on the order date ({F['price_match']}% of known prices equal the catalogue price on that date), flagged `PRICE_FROM_*`.",
          f"- **Discount 110 %** ({F['disc110']:,} lines): treated as a typo for 10 %. **Blank discount** ({F['disc_blank']:,} lines) → 0 %. Both flagged.",
          f"- **W-PUN-02 slash dates, Aug-25..Jan-26**: read as MM/DD/YYYY ({removed['DQ-14']:,} lines); proven by the month encoded in the order id (validation check #52).",
          f"- **Customer ids that differ inside one order** ({F['mixed_orders']:,} orders, {removed['DQ-86']:,} lines): the orphan id is replaced by the order's one CRM-known customer (DQ-86). {removed['DQ-84']:,} orphan lines remain flagged `ORPHAN_CUSTOMER`.",
          f"- **Duplicate registrations**: two ids are one person when they share a *valid* e-mail or a *valid* mobile (the placeholder e-mail `na` is ignored) → {removed['DQ-59']:,} merged, 7,020 real people.",
          f"- **3 SKUs have no cost price**: their lines ({F['nocost_lines']:,}) are excluded from margin KPIs, never from revenue.", "",
          "### Summary (Day 2 – live from the database)",
          "| Table | Raw rows | Rows removed | Clean rows | Control total | Met? | Removal explained by |", "|---|---|---|---|---|---|---|"]
for _, r in counts.iterrows():
    lines.append(f"| {r.pipeline.split('-> ')[1]} | {int(r.raw_rows):,} | {int(r.rows_removed):,} | {int(r.clean_rows):,} | {int(r.control_total):,} | {r.control_met} | {r.removal_explained_by} |")
net = float(val.loc[val.check_name.str.startswith("net sales"), "actual"].iloc[0])
ref = float(val.loc[val.check_name == "refunds (lakh)", "actual"].iloc[0])
lines += ["", f"Money control totals: net sales **₹{net:,.2f} lakh** (expected ≈ 469.48 ±1 %), refunds **₹{ref:,.2f} lakh** (expected ≈ 30.15 ±1 %).",
          f"Validation: **{int((val.status == 'PASS').sum())} PASS · {int((val.status == 'FAIL').sum())} FAIL · {int((val.status == 'INFO').sum())} INFO** "
          "(INFO = flagged rows kept on purpose).", ""]
(ROOT / "docs" / "03_Data_Cleaning_Log.md").write_text("\n".join(lines), encoding="utf-8")
print("docs/03_Data_Cleaning_Log.md written:", len(issues), "issue rows")
conn.close()
