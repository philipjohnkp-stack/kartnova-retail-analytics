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

-- TODO: vw_region_month_target
--   region, month_start, net_sales_inr, refunds_inr, net_after_refunds_inr, target_inr, achievement_pct

-- TODO: vw_returns_detail
--   return_id, return_date, region, warehouse, category, return_reason, item_condition, refund_amount

-- TODO: vw_customer_summary (one row per master_customer_id)
--   loyalty_tier, region, first_order_date, last_order_date, orders, net_sales, avg_order_value, rfm_segment (stretch)

-- TODO: vw_kpi_headline (one row) - net sales, orders, AOV, margin %, return rate, target achievement
