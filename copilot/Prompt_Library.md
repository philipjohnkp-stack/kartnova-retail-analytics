# GitHub Copilot – Prompt Library for this project

**How to use Copilot well here**
- Open the repo folder in VS Code. Copilot automatically reads `.github/copilot-instructions.md` (project rules, MySQL 8.4, FY dates).
- Give context: open the relevant file, select the code, or reference files in Chat with `#file` (e.g. `#file:02_Data_Dictionary.md`) or ask about the whole repo with `@workspace`.
- Inline suggestions: write a precise **comment** first, then let Copilot complete the code (press `Tab` to accept, `Esc` to reject).
- Slash commands in Copilot Chat: `/explain`, `/fix`, `/doc`, `/tests`.
- **Never accept code you cannot explain.** Run it on a small sample, check row counts, and log it in `docs/05_Copilot_Prompt_Log.md`.

---

## Day 1 – Explore & profile

| Goal | Prompt | Verify by |
|---|---|---|
| Understand a file | `@workspace What are the differences between the order files in raw_data/orders/south and raw_data/orders/north? List column names side by side.` | Open one file of each and compare headers yourself |
| Issue hunting checklist | `Using #file:02_Data_Dictionary.md, give me a checklist of data-quality checks I should run on the orders column by column.` | Tick each check against real rows |
| Power Query M | `Write Power Query M that renames the South columns (Order No, Order Dt, Cust ID, ...) to the standard names in #file:02_Data_Dictionary.md.` | Column names match after Append |
| Excel formula | `Excel 365 formula: given a text date in A2 that may be dd/mm/yyyy, dd-mm-yyyy or yyyy-mm-dd, return a real date.` | Test on 6 sample dates, incl. 31/10/2025 |

## Day 2 – Load & clean in MySQL

| Goal | Prompt | Verify by |
|---|---|---|
| Normalise codes | `-- DQ-07: map every payment_mode spelling in stg_orders to UPI, Credit Card, Debit Card, COD, Net Banking, Wallet, EMI, Cash` *(as a comment, let inline completion write the CASE)* | `SELECT payment_mode, COUNT(*) ... GROUP BY 1` shows exactly 8 values |
| Explain before you trust | Select `fn_parse_date` → `/explain` | You can describe each branch in your own words |
| Price parsing | `MySQL 8: convert unit_price values like '₹1,299', 'Rs. 1299', '1,299.00' and '' to DECIMAL(10,2). Watch out for 'Rs.'` | Spot-check 10 rows; no value starts with '.' |
| De-duplicate | `MySQL 8 query: keep one row per (order_id, line_no) from stg_orders, preferring the latest file_month, using ROW_NUMBER.` | Count = 24,175 |
| Fix an error | Paste the error message → `/fix` | Re-run; check the row count again |
| Customer duplicates | `How do I find customers in dim_customer who share the same email or mobile under different IDs, and set master_customer_id to the earliest ID?` | 7,020 distinct master IDs |

## Day 3 – Analyse & visualise

| Goal | Prompt | Verify by |
|---|---|---|
| Window functions | `-- Q19: month-over-month growth % of net sales and 3-month moving average using LAG and AVG OVER` | Recalculate two months by hand |
| Pareto | `Share of net sales from the top 10% of customers using NTILE(10), counting master_customer_id, excluding guests.` | Shares across deciles sum to 100% |
| Excel dashboard | `Suggest 6 KPI cards and 5 charts for a sales dashboard answering #file:2026-12-07_email_head_of_sales.txt` | Each chart maps to a stakeholder question |
| Python (stretch) | `pandas: read every CSV under raw_data/orders/east with sep=';' and dtype=str, add the file name as a column.` | Row count equals the MySQL staging count for East |

## Day 4 – Document & publish

| Goal | Prompt | Verify by |
|---|---|---|
| README | `@workspace Draft a README for this repo: summary, folder structure, how to reproduce, key insights (leave numbers as placeholders).` | Fill numbers from your own queries – never from Copilot |
| Doc comments | Select a SQL script → `/doc` | Comments are correct and short |
| Commit message | Source Control → ✨ *Generate commit message* | Message says what changed and why |
| Recommendations | `Turn these findings into 3 recommendations with expected ₹ impact: <paste your numbers>` | Every ₹ figure traces to a query |

---

### Red flags – reject the suggestion if it…
- uses syntax MySQL does not support (`FULL OUTER JOIN`, `QUALIFY`, `ILIKE`, `TOP 10`),
- silently deletes rows without a count,
- hard-codes numbers that should come from the data,
- invents columns that are not in the data dictionary.
