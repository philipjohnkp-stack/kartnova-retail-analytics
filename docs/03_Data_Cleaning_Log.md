# 03 · Data Cleaning Log

Log **every** issue the moment you find it. Give it an ID (`DQ-01`, `DQ-02`, …) and reference that ID in your SQL / Power Query comments.

| ID | Source / file | Column | Issue (with a real example) | Rows affected | Rule / decision | Tool | Verified by |
|---|---|---|---|---|---|---|---|
| DQ-01 | orders/north (all) | — | Footer row `--- End of export: 928 rows ---` at the end of each file | 12 | Delete rows whose `order_id` starts with `---` | MySQL | Count before/after = −12 |
| DQ-02 | orders/all | order_id, line_no | *example – replace with your own finding* | | | | |
| DQ-03 | | | | | | | |

### Decision principles (agree these as a team on Day 1)
1. **Never delete silently** – if a row is removed, the rule and the count are logged here.
2. **Prefer flagging to deleting** for suspicious-but-possible values (e.g. very large quantities): add a `dq_flag` column.
3. **Fix at the earliest layer** – types and spellings in staging, business rules in the clean tables.
4. **One rule, one place** – the same rule must not be implemented differently in Excel and SQL.

### Summary (fill in on Day 2)
| Table | Raw rows | Rows removed | Clean rows | Control total met? |
|---|---|---|---|---|
| fact_order_line | | | | 24,175 |
| dim_customer | | | | 7,150 IDs |
| dim_product | | | | 240 |
| dim_store | | | | 16 |
| fact_return | | | | 1,383 |
