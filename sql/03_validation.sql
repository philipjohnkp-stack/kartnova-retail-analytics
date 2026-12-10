/* ============================================================================
   KartNova Retail Analytics  |  03_validation_checks.sql
   ----------------------------------------------------------------------------
   Run after 02_cleaning_TODO.sql. Every check prints ACTUAL vs EXPECTED.
   Paste the output into docs/03_Data_Cleaning_Log.md (Summary table) and
   into your Day-2 pull request. A failed check = go back and fix the rule.
   ========================================================================== */

USE kartnova;

-- 1. Row-count control totals -------------------------------------------------
SELECT 'fact_order_line rows'         AS check_name, COUNT(*) AS actual, 24175 AS expected FROM fact_order_line
UNION ALL SELECT 'distinct orders',            COUNT(DISTINCT order_id),          15036 FROM fact_order_line
UNION ALL SELECT 'dim_product rows',           COUNT(*),                            240 FROM dim_product
UNION ALL SELECT 'dim_store rows',             COUNT(*),                             16 FROM dim_store
UNION ALL SELECT 'dim_customer IDs',           COUNT(*),                           7150 FROM dim_customer
UNION ALL SELECT 'distinct real customers',    COUNT(DISTINCT master_customer_id), 7020 FROM dim_customer
UNION ALL SELECT 'fact_return rows',           COUNT(*),                           1383 FROM fact_return
UNION ALL SELECT 'fact_target rows',           COUNT(*),                             48 FROM fact_target
UNION ALL SELECT 'dim_date rows',              COUNT(*),                            365 FROM dim_date;

-- 2. Money control totals (tolerance +/- 1 %) -----------------------------------
SELECT ROUND(SUM(net_amount) / 1e5, 2) AS net_sales_lakh_actual, 469.48 AS expected_lakh
FROM fact_order_line
WHERE order_status NOT IN ('Cancelled', 'RTO');

SELECT ROUND(SUM(refund_amount) / 1e5, 2) AS refunds_lakh_actual, 30.15 AS expected_lakh
FROM fact_return;

-- 3. Primary keys are unique (expect 0 rows) -------------------------------------
SELECT order_id, line_no, COUNT(*) FROM fact_order_line GROUP BY order_id, line_no HAVING COUNT(*) > 1;

-- 4. Mandatory columns are filled (expect all zeros) ------------------------------
SELECT
  SUM(order_date IS NULL)   AS null_order_date,
  SUM(store_code IS NULL)   AS null_store,
  SUM(sku IS NULL)          AS null_sku,
  SUM(unit_price IS NULL)   AS null_price,
  SUM(quantity <= 0)        AS non_positive_qty,
  SUM(discount_pct NOT BETWEEN 0 AND 100) AS bad_discount
FROM fact_order_line;

-- 5. Code lists contain only clean values ------------------------------------------
SELECT 'channel' AS col, channel AS value, COUNT(*) AS n FROM fact_order_line GROUP BY channel          -- expect 3
UNION ALL SELECT 'payment_mode', payment_mode, COUNT(*) FROM fact_order_line GROUP BY payment_mode      -- expect 8
UNION ALL SELECT 'order_status', order_status, COUNT(*) FROM fact_order_line GROUP BY order_status      -- expect 6
UNION ALL SELECT 'region', region, COUNT(*) FROM fact_order_line GROUP BY region                        -- expect 4
ORDER BY col, value;

-- 6. Referential integrity (orphans) ---------------------------------------------
SELECT 'order lines -> unknown SKU'      AS check_name, COUNT(*) AS orphan_rows
FROM fact_order_line f LEFT JOIN dim_product p ON p.sku = f.sku WHERE p.sku IS NULL
UNION ALL
SELECT 'order lines -> unknown store', COUNT(*)
FROM fact_order_line f LEFT JOIN dim_store s ON s.store_code = f.store_code WHERE s.store_code IS NULL
UNION ALL
SELECT 'order lines -> unknown customer (not guest)', COUNT(*)
FROM fact_order_line f LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
WHERE f.customer_id IS NOT NULL AND c.customer_id IS NULL
UNION ALL
SELECT 'returns -> unknown order line', COUNT(*)
FROM fact_return r LEFT JOIN fact_order_line f ON f.order_id = r.order_id AND f.sku = r.sku WHERE f.order_id IS NULL;
-- Expect 0 for SKU, store and returns. A small number of unknown customers is real: flag them, explain them.

-- 7. Date sanity --------------------------------------------------------------------
SELECT
  SUM(order_date NOT BETWEEN '2025-04-01' AND '2026-03-31') AS order_outside_fy,
  SUM(delivery_date < order_date)                          AS delivered_before_ordered,
  SUM(order_status = 'Cancelled' AND delivery_date IS NOT NULL) AS cancelled_but_delivered
FROM fact_order_line;

-- 8. Every order line belongs to exactly one region, and the order_id letter agrees
SELECT region, SUBSTRING(order_id, 3, 1) AS id_letter, COUNT(*) FROM fact_order_line GROUP BY region, id_letter;

-- 9. Targets are on the same scale as actuals (target_inr should be close to monthly net sales)
SELECT t.region, t.month_start, t.target_inr,
       ROUND(SUM(f.net_amount), 0) AS gross_net_sales_inr
FROM fact_target t
JOIN fact_order_line f
  ON f.region = t.region
 AND f.order_date >= t.month_start AND f.order_date < t.month_start + INTERVAL 1 MONTH
 AND f.order_status NOT IN ('Cancelled', 'RTO')
GROUP BY t.region, t.month_start, t.target_inr
ORDER BY t.region, t.month_start
LIMIT 8;
