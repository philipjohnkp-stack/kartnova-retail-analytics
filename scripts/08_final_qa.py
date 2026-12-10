"""Phase 10 - final QA. Writes reports/Final_QA_Report.xlsx.

1. re-runs sql/00..04 from scratch (proves the scripts execute and are repeatable)
2. duplicate / orphan / join checks on the model tables
3. output files: exist, open, both copies identical
4. dashboard: recalculated in Microsoft Excel (AppleScript) and compared with SQL for three filter states
5. git status + push status
Run:  ~/kartnova_env/bin/python -I scripts/08_final_qa.py
"""
import hashlib
import os
import subprocess
import warnings
from datetime import datetime
from pathlib import Path

import numpy as np
import openpyxl
import pandas as pd
import pymysql

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parent.parent
SOCKET = os.environ.get("KN_SOCKET", os.path.expanduser("~/kartnova_mysql/mysql.sock"))
R = []                                           # (area, check, result, detail)
def rec(area, check, ok, detail=""):
    R.append((area, check, "PASS" if ok is True or ok is np.True_ else ("FAIL" if ok is False or ok is np.False_ else str(ok)), str(detail)))

# ---- 1. SQL scripts execute from scratch
for f in ("00_create_database", "01_load", "02_cleaning", "03_validation", "04_model"):
    p = subprocess.run([str(ROOT / "scripts/run_sql.sh"), str(ROOT / f"sql/{f}.sql")], capture_output=True, text=True)
    errs = [l for l in (p.stdout + p.stderr).splitlines() if "ERROR" in l]
    rec("SQL scripts", f"sql/{f}.sql executes without error", p.returncode == 0 and not errs, f"exit={p.returncode}, errors={len(errs)} {errs[:1]}")

conn = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")
q = lambda s: pd.read_sql(s, conn)
one = lambda s: float(q(s).iloc[0, 0])

# ---- 2. data checks
counts = {"FactSales": 24175, "DimCustomer": 7152, "DimProduct": 240, "DimDate": 365, "DimStore": 16, "FactReturn": 1383, "FactTarget": 48}
for t, n in counts.items():
    rec("Row counts", f"{t} = {n:,}", one(f"select count(*) from {t}") == n, f"{int(one(f'select count(*) from {t}')):,}")
vs = q("select status, count(*) n from dq_validation group by status").set_index("status").n.to_dict()
rec("Validation", "03_validation.sql: no FAIL", vs.get("FAIL", 0) == 0, vs)
ms = q("select status, count(*) n from model_checks group by status").set_index("status").n.to_dict()
rec("Validation", "04_model.sql join checks: no FAIL", ms.get("FAIL", 0) == 0, ms)
rec("No duplicates", "FactSales (order_id, line_no) unique", one("select count(*) - count(distinct order_id, line_no) from FactSales") == 0)
rec("No duplicates", "DimCustomer.customer_key unique", one("select count(*)-count(distinct customer_key) from DimCustomer") == 0)
rec("No duplicates", "DimProduct.sku unique", one("select count(*)-count(distinct sku) from DimProduct") == 0)
rec("No duplicates", "DimDate.date_key unique", one("select count(*)-count(distinct date_key) from DimDate") == 0)
rec("No duplicates", "FactReturn.return_id unique", one("select count(*)-count(distinct return_id) from FactReturn") == 0)
rec("No duplicates", "no duplicate e-mail across different real people", one("select count(*) from (select email from DimCustomer where email is not null group by email having count(distinct master_customer_id) > 1) x") == 0)
rec("No null keys", "FactSales key columns not null", one("select sum(order_id is null)+sum(date_key is null)+sum(customer_key is null)+sum(sku is null)+sum(store_code is null) from FactSales") == 0)
for dim, key, fk in (("DimCustomer", "customer_key", "customer_key"), ("DimProduct", "sku", "sku"), ("DimDate", "date_key", "date_key"), ("DimStore", "store_code", "store_code")):
    rec("No orphans", f"FactSales -> {dim} (missing relationships)", one(f"select count(*) from FactSales f left join {dim} d on d.{key}=f.{fk} where d.{key} is null") == 0)
rec("No orphans", "FactReturn -> FactSales", one("select count(*) from FactReturn r left join FactSales f on f.order_id=r.order_id and f.line_no=r.line_no where f.order_id is null") == 0)
rec("No orphans", "FactTarget region -> DimStore", one("select count(*) from FactTarget t where t.region not in (select region from DimStore)") == 0)
rec("Info", "order lines mapped to the UNKNOWN customer member (id not in any CRM file)", "INFO", int(one("select count(*) from FactSales where customer_key='UNKNOWN'")))
rec("Info", "guest-checkout lines mapped to the GUEST member", "INFO", int(one("select count(*) from FactSales where customer_key='GUEST'")))
rec("No invalid joins", "5-table join keeps the FactSales row count", one("select count(*) from FactSales f join DimCustomer c on c.customer_key=f.customer_key join DimProduct p on p.sku=f.sku join DimDate d on d.date_key=f.date_key join DimStore s on s.store_code=f.store_code") == 24175)
rec("No invalid joins", "refunds in FactSales = refunds in FactReturn", abs(one("select sum(refund_amount) from FactSales") - one("select sum(refund_amount) from FactReturn")) < .01)
net = one("select round(sum(net_revenue)/1e5,2) from FactSales"); ref = one("select round(sum(refund_amount)/1e5,2) from FactSales")
rec("Control totals", "net sales within ±1% of 469.48 lakh", abs(net - 469.48) <= 4.6948, f"{net} lakh ({(net / 469.48 - 1):+.2%})")
rec("Control totals", "refunds within ±1% of 30.15 lakh", abs(ref - 30.15) <= .3015, f"{ref} lakh ({(ref / 30.15 - 1):+.2%})")

# ---- 3. output files
FILES = ["README.md", "docs/Data_Profiling_Report.xlsx", "docs/Data_Quality_Issues.xlsx", "docs/03_Data_Cleaning_Log.md", "docs/Project_Report.pdf",
         "reports/Data_Validation_Report.xlsx", "sql/01_load.sql", "sql/02_cleaning.sql", "sql/03_validation.sql", "sql/04_model.sql",
         "exports/KartNova_Analytics_Final.xlsx", "KartNova_Analytics_Final.xlsx", "dashboard/KartNova_Dashboard_Final.xlsx", "KartNova_Dashboard_Final.xlsx"]
for f in FILES:
    p = ROOT / f
    ok = p.exists() and p.stat().st_size > 0
    if ok and f.endswith(".xlsx"):
        try:
            wb = openpyxl.load_workbook(p, read_only=True); sheets = wb.sheetnames; wb.close()
            detail = f"{p.stat().st_size / 1024:,.0f} KB, opens, sheets={sheets[:6]}"
        except Exception as e:
            ok, detail = False, f"cannot open: {e}"
    else:
        detail = f"{p.stat().st_size / 1024:,.0f} KB" if ok else "missing"
    rec("Output files", f, ok, detail)
sha = lambda p: hashlib.sha256((ROOT / p).read_bytes()).hexdigest()
for a, b in (("exports/KartNova_Analytics_Final.xlsx", "KartNova_Analytics_Final.xlsx"), ("dashboard/KartNova_Dashboard_Final.xlsx", "KartNova_Dashboard_Final.xlsx")):
    rec("Output files", f"both copies identical: {Path(a).name}", sha(a) == sha(b))
wbx = openpyxl.load_workbook(ROOT / "exports/KartNova_Analytics_Final.xlsx", read_only=True)
rec("Output files", "Analytics workbook sheets = FactSales, DimCustomer, DimProduct, DimDate, DataQualitySummary", wbx.sheetnames == ["FactSales", "DimCustomer", "DimProduct", "DimDate", "DataQualitySummary"], wbx.sheetnames); wbx.close()
fs = pd.read_excel(ROOT / "exports/KartNova_Analytics_Final.xlsx", sheet_name="FactSales")
rec("Output files", "Analytics FactSales sheet: 24,175 rows, net sales equals the database", len(fs) == 24175 and abs(fs.net_amount.sum() - one("select sum(net_amount) from FactSales")) < 1, f"{len(fs):,} rows")

# ---- 4. dashboard refresh in Excel
sql_view = {}
sql_view["All"] = q("select round(sum(net_revenue)/1e5,2) rev, count(distinct case when is_revenue=1 then order_id end) orders, count(distinct case when is_revenue=1 and master_customer_id not in ('GUEST','UNKNOWN') then master_customer_id end) cust, round(sum(profit_revenue)/1e5,2) profit from FactSales").iloc[0].tolist()
sql_view["North"] = q("select round(sum(net_revenue)/1e5,2), count(distinct case when is_revenue=1 then order_id end), count(distinct case when is_revenue=1 and master_customer_id not in ('GUEST','UNKNOWN') then master_customer_id end), round(sum(profit_revenue)/1e5,2) from FactSales where region='North'").iloc[0].tolist()
sql_view["Electronics"] = q("select round(sum(f.net_revenue)/1e5,2), count(distinct case when f.is_revenue=1 then f.order_id end), count(distinct case when f.is_revenue=1 and f.master_customer_id not in ('GUEST','UNKNOWN') then f.master_customer_id end), round(sum(f.profit_revenue)/1e5,2) from FactSales f join DimProduct p on p.sku=f.sku where p.category='Electronics'").iloc[0].tolist()
script = '''tell application "Microsoft Excel"
	open POSIX file "/tmp/kn_dash_qa.xlsx"
	set wb to active workbook
	set ws to worksheet "Executive Summary" of wb
	set out to ""
	repeat with pr in {{"All", "All"}, {"North", "All"}, {"All", "Electronics"}}
		set value of range "C4" of ws to item 1 of pr
		set value of range "F4" of ws to item 2 of pr
		calculate full
		set out to out & (value of range "B7" of ws as text) & "|" & (value of range "E7" of ws as text) & "|" & (value of range "H7" of ws as text) & "|" & (value of range "B10" of ws as text) & ";"
	end repeat
	close wb saving no
	return out
end tell'''
try:
    subprocess.run(["cp", str(ROOT / "KartNova_Dashboard_Final.xlsx"), "/tmp/kn_dash_qa.xlsx"], check=True)
    out = subprocess.run(["osascript", "-e", script], capture_output=True, text=True, timeout=240)
    got = [[float(x) for x in s.split("|")] for s in out.stdout.strip().strip(";").split(";")]
    for (name, exp), g in zip(sql_view.items(), got):
        ok = abs(g[0] - exp[0]) < .01 and g[1] == exp[1] and g[2] == exp[2] and abs(g[3] - exp[3]) < .01
        rec("Dashboard refresh", f"Excel recalculation, filter '{name}': revenue / orders / customers / profit equal SQL", ok, f"excel={[round(x, 2) for x in g]} sql={exp}")
except Exception as e:
    rec("Dashboard refresh", "Excel recalculation test", "NOT VERIFIED", f"{type(e).__name__}: {e}")

# ---- 5. git
git = lambda *a: subprocess.run(["git", "-C", str(ROOT), *a], capture_output=True, text=True, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
dirty = [l for l in git("status", "--porcelain").stdout.splitlines() if "Final_QA_Report" not in l]
rec("Git", "working tree clean (apart from this QA report)", not dirty, dirty[:5] or "clean")
rec("Git", "branches exist: main + 4 day branches", all(b in git("branch").stdout for b in ("main", "day-1-profiling", "day-2-cleaning", "day-3-validation", "day-4-dashboard")), git("branch").stdout.split())
lr = git("ls-remote", "--heads", "origin")
if lr.returncode != 0:
    pushed, why = False, "NOT PUSHED - remote unreachable: " + lr.stderr.strip().splitlines()[-1][:90]
elif "refs/heads/main" not in lr.stdout:
    pushed, why = False, "NOT PUSHED - the GitHub repo exists but is empty; git push needs GitHub authentication (token) on this Mac"
else:
    pushed, why = True, "remote heads: " + ", ".join(l.split("refs/heads/")[1] for l in lr.stdout.splitlines())
rec("Git", "pushed to GitHub (origin)", pushed, why)

df = pd.DataFrame(R, columns=["Area", "Check", "Result", "Detail"])
(ROOT / "reports").mkdir(exist_ok=True)
with pd.ExcelWriter(ROOT / "reports" / "Final_QA_Report.xlsx", engine="xlsxwriter") as xw:
    wb = xw.book
    summ = df.Result.value_counts().rename_axis("Result").reset_index(name="Checks")
    summ.insert(0, "Run at", datetime.now().strftime("%Y-%m-%d %H:%M"))
    summ.to_excel(xw, sheet_name="Summary", index=False); df.to_excel(xw, sheet_name="QA_Checks", index=False)
    hdr = wb.add_format({"bold": True, "bg_color": "#1F4E78", "font_color": "white", "border": 1})
    wrap = wb.add_format({"text_wrap": True, "valign": "top"})
    for name, widths, d in (("Summary", [18, 14, 10], summ), ("QA_Checks", [20, 80, 18, 90], df)):
        ws = xw.sheets[name]
        for i, c in enumerate(d.columns): ws.write(0, i, c, hdr); ws.set_column(i, i, widths[i], wrap)
        ws.freeze_panes(1, 0)
    ws = xw.sheets["QA_Checks"]
    for res, col in (("PASS", "#C6EFCE"), ("FAIL", "#FFC7CE"), ("INFO", "#EDEDED"), ("NOT VERIFIED", "#FFEB9C")):
        ws.conditional_format(1, 2, len(df), 2, {"type": "cell", "criteria": "==", "value": f'"{res}"', "format": wb.add_format({"bg_color": col})})
print(df.Result.value_counts().to_dict())
print(df[df.Result.isin(["FAIL", "NOT VERIFIED"])][["Area", "Check", "Detail"]].to_string(index=False, max_colwidth=100))
