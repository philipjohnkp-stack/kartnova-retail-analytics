# 01 · Project Brief – KartNova Retail FY 2025-26 Analytics

## 1. Background
KartNova Retail Pvt. Ltd. *(fictional)* sells electronics, fashion, home, beauty, grocery, sports, books and toys through its **Website**,
**App** and **16 locations** (12 stores + 4 regional online fulfilment centres) across **North, South, East and West India**.
Each region runs its own order system; customers, products, returns and targets live in four more systems.

## 2. Problem statement
Leadership has no single, trusted view of FY 2025-26 performance. Numbers differ between teams because nobody has combined and
cleaned the raw exports. The Head of Sales needs a reproducible analysis and an interactive dashboard for the FY 2026-27 strategy offsite.

## 3. Stakeholders
| Name | Role | What they care about |
|---|---|---|
| Ananya Rao | Head of Sales & Growth (sponsor) | Revenue, targets, channels, customers |
| Vikram Mehta | CFO | Margin, discounts, refunds, target definition |
| Sourav Das | Head of Supply Chain | Returns, RTO, delivery time, East logistics |
| Fatima Khan | CRM Manager | Customer quality, loyalty programme |
| Ravi Iyer | IT | Data sources and formats |

## 4. Scope
- **In:** FY 2025-26 orders, customers, products, returns, stores, regional targets.
- **Out:** marketing spend, inventory, profit after operating costs, FY 2026-27 data.

## 5. Key business questions
See `sql/04_analysis_questions.sql` for the full list of 20 (18 core + 2 stretch). Headline questions:
1. True net sales by month and region, and achievement against target.
2. Category and product profitability; impact of discounts on margin.
3. Customer value: concentration, loyalty tiers, repeat behaviour.
4. Returns and RTO: rates, reasons, regional differences (East logistics).
5. Cash-on-delivery: cost of cancellations and failed deliveries.

## 6. Deliverables (by Day 4, 17:00)
1. GitHub repository with this folder structure, a rewritten `README.md`, and at least 8 meaningful commits plus 1 merged pull request.
2. Clean MySQL star schema (`dim_*`, `fact_*`) built only from scripts in `sql/`.
3. Completed `docs/03_Data_Cleaning_Log.md` (20+ issues, each with rule, tool and rows affected).
4. Answers to at least 15 business questions (SQL + one-line insight each).
5. Excel dashboard with KPI cards, at least 5 charts and slicers (region, month, channel, category).
6. Analysis report (`outputs/report/`) with 3–5 recommendations quantified in ₹.
7. Copilot prompt log with at least 10 entries.
8. 7-minute presentation + live demo.

## 7. Success criteria
- Control totals in `README.md` reconcile within tolerance.
- Every number in the report can be traced to a query or a pivot.
- A new analyst can rerun the whole pipeline from the README in under 30 minutes.

## 8. Assumptions & definitions
- **Net sales** = quantity × unit price × (1 − discount %). Excludes cancelled and RTO lines and shipping. "Net sales after refunds" subtracts refunds from the returns log.
- **Gross margin** = net sales − quantity × cost price (catalogue).
- **AOV** (average order value) = net sales ÷ number of non-cancelled, non-RTO orders.
- **Return rate** = returned lines ÷ delivered online lines.
- Fiscal quarters: Q1 Apr–Jun, Q2 Jul–Sep, Q3 Oct–Dec, Q4 Jan–Mar.
