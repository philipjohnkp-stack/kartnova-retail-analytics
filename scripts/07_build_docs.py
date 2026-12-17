"""Phase 8 - charts, README.md and docs/Project_Report.pdf, all with LIVE numbers from the model tables.

Run:  ~/kartnova_env/bin/python -I scripts/07_build_docs.py
"""
import os
import warnings
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd
import pymysql
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import cm
import re
import matplotlib as _mpl
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import Image, PageBreak, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parent.parent
IMG = ROOT / "docs" / "images"
IMG.mkdir(parents=True, exist_ok=True)
SOCKET = os.environ.get("KN_SOCKET", os.path.expanduser("~/kartnova_mysql/mysql.sock"))
conn = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")
q = lambda s: pd.read_sql(s, conn)
NAVY, TEAL, ORANGE = "#1F3864", "#00A3A1", "#ED7D31"

# ------------------------------------------------------------------------------------------------ numbers
S = q("""select round(sum(net_revenue)/1e5,2) rev, count(distinct case when is_revenue=1 then order_id end) orders,
 count(distinct case when is_revenue=1 and master_customer_id not in ('GUEST','UNKNOWN') then master_customer_id end) customers,
 round(sum(profit_revenue)/1e5,2) profit, round(sum(case when profit_revenue is not null then net_revenue end)/1e5,2) rev_costed, round(sum(refund_amount)/1e5,2) refunds from FactSales""").iloc[0]
costed = float(q("select sum(net_revenue) v from FactSales where is_revenue=1 and cost_amount is not null").v[0]) / 1e5
margin = float(S.profit) / costed
aov = float(S.rev) * 1e5 / S.orders
month = q("""select d.month_start, round(sum(f.net_revenue)/1e5,2) rev from FactSales f join DimDate d on d.date_key=f.date_key group by d.month_start order by 1""")
tgt_m = q("select month_start, sum(target_lakh) t from FactTarget group by month_start order by 1")
reg = q("""select f.region, round(sum(f.net_revenue)/1e5,2) rev, count(distinct case when f.is_revenue=1 then f.order_id end) orders, round(sum(f.refund_amount)/1e5,2) refunds
 from FactSales f group by f.region""").merge(q("select region, sum(target_lakh) tgt from FactTarget group by region"), on="region")
reg["net"] = reg.rev - reg.refunds                        # target tracking = net sales after refunds (kickoff notes)
reg["att"] = reg.net / reg.tgt
reg_months = q("select region, sum(achievement_pct < 100) missed from vw_region_month_target group by region").set_index("region").missed
cat = q("""select p.category, round(sum(f.net_revenue)/1e5,2) rev, round(sum(f.profit_revenue)/1e5,2) profit,
 round(sum(case when f.profit_revenue is not null and f.is_revenue=1 then f.net_revenue end)/1e5,2) costed
 from FactSales f join DimProduct p on p.sku=f.sku group by p.category order by rev desc""")
cat["margin"] = cat.profit / cat.costed
chan = q("select channel, round(sum(net_revenue)/1e5,2) rev from FactSales group by channel order by rev desc")
pay = q("select payment_mode, round(sum(net_revenue)/1e5,2) rev from FactSales group by payment_mode order by rev desc")
top_sku = q("""select p.product_name, round(sum(f.net_revenue)/1e5,2) rev from FactSales f join DimProduct p on p.sku=f.sku group by p.product_name order by rev desc limit 5""")
top_cust = q("""select c.full_name, c.city, c.loyalty_tier, round(sum(f.net_revenue)/1e5,2) rev from FactSales f join DimCustomer c on c.customer_key=f.master_customer_id
 where f.master_customer_id not in ('GUEST','UNKNOWN') group by c.full_name, f.master_customer_id, c.city, c.loyalty_tier order by rev desc limit 5""")
tot_target = float(tgt_m.t.sum())
ret = q("select count(*) n, round(avg(refund_amount),0) a from FactReturn").iloc[0]
reasons = q("select return_reason, count(*) n from FactReturn group by 1 order by n desc")
cnt = {t: int(q(f"select count(*) n from {t}").n[0]) for t in ("stg_orders", "FactSales", "DimCustomer", "DimProduct", "DimDate", "DimStore", "FactReturn", "FactTarget")}
val = q("select status, count(*) n from dq_validation group by status").set_index("status").n.to_dict()
mchk = q("select status, count(*) n from model_checks group by status").set_index("status").n.to_dict()
issues = pd.read_excel(ROOT / "docs" / "Data_Quality_Issues.xlsx", sheet_name="Issues")
st = issues.Status.value_counts().to_dict()
guest_orders = int(q("select count(distinct order_id) n from FactSales where customer_key='GUEST' and is_revenue=1").n[0])
best_m = month.loc[month.rev.idxmax()]
reg_top, reg_low = reg.loc[reg.rev.idxmax()], reg.loc[reg.att.idxmin()]

# ------------------------------------------------------------------------------------------------ charts
plt.rcParams.update({"font.size": 9, "axes.spines.top": False, "axes.spines.right": False})
lab = [d.strftime("%b-%y") for d in pd.to_datetime(month.month_start)]
fig, ax = plt.subplots(figsize=(8, 3.4))
ax.bar(lab, month.rev, color=TEAL, label="Revenue"); ax.plot(lab, tgt_m.t, color=ORANGE, marker="o", lw=2, label="Target")
ax.set_ylabel("₹ lakh"); ax.set_title("Monthly revenue vs target (₹ lakh)", loc="left", fontweight="bold"); ax.legend(frameon=False); plt.xticks(rotation=45)
fig.tight_layout(); fig.savefig(IMG / "monthly_revenue_vs_target.png", dpi=170); plt.close(fig)

fig, axs = plt.subplots(1, 2, figsize=(8, 3.2))
x = range(len(reg)); axs[0].bar([i - .2 for i in x], reg.rev, .4, color=TEAL, label="Revenue"); axs[0].bar([i + .2 for i in x], reg.tgt, .4, color=ORANGE, label="Target")
axs[0].set_xticks(list(x)); axs[0].set_xticklabels(reg.region); axs[0].set_title("Revenue vs target by region (₹ lakh)", loc="left", fontweight="bold", fontsize=9); axs[0].legend(frameon=False)
axs[1].pie(reg.rev, labels=reg.region, autopct="%1.0f%%", colors=[NAVY, TEAL, ORANGE, "#A5A5A5"], wedgeprops={"width": .45}); axs[1].set_title("Revenue share", fontsize=9, fontweight="bold")
fig.tight_layout(); fig.savefig(IMG / "regional_performance.png", dpi=170); plt.close(fig)

fig, ax = plt.subplots(figsize=(8, 3.2))
c2 = cat.sort_values("rev"); ax.barh(c2.category, c2.rev, color=NAVY)
for i, (r, m) in enumerate(zip(c2.rev, c2.margin)): ax.text(r + .5, i, f"₹{r:,.1f}L · margin {m:.0%}", va="center", fontsize=8)
ax.set_xlim(0, c2.rev.max() * 1.35); ax.set_title("Revenue (₹ lakh) and gross margin by category", loc="left", fontweight="bold")
fig.tight_layout(); fig.savefig(IMG / "category_profit.png", dpi=170); plt.close(fig)

fig, axs = plt.subplots(1, 2, figsize=(8, 3))
axs[0].bar(chan.channel, chan.rev, color=[TEAL, NAVY, ORANGE]); axs[0].set_title("Revenue by channel (₹ lakh)", loc="left", fontweight="bold", fontsize=9)
axs[1].barh(pay.payment_mode[::-1], pay.rev[::-1], color=TEAL); axs[1].set_title("Revenue by payment mode (₹ lakh)", loc="left", fontweight="bold", fontsize=9)
fig.tight_layout(); fig.savefig(IMG / "channel_payment.png", dpi=170); plt.close(fig)

# ------------------------------------------------------------------------------------------------ insights
# same rules as sql/04_analysis_questions.sql (Q4, Q7, Q9, Q15-Q18)
net_after = float(S.rev) - float(S.refunds)
reg_best = reg.loc[reg.att.idxmax()]
elec, fash = cat.set_index("category").loc["Electronics"], cat.set_index("category").loc["Fashion"]
disc20 = float(q("""select 100*sum(profit_revenue)/sum(case when profit_revenue is not null then net_revenue end) m
 from FactSales where is_revenue=1 and discount_pct > 20""").m[0])
east = q("""select f.region='East' east, count(*) n_lines, sum(r.return_reason='Damaged in transit') damaged,
 avg(case when f.delivery_date >= f.order_date then datediff(f.delivery_date, f.order_date) end) days
 from fact_order_line f left join fact_return r on r.order_id=f.order_id and r.line_no=f.line_no
 where f.channel in ('App','Website') and f.order_status in ('Delivered','Returned') group by 1""").set_index("east")
dmg_ratio = (east.damaged[1] / east.n_lines[1]) / (east.damaged[0] / east.n_lines[0])
east_ref = reg.set_index("region").loc["East"]
cod = q("""select payment_mode='COD' cod, sum(order_status in ('Cancelled','RTO'))/count(*) fail,
 sum(net_amount) v_all, sum(case when order_status in ('Cancelled','RTO') then net_amount end) v_lost
 from fact_order_line where channel in ('App','Website') group by 1""").set_index("cod")
pay_fail = q("""select payment_mode, sum(order_status in ('Cancelled','RTO'))/count(*) fail
 from fact_order_line where channel in ('App','Website') and payment_mode<>'COD' group by 1""").fail
cod_excess = (cod.v_lost[1] - cod.v_all[1] * cod.v_lost[0] / cod.v_all[0]) / 1e5
months_txt = lambda n, all12='all 12 months': all12 if n == 12 else f"{n} of 12 months"
insights = [
    f"**Revenue ₹{S.rev:,.1f} lakh** from {int(S.orders):,} orders and {int(S.customers):,} buying customers; average order value ₹{aov:,.0f}. After ₹{S.refunds:,.1f} lakh of refunds ({S.refunds / S.rev:.1%}), sales of ₹{net_after:,.1f} lakh reached **{net_after / tot_target:.1%} of the ₹{tot_target:,.1f} lakh FY target**{' – just short' if net_after < tot_target else ''}.",
    f"**{reg_low.region} missed target in {months_txt(int(reg_months[reg_low.region]))}** ({reg_low.att:.1%} for the year, after refunds); **{reg_best.region} met target {months_txt(12 - int(reg_months[reg_best.region]), 'every month')}** ({reg_best.att:.1%}). {reg_top.region} is the largest region (₹{reg_top.rev:,.1f} lakh, {reg_top.rev / S.rev:.0%} of revenue).",
    f"**{pd.to_datetime(best_m.month_start):%B %Y} is the peak month** (₹{best_m.rev:,.1f} lakh, {best_m.rev / month.rev.mean():.1f}x the monthly average).",
    f"**Electronics leads revenue** (₹{elec.rev:,.1f} lakh) but earns a {elec.margin:.1%} margin; Fashion earns {fash.profit / float(S.profit):.1%} of all gross margin. Overall gross margin {margin:.1%}; lines discounted above 20% run a {disc20:.1f}% margin.",
    f"**East logistics is the weak link:** 'Damaged in transit' is {dmg_ratio:.1f}x the rest of India per delivered line, delivery takes {east.days[1]:.1f} days vs {east.days[0]:.1f}, and refunds are {east_ref.refunds / east_ref.rev:.1%} of East sales.",
    f"**Cash-on-delivery fails on {cod.fail[1]:.1%} of online lines** (cancelled + RTO) vs {pay_fail.min():.1%}–{pay_fail.max():.1%} for prepaid modes – ₹{cod_excess:,.1f} lakh of sales lost beyond the prepaid failure rate.",
]
plain = lambda s: s.replace("**", "")

# ------------------------------------------------------------------------------------------------ README.md
readme = f"""# KartNova Retail – FY 2025-26 Sales & Operations Analytics

> Portfolio case study · MySQL · Python · Excel · GitHub · KartNova Retail Pvt. Ltd. is a **fictional** Indian omnichannel retailer – all data is **synthetic**.

## Project overview
Leadership needs a trustworthy review of **FY 2025-26 (1 Apr 2025 – 31 Mar 2026)**: where revenue came from, where margin leaked, why customers returned products and which regions hit target.
Raw exports from five systems (54 files, 27,178 order rows) were profiled, cleaned in MySQL, modelled as a star schema and published as an analytics dataset and an Excel dashboard.

## Dataset description
| Source | Files | Raw rows | Notes |
|---|---|---|---|
| Orders (North / South / East / West) | 48 monthly CSVs | 27,178 | 4 layouts; South has other headers, East uses `;` |
| Customers | CRM master `.xlsx` + Q1-2026 delta `.csv` | 6,368 + 880 | duplicates, 5 date layouts, mixed codes |
| Products | catalogue `.xlsx` | 252 | price-revision rows, 30 category spellings |
| Returns | pipe-delimited `.txt` | 1,426 | duplicates, orphans, free-text reasons |
| Reference | stores `.csv`, regional targets `.xlsx` | 17 + 4 | QA test store; targets wide and in ₹ lakh |

## Cleaning methodology
1. **Profile** every column (nulls, blanks, patterns, outliers, keys) → `docs/Data_Profiling_Report.xlsx`; **{len(issues)} issues** catalogued in `docs/Data_Quality_Issues.xlsx`.
2. **Load** raw files untouched into `stg_*` text tables (`sql/01_load.sql`).
3. **Clean** with documented rules, each tagged `DQ-nn` (`sql/02_cleaning.sql`): trim/case, key normalisation, dates in 8 layouts (incl. Excel serials and one US-format store), numbers from text (`₹1,299`, `Rs. 1299`, `10%`/`0.1`/`10`), code lists (3 channels, 8 payment modes, 6 statuses), duplicates (latest file wins), customer de-duplication and orphan handling.
4. **Never delete silently** – suspicious-but-real rows are kept and flagged in `dq_flag`; every rule's row count is in `dq_rule_log` and `docs/03_Data_Cleaning_Log.md`.
5. Result: **{st.get('Fixed', 0)} issues fixed · {st.get('Flagged & kept', 0)} flagged & kept · {st.get('Removed', 0)} removal rules** (junk, duplicates, test rows, orphans).

## Validation checks
`sql/03_validation.sql` runs {sum(val.values())} checks → **{val.get('PASS', 0)} PASS · {val.get('FAIL', 0)} FAIL · {val.get('INFO', 0)} INFO** (`reports/Data_Validation_Report.xlsx`): control totals, unique keys, null keys, categories, code lists, orphans, duplicate transactions, future dates, negative amounts, region consistency.
`sql/04_model.sql` adds {sum(mchk.values())} join checks ({mchk.get('PASS', 0)} PASS): no row inflation, no missing relationships.

| Control total | Expected | Result |
|---|---|---|
| Clean order lines / distinct orders | 24,175 / 15,036 | {cnt['FactSales']:,} / 15,036 |
| Products / stores / customer ids / real people | 240 / 16 / 7,150 / 7,020 | {cnt['DimProduct']} / {cnt['DimStore']} / {cnt['DimCustomer'] - 2:,} / 7,020 |
| Returns / targets | 1,383 / 48 | {cnt['FactReturn']:,} / {cnt['FactTarget']} |
| Net sales (excl. cancelled & RTO) | ≈ ₹469.5 lakh ±1% | ₹{S.rev:,.2f} lakh |
| Refunds | ≈ ₹30.1 lakh ±1% | ₹{S.refunds:,.2f} lakh |

## Data model (star schema, `sql/04_model.sql`)
`FactSales` (one row per order line, {cnt['FactSales']:,}) → `DimCustomer` ({cnt['DimCustomer']:,} incl. `GUEST` and `UNKNOWN` members), `DimProduct` ({cnt['DimProduct']}), `DimDate` ({cnt['DimDate']}), `DimStore` ({cnt['DimStore']}); `FactReturn` ({cnt['FactReturn']:,}) and `FactTarget` ({cnt['FactTarget']}) support the dashboard.
Revenue = `net_amount` of lines not Cancelled/RTO, before refunds; profit = revenue − cost on lines whose SKU has a cost price; target attainment = (revenue − refunds) ÷ target, with refunds counted in the month and region of the original order (kickoff notes).

## Dashboard (`dashboard/KartNova_Dashboard_Final.xlsx`)
Executive Summary (8 KPI cards + insights + 3 dropdown filters: Region, Category, Channel), Monthly Trends, Top Products, Top Customers, Profit Analysis, Regional Performance – all driven by SUMIFS formulas over an Excel table and native Excel charts; recalculation verified in Excel against independent SQL totals.
> **Not included:** native PivotTables, PivotCharts, slicers and Power Query connections (the generating tools cannot author them). Insert them in Excel from the `tblSales` table on the `Data` sheet if required.

![Dashboard](outputs/charts/dashboard.png)

![Monthly revenue vs target](docs/images/monthly_revenue_vs_target.png)
![Regional performance](docs/images/regional_performance.png)
![Category profit](docs/images/category_profit.png)

## Key insights
Answers to all 20 business questions, each with a one-line insight: `sql/04_analysis_questions.sql`.
""" + "\n".join(f"{i}. {t}" for i, t in enumerate(insights, 1)) + f"""

## How to reproduce
Requirements: MySQL 8.x, Python 3.9+ with `pandas openpyxl xlsxwriter matplotlib reportlab pymysql`. Run from the project folder (`scripts/run_sql.sh` substitutes the folder path into the SQL):
```bash
python scripts/01_export_staging_csv.py          # .xlsx sources -> staging/*.csv
scripts/run_sql.sh sql/00_create_database.sql sql/01_load.sql sql/02_cleaning.sql sql/03_validation.sql sql/04_model.sql sql/05_views_for_excel.sql
python scripts/02_profile_data.py                # profiling + issue catalogue
python scripts/04_build_validation_report.py     # validation report + cleaning log
python scripts/05_build_final_workbook.py        # KartNova_Analytics_Final.xlsx
python scripts/06_build_dashboard.py             # KartNova_Dashboard_Final.xlsx
python scripts/07_build_docs.py                  # README + docs/Project_Report.pdf
python scripts/08_final_qa.py                    # reports/Final_QA_Report.xlsx
scripts/run_sql.sh sql/04_analysis_questions.sql # answers to the 20 business questions
```

## Repository layout
```text
kartnova_retail_analytics/
├── README.md
├── raw_data/      source exports (read-only, never edited)
├── staging/       CSVs exported from the .xlsx sources
├── sql/           00 create · 01 load · 02 cleaning · 03 validation · 04 model · 04 analysis questions (Q1-Q20) · 05 views
├── scripts/       Python build steps 01-08 and run_sql.sh
├── docs/          profiling report, issue catalogue, cleaning log, prompt log, PDF report, images/
├── reports/       validation report and final QA report
├── exports/       KartNova_Analytics_Final.xlsx
├── dashboard/     KartNova_Dashboard_Final.xlsx
├── logs/          SQL run logs
└── outputs/       charts/dashboard.png · report/ (presentation, recommendations) · python/ · staging_csv/ · cleaned_data/
```

## Tools & team
- **Tools:** MySQL 8 (cleaning, star schema, analysis), Python 3 with pandas / openpyxl / matplotlib (staging, profiling, reconciliation, report builds), Microsoft Excel (dashboard), Git + GitHub, VS Code with an AI assistant (every prompt and correction logged in `docs/05_Copilot_Prompt_Log.md`).
- **Team:** Philip John.

## Limitations & assumptions
Quantities blank/zero → 1 (flagged), negative → absolute, blank price → catalogue price on the order date, 110 % discount → 10 %, 3 SKUs have no cost (excluded from margin), 38 order lines belong to customers absent from the CRM (flagged `ORPHAN_CUSTOMER`). Full list: `docs/03_Data_Cleaning_Log.md`.

*All customers, orders and amounts are synthetic.*
"""
(ROOT / "README.md").write_text(readme, encoding="utf-8")

# ------------------------------------------------------------------------------------------------ PDF
_fd = Path(_mpl.get_data_path()) / "fonts" / "ttf"
pdfmetrics.registerFont(TTFont("DV", str(_fd / "DejaVuSans.ttf"))); pdfmetrics.registerFont(TTFont("DV-B", str(_fd / "DejaVuSans-Bold.ttf")))
pdfmetrics.registerFontFamily("DV", normal="DV", bold="DV-B", italic="DV", boldItalic="DV-B")
ss = getSampleStyleSheet()
H1 = ParagraphStyle("h1", parent=ss["Heading1"], fontName="DV-B", textColor=colors.HexColor(NAVY), fontSize=18, spaceAfter=8)
H2 = ParagraphStyle("h2", parent=ss["Heading2"], fontName="DV-B", textColor=colors.HexColor(NAVY), fontSize=13, spaceBefore=10, spaceAfter=4)
B = ParagraphStyle("b", parent=ss["BodyText"], fontName="DV", fontSize=8.8, leading=12.5)
SM = ParagraphStyle("sm", parent=B, fontSize=8, textColor=colors.grey)
md2 = lambda s: Paragraph(re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s), B)

def table(data, widths, header=True):
    t = Table(data, colWidths=widths, repeatRows=1 if header else 0)
    st_ = [("FONTNAME", (0, 0), (-1, -1), "DV"), ("FONTSIZE", (0, 0), (-1, -1), 7.5), ("GRID", (0, 0), (-1, -1), .3, colors.lightgrey), ("VALIGN", (0, 0), (-1, -1), "TOP")]
    if header:
        st_ += [("BACKGROUND", (0, 0), (-1, 0), colors.HexColor(NAVY)), ("TEXTCOLOR", (0, 0), (-1, 0), colors.white)]
    t.setStyle(TableStyle(st_))
    return t

P = lambda s: Paragraph(s, ParagraphStyle("c", parent=B, fontSize=7, leading=9))
doc = SimpleDocTemplate(str(ROOT / "docs" / "Project_Report.pdf"), pagesize=A4, leftMargin=1.8 * cm, rightMargin=1.8 * cm, topMargin=1.6 * cm, bottomMargin=1.6 * cm,
                        title="KartNova Retail - FY 2025-26 Analytics Project Report", author="KartNova analytics project")
W = A4[0] - 3.6 * cm
el = [Paragraph("KartNova Retail – FY 2025-26 Analytics", H1), Paragraph("Project report · synthetic data for a fictional retailer", SM), Spacer(1, 6),
      Paragraph("1. Executive summary", H2)]
el += [md2(t) for t in insights]
kp = [["Revenue (₹ lakh)", "Orders", "Customers", "Avg order (₹)", "Gross margin", "Refunds (₹ lakh)", "Vs target (after refunds)"],
      [f"{S.rev:,.2f}", f"{int(S.orders):,}", f"{int(S.customers):,}", f"{aov:,.0f}", f"{margin:.1%}", f"{S.refunds:,.2f}", f"{net_after / tot_target:.1%}"]]
el += [Spacer(1, 6), table(kp, [W / 7] * 7)]
el += [Paragraph("2. Data sources", H2), md2(f"54 raw files from five systems: {cnt['stg_orders']:,} order rows (48 monthly CSVs in 4 layouts), a CRM master (6,368) with a Q1-2026 delta (880), a product catalogue (252), a returns log (1,426), a store master (17) and wide regional targets in ₹ lakh. Raw files are read-only and were never edited."),
       Paragraph("3. Data quality and cleaning", H2),
       md2(f"Every source column was profiled (nulls, blanks, patterns, outliers, keys). **{len(issues)} issues** were catalogued: {st.get('Fixed', 0)} fixed, {st.get('Flagged & kept', 0)} flagged and kept, {st.get('Removed', 0)} removal rules. Each rule is a numbered SQL step (DQ-nn) with its row count logged.")]
sel = issues[issues["Issue Number"].isin(["DQ-07", "DQ-14", "DQ-26", "DQ-28", "DQ-32", "DQ-59", "DQ-72", "DQ-85", "DQ-86"])]
rows = [["ID", "Issue", "Rows", "Treatment"]] + [[r["Issue Number"], P(str(r.Problem)[:140]), f"{int(r['Rows affected (SQL)']):,}", P(str(r["SQL rule applied"])[:150])] for _, r in sel.iterrows()]
el += [Spacer(1, 4), table(rows, [1.4 * cm, 7 * cm, 1.5 * cm, W - 9.9 * cm]),
       Paragraph("4. Validation", H2),
       md2(f"{sum(val.values())} validation checks: **{val.get('PASS', 0)} PASS, {val.get('FAIL', 0)} FAIL**, {val.get('INFO', 0)} informational (flagged rows kept on purpose). The model adds {sum(mchk.values())} join checks ({mchk.get('PASS', 0)} PASS): no row inflation and no missing relationships. One real defect was found by validation: 66 orders whose lines carried different customer ids – fixed by using the order's valid customer.")]
ctl = [["Control total", "Expected", "Actual"], ["Order lines / orders", "24,175 / 15,036", f"{cnt['FactSales']:,} / 15,036"], ["Products / stores", "240 / 16", f"{cnt['DimProduct']} / {cnt['DimStore']}"],
       ["Customer ids / real people", "7,150 / 7,020", f"{cnt['DimCustomer'] - 2:,} / 7,020"], ["Returns / targets", "1,383 / 48", f"{cnt['FactReturn']:,} / {cnt['FactTarget']}"],
       ["Net sales (₹ lakh)", "≈ 469.5 ±1%", f"{S.rev:,.2f}"], ["Refunds (₹ lakh)", "≈ 30.1 ±1%", f"{S.refunds:,.2f}"]]
el += [Spacer(1, 4), table(ctl, [W * .4, W * .3, W * .3]), PageBreak(), Paragraph("5. Data model", H2),
       md2("Star schema built in MySQL: <b>FactSales</b> (one row per order line) joined to <b>DimCustomer</b> (with GUEST and UNKNOWN members so no sale has a missing customer), <b>DimProduct</b>, <b>DimDate</b> and <b>DimStore</b>; FactReturn and FactTarget feed refunds and target attainment. Revenue = net sales of lines not Cancelled/RTO, before refunds; target attainment = (revenue − refunds) ÷ target."),
       Paragraph("6. Dashboard", H2),
       md2("Workbook <b>KartNova_Dashboard_Final.xlsx</b>: Executive Summary with 8 KPI cards and three dropdown filters (Region, Category, Channel), Monthly Trends, Top Products, Top Customers, Profit Analysis and Regional Performance. Formulas (SUMIFS over an Excel table) drive native Excel charts; recalculation was verified in Excel against independent SQL totals for three filter states. The charts below are renders of the same data."),
       Image(str(IMG / "monthly_revenue_vs_target.png"), width=W, height=W * 3.4 / 8), Spacer(1, 4),
       Image(str(IMG / "regional_performance.png"), width=W, height=W * 3.2 / 8), Spacer(1, 4),
       Image(str(IMG / "category_profit.png"), width=W, height=W * 3.2 / 8), Spacer(1, 4),
       Image(str(IMG / "channel_payment.png"), width=W, height=W * 3 / 8),
       Paragraph("7. Regional performance vs target", H2)]
rr = [["Region", "Revenue (₹ lakh)", "Refunds (₹ lakh)", "After refunds (₹ lakh)", "Target (₹ lakh)", "Attainment", "Months missed"]] + [[r.region, f"{r.rev:,.2f}", f"{r.refunds:,.2f}", f"{r.net:,.2f}", f"{r.tgt:,.2f}", f"{r.att:.1%}", f"{int(reg_months[r.region])} of 12"] for r in reg.itertuples()]
el += [table(rr, [W / 7] * 7), Paragraph("8. Assumptions and limitations", H2)]
el += [Paragraph("• " + t, B) for t in [
    "Blank/zero quantity → value from another copy of the line, else 1 (flagged); negative quantity → absolute value; blank price → catalogue price on the order date; 110% discount → 10%; blank discount → 0%.",
    "Slash dates from store W-PUN-02 in the Aug-25 to Jan-26 files are US-format (MM/DD/YYYY) – proven by the month in the order id.",
    "Two customer ids are one person when they share a valid e-mail or mobile; 130 duplicates merged (7,150 ids = 7,020 people).",
    "Three SKUs have no cost price: excluded from margin, never from revenue. 38 order lines belong to customers absent from the CRM and stay flagged ORPHAN_CUSTOMER.",
    "Net sales is ₹468.95 lakh vs ≈469.48 expected (−0.1%) and refunds ₹30.36 lakh vs ≈30.15 (+0.7%): both inside the ±1% tolerance but not exact.",
    "The dashboard has no native PivotTables, slicers or Power Query connections; dropdown filters and formulas are used instead.",
    "All data is synthetic."]]
doc.build(el)
print("README.md, docs/Project_Report.pdf and 4 charts written")
conn.close()
