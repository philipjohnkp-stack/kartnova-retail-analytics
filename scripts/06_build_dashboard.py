"""Phase 7 - build dashboard/KartNova_Dashboard_Final.xlsx.

An interactive, formula-driven dashboard (SUMIFS over an Excel table + native Excel charts). Three dropdown filters
(Region / Category / Channel) on 'Executive Summary' drive every KPI, trend, product, profit and region table.
Formula cells are written WITH their cached values (computed here with pandas for the default 'All / All / All' view), so the
file shows numbers even in viewers that do not recalculate; Excel recalculates on open.

NOT created (the libraries used cannot author them): native PivotTables / PivotCharts / slicers / Power Query connections.
Run:  ~/kartnova_env/bin/python -I scripts/06_build_dashboard.py
"""
import os
import warnings
from pathlib import Path

import pandas as pd
import pymysql
import xlsxwriter
from xlsxwriter.utility import xl_col_to_name, xl_rowcol_to_cell

warnings.filterwarnings("ignore")
ROOT = Path(__file__).resolve().parent.parent
SOCKET = os.environ.get("KN_SOCKET", os.path.expanduser("~/kartnova_mysql/mysql.sock"))
conn = pymysql.connect(unix_socket=SOCKET, user="root", database="kartnova", charset="utf8mb4")
q = lambda s: pd.read_sql(s, conn)

# ------------------------------------------------------------------------------------------------ data
D = q("""
select f.order_id, f.line_no, f.date_key as order_date, d.month_start, d.year_month_label as month_label, d.fiscal_quarter,
       f.region, f.channel, f.store_code, p.category, p.sub_category, f.sku, p.product_name, p.brand,
       f.customer_key, f.master_customer_id, c.full_name as customer_name, c.loyalty_tier,
       f.quantity, f.gross_amount, f.net_amount, f.discount_pct, f.order_status, f.is_revenue,
       f.net_revenue, f.cost_amount, f.profit_revenue, f.refund_amount
from FactSales f join DimProduct p on p.sku = f.sku join DimDate d on d.date_key = f.date_key
join DimCustomer c on c.customer_key = f.customer_key order by f.order_id, f.line_no""")
for c in ("order_date", "month_start"):
    D[c] = pd.to_datetime(D[c])
D["net_rev_costed"] = D.net_revenue.where(D.profit_revenue.notna(), 0.0)         # revenue on lines whose cost is known
D["profit_revenue"] = D.profit_revenue.fillna(0.0)
rev = D[D.is_revenue == 1]
D["flag_order"] = 0
D.loc[rev.drop_duplicates("order_id").index, "flag_order"] = 1                     # first revenue line of each order
D["flag_order_cat"] = 0
D.loc[rev.drop_duplicates(["order_id", "category"]).index, "flag_order_cat"] = 1   # first revenue line of an order within a category
real = rev[~rev.master_customer_id.isin(["GUEST", "UNKNOWN"])]
for k in range(8):                                                                 # bit 1 = region, 2 = category, 4 = channel is filtered
    keys = ["master_customer_id"] + [col for bit, col in ((1, "region"), (2, "category"), (4, "channel")) if k & bit]
    D[f"cflag{k}"] = 0
    D.loc[real.drop_duplicates(keys).index, f"cflag{k}"] = 1
D["is_revenue"] = D.is_revenue.astype(int)
T = q("select region, month_start, target_lakh from FactTarget"); T["month_start"] = pd.to_datetime(T.month_start)
P = q("select sku, product_name, category from DimProduct order by sku")
MONTHS = list(pd.date_range("2025-04-01", "2026-03-01", freq="MS"))
REGIONS, CATS = ["North", "South", "East", "West"], sorted(P.category.unique())
CHANNELS = ["Website", "App", "Store"]
N = len(D)

# ------------------------------------------------------------------------------------------------ workbook & formats
OUT1 = ROOT / "dashboard" / "KartNova_Dashboard_Final.xlsx"
OUT1.parent.mkdir(exist_ok=True)
wb = xlsxwriter.Workbook(str(OUT1), {"default_date_format": "yyyy-mm-dd"})
NAVY, TEAL, ORANGE, GREY, LIGHT = "#1F3864", "#00A3A1", "#ED7D31", "#595959", "#EAF1F8"
F = lambda **k: wb.add_format({"font_name": "Calibri", **k})
f_title = F(bold=True, font_size=22, font_color="white", bg_color=NAVY, valign="vcenter")
f_sub = F(italic=True, font_size=10, font_color="white", bg_color=NAVY, valign="vcenter")
f_h = F(bold=True, font_color="white", bg_color=NAVY, border=1, align="center", valign="vcenter", text_wrap=True)
f_sec = F(bold=True, font_size=13, font_color=NAVY, bottom=2, bottom_color=TEAL)
f_lbl = F(bold=True, font_color=GREY)
f_sel = F(bold=True, bg_color="#FFF2CC", border=1, align="center")
f_txt = F(border=1)
f_wrap = F(text_wrap=True, valign="top", font_size=11)
f_note = F(italic=True, font_size=9, font_color=GREY, text_wrap=True, valign="top")
f_num = F(num_format="#,##0", border=1)
f_inr = F(num_format='#,##0', border=1)
f_lakh = F(num_format='#,##0.00', border=1)
f_pct = F(num_format="0.0%", border=1)
f_date = F(num_format="mmm-yy", border=1, align="left")
kpi_lbl = F(bold=True, font_size=10, font_color="white", bg_color=TEAL, align="center", valign="vcenter")
def kpi_val(fmt):
    return F(bold=True, font_size=20, font_color=NAVY, bg_color=LIGHT, align="center", valign="vcenter", num_format=fmt, border=1, border_color=TEAL)

ws_sum = wb.add_worksheet("Executive Summary")
ws_trend = wb.add_worksheet("Monthly Trends")
ws_prod = wb.add_worksheet("Top Products")
ws_cust = wb.add_worksheet("Top Customers")
ws_prof = wb.add_worksheet("Profit Analysis")
ws_reg = wb.add_worksheet("Regional Performance")
ws_data = wb.add_worksheet("Data")
ws_tgt = wb.add_worksheet("Targets")
ws_calc = wb.add_worksheet("Calc_Products")
ws_lists = wb.add_worksheet("Lists")
ws_help = wb.add_worksheet("Read Me")
for w in (ws_sum, ws_trend, ws_prod, ws_cust, ws_prof, ws_reg):
    w.hide_gridlines(2)
ws_sum.set_tab_color(NAVY); ws_data.set_tab_color("#7F7F7F"); ws_tgt.set_tab_color("#7F7F7F"); ws_calc.set_tab_color("#7F7F7F"); ws_lists.set_tab_color("#7F7F7F")

# ---- Data sheet (an Excel table) + named ranges
cols = list(D.columns)
D_out = D.copy()
ws_data.add_table(0, 0, N, len(cols) - 1, {"name": "tblSales", "style": "Table Style Light 9",
                                            "columns": [{"header": c} for c in cols]})
for j, c in enumerate(cols):
    s = D_out[c]
    if c in ("order_date", "month_start"):
        ws_data.write_column(1, j, [v.to_pydatetime() for v in s], wb.add_format({"num_format": "yyyy-mm-dd"}))
    else:
        ws_data.write_column(1, j, s.astype(object).where(s.notna(), None).tolist())
    ws_data.set_column(j, j, 14)
ws_data.freeze_panes(1, 0)
def name_col(nm, col):
    j = cols.index(col)
    wb.define_name(nm, f"=Data!${xl_col_to_name(j)}$2:${xl_col_to_name(j)}${N + 1}")
for nm, col in (("s_region", "region"), ("s_channel", "channel"), ("s_category", "category"), ("s_sku", "sku"), ("s_month", "month_start"),
                ("s_rev", "net_revenue"), ("s_profit", "profit_revenue"), ("s_costed", "net_rev_costed"), ("s_refund", "refund_amount"),
                ("s_fo", "flag_order"), ("s_foc", "flag_order_cat"), ("s_qty", "quantity"), ("s_cust", "master_customer_id")):
    name_col(nm, col)
cf0, cf7 = cols.index("cflag0"), cols.index("cflag7")
wb.define_name("s_cflags", f"=Data!${xl_col_to_name(cf0)}$2:${xl_col_to_name(cf7)}${N + 1}")

# ---- Targets sheet
ws_tgt.write_row(0, 0, ["region", "month_start", "target_lakh"], f_h)
for i, r in enumerate(T.itertuples(index=False), start=1):
    ws_tgt.write(i, 0, r.region); ws_tgt.write_datetime(i, 1, r.month_start.to_pydatetime(), wb.add_format({"num_format": "yyyy-mm-dd"})); ws_tgt.write(i, 2, r.target_lakh)
ws_tgt.set_column(0, 2, 14)
wb.define_name("t_region", f"=Targets!$A$2:$A${len(T) + 1}"); wb.define_name("t_month", f"=Targets!$B$2:$B${len(T) + 1}"); wb.define_name("t_lakh", f"=Targets!$C$2:$C${len(T) + 1}")

# ---- Lists sheet: dropdown sources + criteria cells
ws_lists.write_column(0, 0, ["Region", "All"] + REGIONS, f_lbl); ws_lists.write_column(0, 1, ["Category", "All"] + CATS, f_lbl); ws_lists.write_column(0, 2, ["Channel", "All"] + CHANNELS, f_lbl)
ws_lists.set_column(0, 3, 26)
wb.define_name("selRegion", "='Executive Summary'!$C$4"); wb.define_name("selCat", "='Executive Summary'!$F$4"); wb.define_name("selChan", "='Executive Summary'!$I$4")
ws_lists.write(0, 4, "criteria (formulas)", f_lbl)
ws_lists.write_formula(1, 4, '=IF(selRegion="All","*",selRegion)', None, "*"); wb.define_name("cRegion", "=Lists!$E$2")
ws_lists.write_formula(2, 4, '=IF(selCat="All","*",selCat)', None, "*"); wb.define_name("cCat", "=Lists!$E$3")
ws_lists.write_formula(3, 4, '=IF(selChan="All","*",selChan)', None, "*"); wb.define_name("cChan", "=Lists!$E$4")
ws_lists.write_formula(4, 4, '=(selRegion<>"All")*1+(selCat<>"All")*2+(selChan<>"All")*4+1', None, 1); wb.define_name("custCol", "=Lists!$E$5")
ws_lists.set_column(4, 4, 22)

# ---- formula helpers (all respect the three filters unless noted)
FILT = "s_region,cRegion,s_category,cCat,s_channel,cChan"
REV = f"SUMIFS(s_rev,{FILT})"
ORD = f'IF(selCat="All",SUMIFS(s_fo,{FILT}),SUMIFS(s_foc,{FILT}))'
CUS = f"SUMIFS(INDEX(s_cflags,0,custCol),{FILT})"
PRO = f"SUMIFS(s_profit,{FILT})"
CST = f"SUMIFS(s_costed,{FILT})"
REF = f"SUMIFS(s_refund,{FILT})"

# ---- cached values for the default (All / All / All) view
tot_rev, tot_ord = D.net_revenue.sum(), int(D.flag_order.sum())
tot_cus, tot_pro, tot_cst, tot_ref = int(D.cflag0.sum()), D.profit_revenue.sum(), D.net_rev_costed.sum(), D.refund_amount.sum()
m_rev = D.groupby("month_start").net_revenue.sum().reindex(MONTHS).fillna(0)
m_ord = D.groupby("month_start").flag_order.sum().reindex(MONTHS).fillna(0)
m_tgt = T.groupby("month_start").target_lakh.sum().reindex(MONTHS).fillna(0)
m_ref = D.groupby("month_start").refund_amount.sum().reindex(MONTHS).fillna(0)          # refunds by ORIGINAL order month
m_net = m_rev - m_ref                                                                  # target tracking = net sales after refunds
r_rev = D.groupby("region").net_revenue.sum().reindex(REGIONS)
r_ord = D.groupby("region").flag_order.sum().reindex(REGIONS)
r_tgt = T.groupby("region").target_lakh.sum().reindex(REGIONS)
r_ref = D.groupby("region").refund_amount.sum().reindex(REGIONS)
r_net = r_rev - r_ref
c_rev = D.groupby("category").net_revenue.sum().reindex(CATS); c_pro = D.groupby("category").profit_revenue.sum().reindex(CATS); c_cst = D.groupby("category").net_rev_costed.sum().reindex(CATS)
s_rev_sku = D.groupby("sku").net_revenue.sum().reindex(P.sku).fillna(0)

# ================================================================================ Executive Summary
ws = ws_sum
ws.set_column(0, 0, 2); ws.set_column(1, 12, 13); ws.set_column(13, 13, 2)
ws.set_row(0, 42); ws.set_row(1, 20)
ws.merge_range(0, 0, 0, 13, "  KartNova Retail  |  FY 2025-26 Sales & Operations Dashboard", f_title)
ws.merge_range(1, 0, 1, 13, "  Fictional Indian omnichannel retailer · synthetic data · revenue = net sales excl. Cancelled & RTO lines, before refunds · target attainment = revenue after refunds ÷ target · amounts in ₹", f_sub)
ws.write(3, 1, "Region", f_lbl); ws.write(3, 2, "All", f_sel); ws.write(3, 4, "Category", f_lbl); ws.write(3, 5, "All", f_sel)
ws.write(3, 7, "Channel", f_lbl); ws.write(3, 8, "All", f_sel)
ws.data_validation(3, 2, 3, 2, {"validate": "list", "source": "=Lists!$A$2:$A$6"}); ws.data_validation(3, 5, 3, 5, {"validate": "list", "source": "=Lists!$B$2:$B$10"})
ws.data_validation(3, 8, 3, 8, {"validate": "list", "source": "=Lists!$C$2:$C$5"})
ws.merge_range(3, 10, 3, 12, "◄ choose a value; every sheet updates", f_note)
cards = [("TOTAL REVENUE (₹ lakh)", f"={REV}/100000", tot_rev / 1e5, '#,##0.00'), ("TOTAL ORDERS", f"={ORD}", tot_ord, '#,##0'),
         ("CUSTOMERS (real people)", f"={CUS}", tot_cus, '#,##0'), ("AVG ORDER VALUE (₹)", f"=IFERROR({REV}/{ORD},0)", tot_rev / tot_ord, '#,##0'),
         ("GROSS PROFIT (₹ lakh)", f"={PRO}/100000", tot_pro / 1e5, '#,##0.00'), ("PROFIT MARGIN", f"=IFERROR({PRO}/{CST},0)", tot_pro / tot_cst, '0.0%'),
         ("REFUNDS (₹ lakh)", f"={REF}/100000", tot_ref / 1e5, '#,##0.00'), ("REFUND RATE (% of revenue)", f"=IFERROR({REF}/{REV},0)", tot_ref / tot_rev, '0.0%')]
ws.set_row(5, 22); ws.set_row(6, 40); ws.set_row(8, 22); ws.set_row(9, 40)
for i, (lbl, formula, val, nf) in enumerate(cards):
    r0, c0 = (5, 1 + 3 * i) if i < 4 else (8, 1 + 3 * (i - 4))
    ws.merge_range(r0, c0, r0, c0 + 2, lbl, kpi_lbl)
    ws.merge_range(r0 + 1, c0, r0 + 1, c0 + 2, "", kpi_val(nf))
    ws.write_formula(r0 + 1, c0, formula, kpi_val(nf), val)
ws.write(11, 1, "Key insights (FY 2025-26, all regions / categories / channels)", f_sec)
for c in range(2, 13): ws.write(11, c, "", f_sec)
r_att = r_net / 1e5 / r_tgt
top_reg = r_rev.idxmax(); worst_att = r_att.idxmin(); best_att = r_att.idxmax()
best_m = m_rev.idxmax(); cat_top = c_rev.idxmax(); cat_marg = (c_pro / c_cst).idxmax(); cat_low = (c_pro / c_cst).idxmin()
chan = D.groupby("channel").net_revenue.sum(); ret_rate = tot_ref / tot_rev
top_sku = s_rev_sku.idxmax(); top_name = P.set_index("sku").product_name[top_sku]
real_c = real.groupby("master_customer_id").net_revenue.sum().sort_values(ascending=False)
top10_share = real_c.head(10).sum() / tot_rev
insights = [
    f"1. Revenue is ₹{tot_rev/1e5:,.1f} lakh from {tot_ord:,} orders (avg ₹{tot_rev/tot_ord:,.0f}); after ₹{tot_ref/1e5:,.1f} lakh of refunds that is {(tot_rev - tot_ref)/1e5/m_tgt.sum():.1%} of the ₹{m_tgt.sum():,.1f} lakh target.",
    f"2. {top_reg} is the largest region (₹{r_rev[top_reg]/1e5:,.1f} lakh, {r_rev[top_reg]/tot_rev:.0%}); attainment after refunds ranges from {r_att.min():.1%} ({worst_att}) to {r_att.max():.1%} ({best_att}).",
    f"3. {best_m:%B %Y} is the peak month (₹{m_rev.max()/1e5:,.1f} lakh, {m_rev.max()/m_rev.mean():.1f}x the monthly average).",
    f"4. {cat_top} earns the most revenue (₹{c_rev[cat_top]/1e5:,.1f} lakh); {cat_marg} has the best margin ({(c_pro/c_cst)[cat_marg]:.0%}) and {cat_low} the weakest ({(c_pro/c_cst)[cat_low]:.0%}).",
    f"5. Overall gross margin is {tot_pro/tot_cst:.1%} (lines with a known cost). Refunds are ₹{tot_ref/1e5:,.1f} lakh = {ret_rate:.1%} of revenue.",
    f"6. Best-selling SKU: {top_name} ({top_sku}). The 10 biggest customers account for only {top10_share:.1%} of revenue - sales are broad-based.",
    f"7. Channels: Website ₹{chan['Website']/1e5:,.1f} L · App ₹{chan['App']/1e5:,.1f} L · Store ₹{chan['Store']/1e5:,.1f} L. {int(D[D.customer_key=='GUEST'].flag_order.sum()):,} orders were guest checkouts.",
]
for i, t in enumerate(insights):
    ws.merge_range(12 + i, 1, 12 + i, 12, t, f_wrap); ws.set_row(12 + i, 30)
ws.merge_range(20, 1, 21, 12, "Filters: Region and Channel apply to orders; Category applies to order lines (an order counts once per category it contains). "
               "'Customers' counts distinct real people (duplicate registrations merged; guest checkouts excluded). Targets exist per region only, so attainment is "
               "meaningful when Category = All and Channel = All. Top Customers is a fixed FY view (not filtered).", f_note)

# ================================================================================ Monthly Trends
ws = ws_trend
ws.set_column(0, 0, 11); ws.set_column(1, 8, 15)
ws.merge_range(0, 0, 0, 8, "Monthly Trends - revenue vs target and month-on-month growth", f_title); ws.set_row(0, 34)
ws.merge_range(1, 0, 1, 8, '="Filters ► Region: "&selRegion&"   Category: "&selCat&"   Channel: "&selChan', f_note)
ws.write_formula(1, 0, '="Filters ► Region: "&selRegion&"   Category: "&selCat&"   Channel: "&selChan', f_note, "Filters ► Region: All   Category: All   Channel: All")
heads = ["Month", "Revenue (₹ lakh)", "Target (₹ lakh)", "Attainment (after refunds)", "Orders", "Avg order value (₹)", "MoM growth", "Gross profit (₹ lakh)", "Margin"]
ws.write_row(3, 0, heads, f_h); ws.set_row(3, 32)
m_pro = D.groupby("month_start").profit_revenue.sum().reindex(MONTHS); m_cst = D.groupby("month_start").net_rev_costed.sum().reindex(MONTHS)
for i, m in enumerate(MONTHS):
    r = 4 + i; a = f"$A{r + 1}"; flt = f"s_month,{a},{FILT}"
    ws.write_datetime(r, 0, m.to_pydatetime(), f_date)
    ws.write_formula(r, 1, f"=SUMIFS(s_rev,{flt})/100000", f_lakh, m_rev[m] / 1e5)
    ws.write_formula(r, 2, f"=SUMIFS(t_lakh,t_month,{a},t_region,cRegion)", f_lakh, m_tgt[m])
    ws.write_formula(r, 3, f"=IFERROR((B{r + 1}-SUMIFS(s_refund,{flt})/100000)/C{r + 1},0)", f_pct, m_net[m] / 1e5 / m_tgt[m])
    ws.write_formula(r, 4, f'=IF(selCat="All",SUMIFS(s_fo,{flt}),SUMIFS(s_foc,{flt}))', f_num, m_ord[m])
    ws.write_formula(r, 5, f"=IFERROR(B{r + 1}*100000/E{r + 1},0)", f_inr, m_rev[m] / m_ord[m])
    if i == 0:
        ws.write(r, 6, "n/a", f_txt)
    else:
        ws.write_formula(r, 6, f"=IFERROR(B{r + 1}/B{r}-1,0)", f_pct, m_rev[m] / m_rev[MONTHS[i - 1]] - 1)
    ws.write_formula(r, 7, f"=SUMIFS(s_profit,{flt})/100000", f_lakh, m_pro[m] / 1e5)
    ws.write_formula(r, 8, f"=IFERROR(H{r + 1}*100000/SUMIFS(s_costed,{flt}),0)", f_pct, m_pro[m] / m_cst[m])
ws.write(16, 0, "Total", f_h)
for c, (fm, nf, v) in {1: ("=SUM(B5:B16)", f_lakh, tot_rev / 1e5), 2: ("=SUM(C5:C16)", f_lakh, m_tgt.sum()), 4: ("=SUM(E5:E16)", f_num, m_ord.sum()), 7: ("=SUM(H5:H16)", f_lakh, tot_pro / 1e5)}.items():
    ws.write_formula(16, c, fm, nf, v)
ws.write_formula(16, 3, f"=IFERROR((B17-{REF}/100000)/C17,0)", f_pct, (tot_rev - tot_ref) / 1e5 / m_tgt.sum())
ch = wb.add_chart({"type": "column"})
ch.add_series({"name": "Revenue (₹ lakh)", "categories": "='Monthly Trends'!$A$5:$A$16", "values": "='Monthly Trends'!$B$5:$B$16", "fill": {"color": TEAL}})
ln = wb.add_chart({"type": "line"})
ln.add_series({"name": "Target (₹ lakh)", "categories": "='Monthly Trends'!$A$5:$A$16", "values": "='Monthly Trends'!$C$5:$C$16", "line": {"color": ORANGE, "width": 2.5}, "marker": {"type": "circle"}})
ch.combine(ln); ch.set_title({"name": "Monthly revenue vs target (₹ lakh)"}); ch.set_legend({"position": "bottom"}); ch.set_x_axis({"num_format": "mmm-yy", "date_axis": False})
ch.set_size({"width": 760, "height": 340}); ws.insert_chart("A19", ch)
g = wb.add_chart({"type": "line"})
g.add_series({"name": "MoM growth", "categories": "='Monthly Trends'!$A$6:$A$16", "values": "='Monthly Trends'!$G$6:$G$16", "line": {"color": NAVY, "width": 2.25}, "marker": {"type": "diamond"}})
g.set_title({"name": "Month-on-month revenue growth"}); g.set_y_axis({"num_format": "0%"}); g.set_legend({"none": True}); g.set_size({"width": 560, "height": 340}); ws.insert_chart("G19", g)

# ================================================================================ Calc_Products + Top Products
ws = ws_calc
ws.write_row(0, 0, ["sku", "product_name", "category", "revenue (filtered, ₹)", "rank"], f_h)
ranks = s_rev_sku.rank(method="first", ascending=False).astype(int)
# rank with tie-break by order of appearance, same as RANK + COUNTIF(prior equal)
vals = s_rev_sku.tolist(); rk = []
for i, v in enumerate(vals):
    rk.append(1 + sum(1 for x in vals if x > v) + sum(1 for x in vals[:i] if x == v))
for i, r in enumerate(P.itertuples(index=False), start=1):
    ws.write(i, 0, r.sku); ws.write(i, 1, r.product_name); ws.write(i, 2, r.category)
    ws.write_formula(i, 3, f"=SUMIFS(s_rev,s_sku,A{i + 1},s_region,cRegion,s_category,cCat,s_channel,cChan)", None, vals[i - 1])
    ws.write_formula(i, 4, f"=RANK(D{i + 1},$D$2:$D${len(P) + 1})+COUNTIF($D$2:D{i + 1},D{i + 1})-1", None, rk[i - 1])
ws.set_column(0, 0, 12); ws.set_column(1, 1, 38); ws.set_column(2, 2, 24); ws.set_column(3, 4, 18)
ws = ws_prod
ws.set_column(0, 0, 6); ws.set_column(1, 1, 12); ws.set_column(2, 2, 38); ws.set_column(3, 3, 24); ws.set_column(4, 6, 16)
ws.merge_range(0, 0, 0, 6, "Top 10 Products by revenue", f_title); ws.set_row(0, 34)
ws.write_formula(1, 0, '="Filters ► Region: "&selRegion&"   Category: "&selCat&"   Channel: "&selChan', f_note, "Filters ► Region: All   Category: All   Channel: All")
ws.write_row(3, 0, ["#", "SKU", "Product", "Category", "Revenue (₹ lakh)", "Units", "Share of revenue"], f_h); ws.set_row(3, 30)
order = sorted(range(len(vals)), key=lambda i: rk[i])
for n in range(1, 11):
    r = 3 + n; i = order[n - 1]; sku = P.sku[i]
    m = f"MATCH($A{r + 1},Calc_Products!$E$2:$E${len(P) + 1},0)"
    ws.write(r, 0, n, f_num)
    ws.write_formula(r, 1, f"=INDEX(Calc_Products!$A$2:$A${len(P) + 1},{m})", f_txt, sku)
    ws.write_formula(r, 2, f"=INDEX(Calc_Products!$B$2:$B${len(P) + 1},{m})", f_txt, P.product_name[i])
    ws.write_formula(r, 3, f"=INDEX(Calc_Products!$C$2:$C${len(P) + 1},{m})", f_txt, P.category[i])
    ws.write_formula(r, 4, f"=INDEX(Calc_Products!$D$2:$D${len(P) + 1},{m})/100000", f_lakh, vals[i] / 1e5)
    ws.write_formula(r, 5, f"=SUMIFS(s_qty,s_sku,B{r + 1},s_region,cRegion,s_category,cCat,s_channel,cChan,s_rev,\">0\")", f_num, int(D[(D.sku == sku) & (D.net_revenue > 0)].quantity.sum()))
    ws.write_formula(r, 6, f"=IFERROR(E{r + 1}*100000/{REV},0)", f_pct, vals[i] / tot_rev)
b = wb.add_chart({"type": "bar"})
b.add_series({"name": "Revenue (₹ lakh)", "categories": "='Top Products'!$C$5:$C$14", "values": "='Top Products'!$E$5:$E$14", "fill": {"color": TEAL}, "data_labels": {"value": True, "num_format": "0.0"}})
b.set_title({"name": "Top 10 products - revenue (₹ lakh)"}); b.set_y_axis({"reverse": True}); b.set_legend({"none": True}); b.set_size({"width": 820, "height": 380}); ws.insert_chart("A17", b)

# ================================================================================ Top Customers (fixed FY view)
ws = ws_cust
cust = (real.groupby("master_customer_id").agg(revenue=("net_revenue", "sum"), orders=("order_id", "nunique"), units=("quantity", "sum")).sort_values("revenue", ascending=False).head(10))
cinfo = q("select customer_key, full_name, loyalty_tier, city, region from DimCustomer").set_index("customer_key")
ws.set_column(0, 0, 6); ws.set_column(1, 1, 14); ws.set_column(2, 2, 26); ws.set_column(3, 6, 14)
ws.merge_range(0, 0, 0, 7, "Top 10 Customers by revenue (real people, duplicate registrations merged)", f_title); ws.set_row(0, 34)
ws.merge_range(1, 0, 1, 7, "Fixed full-year view - not affected by the dashboard filters. Guest checkouts and unknown customers are excluded.", f_note)
ws.write_row(3, 0, ["#", "Customer id", "Name", "Tier", "City", "Orders", "Revenue (₹ lakh)", "Share of revenue"], f_h); ws.set_row(3, 30)
ws.set_column(7, 7, 16)
for n, (cid, r) in enumerate(cust.iterrows(), start=1):
    i = cinfo.loc[cid]
    ws.write_row(3 + n, 0, [n, cid, i.full_name, i.loyalty_tier, i.city], f_txt)
    ws.write(3 + n, 5, int(r.orders), f_num); ws.write(3 + n, 6, r.revenue / 1e5, f_lakh); ws.write(3 + n, 7, r.revenue / tot_rev, f_pct)
b = wb.add_chart({"type": "bar"})
b.add_series({"name": "Revenue (₹ lakh)", "categories": "='Top Customers'!$C$5:$C$14", "values": "='Top Customers'!$G$5:$G$14", "fill": {"color": NAVY}, "data_labels": {"value": True, "num_format": "0.00"}})
b.set_title({"name": "Top 10 customers - revenue (₹ lakh)"}); b.set_y_axis({"reverse": True}); b.set_legend({"none": True}); b.set_size({"width": 820, "height": 380}); ws.insert_chart("A17", b)

# ================================================================================ Profit Analysis
ws = ws_prof
ws.set_column(0, 0, 26); ws.set_column(1, 6, 16)
ws.merge_range(0, 0, 0, 6, "Profit Analysis by category", f_title); ws.set_row(0, 34)
ws.write_formula(1, 0, '="Filters ► Region: "&selRegion&"   Channel: "&selChan&"   (Category rows are fixed)"', f_note, "Filters ► Region: All   Channel: All   (Category rows are fixed)")
ws.write_row(3, 0, ["Category", "Revenue (₹ lakh)", "Cost of revenue (₹ lakh)", "Gross profit (₹ lakh)", "Margin", "Share of revenue", "Share of profit"], f_h); ws.set_row(3, 32)
for i, cat in enumerate(CATS):
    r = 4 + i; flt = f"s_category,$A{r + 1},s_region,cRegion,s_channel,cChan"
    ws.write(r, 0, cat, f_txt)
    ws.write_formula(r, 1, f"=SUMIFS(s_rev,{flt})/100000", f_lakh, c_rev[cat] / 1e5)
    ws.write_formula(r, 2, f"=(SUMIFS(s_costed,{flt})-SUMIFS(s_profit,{flt}))/100000", f_lakh, (c_cst[cat] - c_pro[cat]) / 1e5)
    ws.write_formula(r, 3, f"=SUMIFS(s_profit,{flt})/100000", f_lakh, c_pro[cat] / 1e5)
    ws.write_formula(r, 4, f"=IFERROR(D{r + 1}*100000/SUMIFS(s_costed,{flt}),0)", f_pct, c_pro[cat] / c_cst[cat])
    ws.write_formula(r, 5, f"=IFERROR(B{r + 1}/B$13,0)", f_pct, c_rev[cat] / tot_rev)
    ws.write_formula(r, 6, f"=IFERROR(D{r + 1}/D$13,0)", f_pct, c_pro[cat] / tot_pro)
ws.write(12, 0, "Total", f_h)
for c, (fm, nf, v) in {1: ("=SUM(B5:B12)", f_lakh, tot_rev / 1e5), 2: ("=SUM(C5:C12)", f_lakh, (tot_cst - tot_pro) / 1e5), 3: ("=SUM(D5:D12)", f_lakh, tot_pro / 1e5)}.items():
    ws.write_formula(12, c, fm, f_lakh, v)
ws.write_formula(12, 4, "=IFERROR(D13*100000/(C13*100000+D13*100000),0)", f_pct, tot_pro / tot_cst)
ws.write(14, 0, "Margin = gross profit / revenue on order lines whose SKU has a cost price (3 SKUs have none and are excluded from margin, not from revenue).", f_note)
c1 = wb.add_chart({"type": "column"})
c1.add_series({"name": "Revenue (₹ lakh)", "categories": "='Profit Analysis'!$A$5:$A$12", "values": "='Profit Analysis'!$B$5:$B$12", "fill": {"color": TEAL}})
c1.add_series({"name": "Gross profit (₹ lakh)", "categories": "='Profit Analysis'!$A$5:$A$12", "values": "='Profit Analysis'!$D$5:$D$12", "fill": {"color": ORANGE}})
c1.set_title({"name": "Revenue and gross profit by category (₹ lakh)"}); c1.set_legend({"position": "bottom"}); c1.set_size({"width": 700, "height": 360}); ws.insert_chart("A17", c1)
c2 = wb.add_chart({"type": "bar"})
c2.add_series({"name": "Margin", "categories": "='Profit Analysis'!$A$5:$A$12", "values": "='Profit Analysis'!$E$5:$E$12", "fill": {"color": NAVY}, "data_labels": {"value": True, "num_format": "0.0%"}})
c2.set_title({"name": "Gross margin by category"}); c2.set_legend({"none": True}); c2.set_x_axis({"num_format": "0%"}); c2.set_size({"width": 520, "height": 360}); ws.insert_chart("F17", c2)

# ================================================================================ Regional Performance
ws = ws_reg
ws.set_column(0, 0, 14); ws.set_column(1, 9, 15)
ws.merge_range(0, 0, 0, 9, "Regional Performance vs target", f_title); ws.set_row(0, 34)
ws.write_formula(1, 0, '="Filters ► Category: "&selCat&"   Channel: "&selChan&"   (Region rows are fixed; targets exist per region only)"', f_note, "Filters ► Category: All   Channel: All   (Region rows are fixed; targets exist per region only)")
ws.write_row(3, 0, ["Region", "Revenue (₹ lakh)", "Target (₹ lakh)", "Attainment (after refunds)", "Variance after refunds (₹ lakh)", "Orders", "Avg order value (₹)", "Refunds (₹ lakh)", "Refund rate", "Share of revenue"], f_h); ws.set_row(3, 32)
for i, rg in enumerate(REGIONS):
    r = 4 + i; flt = f"s_region,$A{r + 1},s_category,cCat,s_channel,cChan"
    ws.write(r, 0, rg, f_txt)
    ws.write_formula(r, 1, f"=SUMIFS(s_rev,{flt})/100000", f_lakh, r_rev[rg] / 1e5)
    ws.write_formula(r, 2, f"=SUMIFS(t_lakh,t_region,$A{r + 1})", f_lakh, r_tgt[rg])
    ws.write_formula(r, 3, f"=IFERROR((B{r + 1}-H{r + 1})/C{r + 1},0)", f_pct, r_net[rg] / 1e5 / r_tgt[rg])
    ws.write_formula(r, 4, f"=B{r + 1}-H{r + 1}-C{r + 1}", f_lakh, r_net[rg] / 1e5 - r_tgt[rg])
    ws.write_formula(r, 5, f'=IF(selCat="All",SUMIFS(s_fo,{flt}),SUMIFS(s_foc,{flt}))', f_num, r_ord[rg])
    ws.write_formula(r, 6, f"=IFERROR(B{r + 1}*100000/F{r + 1},0)", f_inr, r_rev[rg] / r_ord[rg])
    ws.write_formula(r, 7, f"=SUMIFS(s_refund,{flt})/100000", f_lakh, r_ref[rg] / 1e5)
    ws.write_formula(r, 8, f"=IFERROR(H{r + 1}/B{r + 1},0)", f_pct, r_ref[rg] / r_rev[rg])
    ws.write_formula(r, 9, f"=IFERROR(B{r + 1}/B$9,0)", f_pct, r_rev[rg] / tot_rev)
ws.write(8, 0, "Total", f_h)
for c, (fm, nf, v) in {1: ("=SUM(B5:B8)", f_lakh, tot_rev / 1e5), 2: ("=SUM(C5:C8)", f_lakh, r_tgt.sum()), 4: ("=SUM(E5:E8)", f_lakh, (tot_rev - tot_ref) / 1e5 - r_tgt.sum()), 5: ("=SUM(F5:F8)", f_num, r_ord.sum()), 7: ("=SUM(H5:H8)", f_lakh, tot_ref / 1e5)}.items():
    ws.write_formula(8, c, fm, nf, v)
ws.write_formula(8, 3, "=IFERROR((B9-H9)/C9,0)", f_pct, (tot_rev - tot_ref) / 1e5 / r_tgt.sum())
ws.write(10, 0, "Channel mix (revenue, ₹ lakh) - follows Region and Category filters", f_sec)
for c in range(1, 4): ws.write(10, c, "", f_sec)
ws.write_row(11, 0, ["Channel", "Revenue (₹ lakh)", "Share"], f_h)
chv = D.groupby("channel").net_revenue.sum()
for i, chn in enumerate(CHANNELS):
    r = 12 + i
    ws.write(r, 0, chn, f_txt)
    ws.write_formula(r, 1, f"=SUMIFS(s_rev,s_channel,$A{r + 1},s_region,cRegion,s_category,cCat)/100000", f_lakh, chv[chn] / 1e5)
    ws.write_formula(r, 2, f"=IFERROR(B{r + 1}/SUM($B$13:$B$15),0)", f_pct, chv[chn] / chv.sum())
r1 = wb.add_chart({"type": "column"})
r1.add_series({"name": "Revenue (₹ lakh)", "categories": "='Regional Performance'!$A$5:$A$8", "values": "='Regional Performance'!$B$5:$B$8", "fill": {"color": TEAL}, "data_labels": {"value": True, "num_format": "0.0"}})
r1.add_series({"name": "Target (₹ lakh)", "categories": "='Regional Performance'!$A$5:$A$8", "values": "='Regional Performance'!$C$5:$C$8", "fill": {"color": ORANGE}})
r1.set_title({"name": "Revenue vs target by region (₹ lakh)"}); r1.set_legend({"position": "bottom"}); r1.set_size({"width": 620, "height": 340}); ws.insert_chart("A18", r1)
r2 = wb.add_chart({"type": "doughnut"})
r2.add_series({"name": "Share of revenue", "categories": "='Regional Performance'!$A$5:$A$8", "values": "='Regional Performance'!$B$5:$B$8", "data_labels": {"percentage": True}})
r2.set_title({"name": "Revenue share by region"}); r2.set_size({"width": 420, "height": 340}); ws.insert_chart("G18", r2)

# ---- Executive Summary charts (re-use the tables above)
e1 = wb.add_chart({"type": "column"})
e1.add_series({"name": "Revenue (₹ lakh)", "categories": "='Monthly Trends'!$A$5:$A$16", "values": "='Monthly Trends'!$B$5:$B$16", "fill": {"color": TEAL}})
e2 = wb.add_chart({"type": "line"})
e2.add_series({"name": "Target (₹ lakh)", "categories": "='Monthly Trends'!$A$5:$A$16", "values": "='Monthly Trends'!$C$5:$C$16", "line": {"color": ORANGE, "width": 2.5}, "marker": {"type": "circle"}})
e1.combine(e2); e1.set_title({"name": "Monthly revenue vs target (₹ lakh)"}); e1.set_legend({"position": "bottom"}); e1.set_size({"width": 560, "height": 300})
ws_sum.insert_chart("B24", e1)
e3 = wb.add_chart({"type": "bar"})
e3.add_series({"name": "Revenue (₹ lakh)", "categories": "='Profit Analysis'!$A$5:$A$12", "values": "='Profit Analysis'!$B$5:$B$12", "fill": {"color": NAVY}})
e3.set_title({"name": "Revenue by category (₹ lakh)"}); e3.set_legend({"none": True}); e3.set_size({"width": 560, "height": 300}); ws_sum.insert_chart("H24", e3)

# ================================================================================ Read Me
ws = ws_help
ws.set_column(0, 0, 130)
lines = ["KartNova Dashboard - how it works", "",
         "• Use the three yellow dropdowns on 'Executive Summary' (Region, Category, Channel). Every KPI, table and chart recalculates.",
         "• All numbers come from the 'Data' sheet (the model table FactSales joined to product and customer attributes) via SUMIFS formulas.",
         "• Revenue = net_amount of order lines whose status is not Cancelled or RTO, before refunds. Orders / Customers are distinct counts, made filter-safe with helper flag columns in 'Data'.",
         "• Gross profit = revenue - cost on lines whose SKU has a cost price; margin = profit / revenue of those lines.",
         "• Target attainment = (revenue - refunds) / target, with refunds counted in the month and region of the original order (kickoff notes: target sales are net of refunds).",
         "• Source of the data: sql/04_model.sql -> KartNova_Analytics_Final.xlsx. Rebuild with scripts/06_build_dashboard.py.",
         "• NOT included: native PivotTables, PivotCharts, slicers and Power Query connections - the tools used to generate this file cannot author them. "
         "To add them in Excel: select the 'Data' table (tblSales) > Insert > PivotTable / Slicer.",
         "• Data is synthetic (fictional retailer)."]
for i, t in enumerate(lines):
    ws.write(i, 0, t, F(bold=(i == 0), font_size=14 if i == 0 else 11, text_wrap=True))
ws_sum.activate()
wb.close()
print(OUT1.relative_to(ROOT), f"{OUT1.stat().st_size/1024:.0f} KB")
conn.close()
