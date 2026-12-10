# KartNova Retail – FY 2025-26 Sales & Operations Analytics

> **4-day bootcamp capstone** · MySQL · Excel (Power Query + Pivots) · GitHub Copilot · GitHub · *(optional)* Python/pandas
>
> KartNova Retail Pvt. Ltd. is a **fictional** Indian omnichannel retailer. Every customer, order and amount in this kit is synthetic.

## The business problem

KartNova's leadership meets for the **FY 2026-27 strategy offsite**. The Head of Sales needs a trustworthy, data-backed review of
**FY 2025-26 (1 Apr 2025 – 31 Mar 2026)**: where revenue came from, where margin leaked, why customers returned products, and
which regions hit their targets. The data arrives as **raw exports from five different systems, split across folders** – and it is messy.

Your job: **clean it, model it in MySQL, analyse it, build an Excel dashboard, and publish everything as a professional GitHub repository.**

Start with [`docs/00_stakeholder_inputs`](docs/00_stakeholder_inputs) and [`docs/01_Project_Brief.md`](docs/01_Project_Brief.md).

## Repository structure

```
KartNova_Retail_Bootcamp_Kit/
├── README.md                     ← you are here (rewrite it for your final submission)
├── .github/
│   ├── copilot-instructions.md   ← project context GitHub Copilot reads automatically
│   └── pull_request_template.md
├── docs/
│   ├── 00_stakeholder_inputs/    ← email + kick-off meeting notes (read first!)
│   ├── 01_Project_Brief.md
│   ├── 02_Data_Dictionary.md
│   ├── 03_Data_Cleaning_Log.md   ← fill in as you find issues
│   ├── 04_Analysis_Report_TEMPLATE.md
│   ├── 05_Copilot_Prompt_Log.md
│   └── 06_Presentation_Guide.md
├── raw_data/                     ← READ-ONLY. Never edit these files.
│   ├── orders/{north,south,east,west}/   48 monthly exports, 4 different formats
│   ├── customers/                CRM master (.xlsx) + delta/ (Q1 2026 changes, .csv)
│   ├── products/                 product catalogue (.xlsx)
│   ├── returns/                  warehouse returns log (pipe-delimited .txt)
│   └── reference/                stores master (.csv) + regional targets (.xlsx)
├── sql/                          ← run in order 00 → 05
├── excel/                        ← dashboard template
├── python/                       ← optional stretch notebook
├── copilot/Prompt_Library.md
└── outputs/
    ├── staging_csv/              ← CSVs you export from the .xlsx sources (Day 1)
    ├── cleaned_data/             ← view exports for Excel (Day 3)
    ├── charts/                   ← dashboard screenshots
    └── report/                   ← final report + slides
```

## 4-day plan (summary)

| Day | Theme | Main tools | End-of-day deliverable |
|---|---|---|---|
| 1 | Understand, set up & profile | Excel Power Query, GitHub | Repo live · 20+ issues logged · staging CSVs exported |
| 2 | Load & clean | MySQL, Copilot | Clean star schema · control totals reconciled |
| 3 | Analyse & visualise | MySQL, Excel, Copilot | 18 business questions answered · dashboard v1 |
| 4 | Insights, docs & demo | GitHub, Excel, Markdown | Report · polished repo · release `v1.0` · 7-min demo |

The full day-by-day guide (with checklists, code patterns and the rubric) is in the HTML project guide shared by your instructor.

## Control totals (check your cleaned data against these)

| Check | Expected |
|---|---|
| Clean order lines (unique `order_id` + `line_no`) | **24,175** |
| Distinct orders | **15,036** |
| Products (unique SKUs) | **240** |
| Stores (excluding the QA test store) | **16** |
| Customer IDs after appending the Q1 2026 delta | **7,150** |
| Returns after removing duplicates and orphan orders | **1,383** |
| Net sales FY 2025-26, excl. cancelled & RTO lines, **before** refunds | **≈ ₹469.5 lakh** (±1%) |
| Refunds | **≈ ₹30.1 lakh** (±1%) |

## How to run

1. **MySQL 8.x**: run `sql/00_create_database.sql`, then `sql/01_load_raw_data.sql` (replace the folder path first – see the file header).
2. Clean with `sql/02_cleaning_TODO.sql`, check with `sql/03_validation_checks.sql`.
3. Answer the questions in `sql/04_analysis_questions.sql`; create views with `sql/05_views_for_excel.sql`.
4. Export the views to `outputs/cleaned_data/` and build the dashboard from `excel/KartNova_Dashboard_TEMPLATE.xlsx`.
5. *(Optional)* `python/stretch_pandas_pipeline.ipynb` rebuilds the order pipeline in pandas and compares the totals.

## Rules of the road

- `raw_data/` is read-only. Every fix happens in SQL, Power Query or Python – and is written down in the cleaning log.
- Commit at least **twice a day** with meaningful messages (`feat:`, `fix:`, `docs:`, `data:`).
- Use GitHub Copilot as a pair programmer, not an oracle: **every** generated query is checked against the data, and logged in `docs/05_Copilot_Prompt_Log.md`.

---
*Replace this README on Day 4 with your own: project summary, key insights, dashboard screenshot, how to reproduce, and credits.*
