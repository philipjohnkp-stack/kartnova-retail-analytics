# KartNova Retail – FY 2025-26 Sales & Operations Analytics

> Bootcamp capstone · MySQL · Python · Excel · GitHub · KartNova Retail Pvt. Ltd. is a **fictional** Indian omnichannel retailer – all data is **synthetic**.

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
1. **Profile** every column (nulls, blanks, patterns, outliers, keys) → `docs/Data_Profiling_Report.xlsx`; **86 issues** catalogued in `docs/Data_Quality_Issues.xlsx`.
2. **Load** raw files untouched into `stg_*` text tables (`sql/01_load.sql`).
3. **Clean** with documented rules, each tagged `DQ-nn` (`sql/02_cleaning.sql`): trim/case, key normalisation, dates in 8 layouts (incl. Excel serials and one US-format store), numbers from text (`₹1,299`, `Rs. 1299`, `10%`/`0.1`/`10`), code lists (3 channels, 8 payment modes, 6 statuses), duplicates (latest file wins), customer de-duplication and orphan handling.
4. **Never delete silently** – suspicious-but-real rows are kept and flagged in `dq_flag`; every rule's row count is in `dq_rule_log` and `docs/03_Data_Cleaning_Log.md`.
5. Result: **56 issues fixed · 20 flagged & kept · 10 removal rules** (junk, duplicates, test rows, orphans).

## Validation checks
`sql/03_validation.sql` runs 72 checks → **62 PASS · 0 FAIL · 10 INFO** (`reports/Data_Validation_Report.xlsx`): control totals, unique keys, null keys, categories, code lists, orphans, duplicate transactions, future dates, negative amounts, region consistency.
`sql/04_model.sql` adds 17 join checks (17 PASS): no row inflation, no missing relationships.

| Control total | Expected | Result |
|---|---|---|
| Clean order lines / distinct orders | 24,175 / 15,036 | 24,175 / 15,036 |
| Products / stores / customer ids / real people | 240 / 16 / 7,150 / 7,020 | 240 / 16 / 7,150 / 7,020 |
| Returns / targets | 1,383 / 48 | 1,383 / 48 |
| Net sales (excl. cancelled & RTO) | ≈ ₹469.5 lakh ±1% | ₹468.95 lakh |
| Refunds | ≈ ₹30.1 lakh ±1% | ₹30.36 lakh |

## Data model (star schema, `sql/04_model.sql`)
`FactSales` (one row per order line, 24,175) → `DimCustomer` (7,152 incl. `GUEST` and `UNKNOWN` members), `DimProduct` (240), `DimDate` (365), `DimStore` (16); `FactReturn` (1,383) and `FactTarget` (48) support the dashboard.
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
1. **Revenue ₹468.9 lakh** from 14,141 orders and 4,686 buying customers; average order value ₹3,316. After ₹30.4 lakh of refunds (6.5%), sales of ₹438.6 lakh reached **99.2% of the ₹442.2 lakh FY target** – just short.
2. **North missed target in all 12 months** (90.3% for the year, after refunds); **East met target every month** (108.1%). South is the largest region (₹144.3 lakh, 31% of revenue).
3. **October 2025 is the peak month** (₹68.8 lakh, 1.8x the monthly average).
4. **Electronics leads revenue** (₹185.3 lakh) but earns a 4.1% margin; Fashion earns 45.8% of all gross margin. Overall gross margin 19.7%; lines discounted above 20% run a -6.9% margin.
5. **East logistics is the weak link:** 'Damaged in transit' is 3.6x the rest of India per delivered line, delivery takes 6.1 days vs 4.1, and refunds are 10.3% of East sales.
6. **Cash-on-delivery fails on 18.8% of online lines** (cancelled + RTO) vs 3.4%–5.8% for prepaid modes – ₹10.1 lakh of sales lost beyond the prepaid failure rate.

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
