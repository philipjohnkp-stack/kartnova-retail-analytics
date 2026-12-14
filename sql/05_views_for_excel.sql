/* ============================================================================
   KartNova Retail Analytics  |  05_views_for_excel.sql
   ----------------------------------------------------------------------------
   Views are the hand-over point to Excel. Excel never sees staging tables.
   Export each view: run SELECT * FROM <view>; in Workbench > result grid >
   Export (disk icon) > CSV > save to outputs/cleaned_data/<view>.csv
   Then load the CSVs in Excel with Data > Get Data > From Text/CSV (or From Folder).
   ========================================================================== */

USE kartnova;

-- WORKED EXAMPLE: one wide row per order line - the main pivot source for the dashboard.
CREATE OR REPLACE VIEW vw_sales_lines AS
SELECT
  f.order_id,
  f.line_no,
  f.order_date,
  d.month_start,
  d.month_name,
  d.fiscal_month,
  d.fiscal_quarter,
  f.region,
  f.store_code,
  s.store_type,
  f.channel,
  f.payment_mode,
  f.order_status,
  f.sku,
  p.product_name,
  p.category,
  p.sub_category,
  p.brand,
  f.customer_id,
  c.master_customer_id,
  c.loyalty_tier,
  f.quantity,
  f.unit_price,
  f.discount_pct,
  f.gross_amount,
  f.net_amount,
  f.cost_amount,
  f.net_amount - f.cost_amount                                 AS gross_margin,
  CASE WHEN f.order_status IN ('Cancelled', 'RTO') THEN 0 ELSE 1 END AS counts_as_sale,
  DATEDIFF(f.delivery_date, f.order_date)                      AS delivery_days
FROM fact_order_line AS f
JOIN dim_date        AS d ON d.date_key = f.order_date
LEFT JOIN dim_store    AS s ON s.store_code = f.store_code
LEFT JOIN dim_product  AS p ON p.sku = f.sku
LEFT JOIN dim_customer AS c ON c.customer_id = f.customer_id;

-- Target tracking uses net sales AFTER refunds (kickoff notes: "excluding cancelled and RTO lines, minus refunds").
-- Refunds are attributed to the region and month of the ORIGINAL order, the same rule as Q4.
CREATE OR REPLACE VIEW vw_region_month_target AS
SELECT
  t.region,
  t.month_start,
  COALESCE(s.net_sales_inr, 0)                                              AS net_sales_inr,
  COALESCE(s.refunds_inr, 0)                                                AS refunds_inr,
  COALESCE(s.net_sales_inr, 0) - COALESCE(s.refunds_inr, 0)                 AS net_after_refunds_inr,
  t.target_inr,
  ROUND(100 * (COALESCE(s.net_sales_inr, 0) - COALESCE(s.refunds_inr, 0)) / t.target_inr, 2) AS achievement_pct
FROM fact_target AS t
LEFT JOIN (
  SELECT f.region, d.month_start,
         SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.net_amount ELSE 0 END) AS net_sales_inr,
         SUM(COALESCE(r.refund_amount, 0))                                                    AS refunds_inr
  FROM fact_order_line AS f
  JOIN dim_date        AS d ON d.date_key = f.order_date
  LEFT JOIN fact_return AS r ON r.order_id = f.order_id AND r.line_no = f.line_no
  GROUP BY f.region, d.month_start
) AS s ON s.region = t.region AND s.month_start = t.month_start;

-- One row per return, with the order's region and the product category.
CREATE OR REPLACE VIEW vw_returns_detail AS
SELECT
  r.return_id,
  r.return_date,
  f.region,
  r.warehouse,
  p.category,
  r.return_reason,
  r.item_condition,
  r.refund_amount
FROM fact_return     AS r
JOIN fact_order_line AS f ON f.order_id = r.order_id AND f.line_no = r.line_no
LEFT JOIN dim_product AS p ON p.sku = r.sku;

-- One row per real person (duplicate registrations merged); guests and orphan ids excluded.
CREATE OR REPLACE VIEW vw_customer_summary AS
SELECT
  c.master_customer_id,
  m.loyalty_tier,
  m.region,
  MIN(f.order_date)                                      AS first_order_date,
  MAX(f.order_date)                                      AS last_order_date,
  COUNT(DISTINCT f.order_id)                             AS orders,
  SUM(f.net_amount)                                      AS net_sales,
  ROUND(SUM(f.net_amount) / COUNT(DISTINCT f.order_id), 2) AS avg_order_value
FROM fact_order_line AS f
JOIN dim_customer    AS c ON c.customer_id = f.customer_id
JOIN dim_customer    AS m ON m.customer_id = c.master_customer_id
WHERE f.order_status NOT IN ('Cancelled', 'RTO')
GROUP BY c.master_customer_id, m.loyalty_tier, m.region;

-- One row of headline KPIs. Margin uses costed lines only (DQ-66); target achievement is after refunds.
-- return_rate_pct here = returns per 100 sale lines (the brief's "returned / delivered online lines" rate is Q14).
CREATE OR REPLACE VIEW vw_kpi_headline AS
SELECT
  ROUND(SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.net_amount END) / 1e5, 2)          AS net_sales_lakh,
  COUNT(DISTINCT CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.order_id END)                AS orders,
  ROUND(SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.net_amount END)
        / COUNT(DISTINCT CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.order_id END), 0)    AS avg_order_value_inr,
  ROUND(100 * SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') AND f.cost_amount IS NOT NULL
                       THEN f.net_amount - f.cost_amount END)
            / SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') AND f.cost_amount IS NOT NULL
                       THEN f.net_amount END), 2)                                                          AS margin_pct,
  ROUND(100 * COUNT(r.return_id) / SUM(f.order_status NOT IN ('Cancelled', 'RTO')), 2)                     AS return_rate_pct,
  ROUND(SUM(COALESCE(r.refund_amount, 0)) / 1e5, 2)                                                        AS refunds_lakh,
  ROUND((SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.net_amount END)
         - SUM(COALESCE(r.refund_amount, 0))) / 1e5, 2)                                                    AS net_after_refunds_lakh,
  ROUND(100 * (SUM(CASE WHEN f.order_status NOT IN ('Cancelled', 'RTO') THEN f.net_amount END)
               - SUM(COALESCE(r.refund_amount, 0)))
            / (SELECT SUM(target_inr) FROM fact_target), 2)                                                AS target_achievement_pct
FROM fact_order_line AS f
LEFT JOIN fact_return AS r ON r.order_id = f.order_id AND r.line_no = f.line_no;
