/* ============================================================================
   KartNova Retail Analytics  |  03_validation.sql
   ----------------------------------------------------------------------------
   Run after 02_cleaning.sql:   scripts/run_sql.sh sql/03_validation.sql
   Every check is stored in table dq_validation (actual vs expected + PASS / FAIL / INFO):
     PASS / FAIL  an exact or tolerance-based expectation (control totals, keys, integrity)
     INFO         a count that is expected to be non-zero and is reported, not judged (flagged rows kept on purpose)
   scripts/04_build_validation_report.py turns this table into reports/Data_Validation_Report.xlsx.
   ========================================================================== */

SET NAMES utf8mb4;
USE kartnova;

DROP TABLE IF EXISTS dq_validation;
CREATE TABLE dq_validation (
  check_no       INT AUTO_INCREMENT PRIMARY KEY,
  category       VARCHAR(30)  NOT NULL,
  check_name     VARCHAR(140) NOT NULL,
  actual         DECIMAL(16,2),
  expected       DECIMAL(16,2),            -- NULL = informational
  tolerance_pct  DECIMAL(5,2) NOT NULL DEFAULT 0,
  status         VARCHAR(6)   NOT NULL,
  note           VARCHAR(200)
);

DROP PROCEDURE IF EXISTS sp_check;
DELIMITER $$
CREATE PROCEDURE sp_check(p_cat VARCHAR(30), p_name VARCHAR(140), p_actual DECIMAL(16,2), p_expected DECIMAL(16,2),
                          p_tol DECIMAL(5,2), p_note VARCHAR(200))
BEGIN
  INSERT INTO dq_validation (category, check_name, actual, expected, tolerance_pct, status, note)
  VALUES (p_cat, p_name, p_actual, p_expected, p_tol,
          CASE WHEN p_expected IS NULL THEN 'INFO'
               WHEN ABS(p_actual - p_expected) <= ABS(p_expected) * p_tol / 100 THEN 'PASS' ELSE 'FAIL' END,
          p_note);
END$$
DELIMITER ;

-- 1. Row-count control totals (kit README) -------------------------------------------------------------------
CALL sp_check('1 Control totals', 'fact_order_line rows',          (SELECT COUNT(*) FROM fact_order_line),                24175, 0, 'unique order_id + line_no');
CALL sp_check('1 Control totals', 'distinct orders',               (SELECT COUNT(DISTINCT order_id) FROM fact_order_line), 15036, 0, '');
CALL sp_check('1 Control totals', 'dim_product rows (unique SKUs)',(SELECT COUNT(*) FROM dim_product),                      240, 0, '');
CALL sp_check('1 Control totals', 'dim_store rows (excl. QA test)',(SELECT COUNT(*) FROM dim_store),                         16, 0, '');
CALL sp_check('1 Control totals', 'dim_customer ids (master + delta)', (SELECT COUNT(*) FROM dim_customer),               7150, 0, '');
CALL sp_check('1 Control totals', 'distinct real customers',       (SELECT COUNT(DISTINCT master_customer_id) FROM dim_customer), 7020, 0, 'after linking duplicate registrations');
CALL sp_check('1 Control totals', 'fact_return rows',              (SELECT COUNT(*) FROM fact_return),                    1383, 0, 'after removing duplicates and orphans');
CALL sp_check('1 Control totals', 'fact_target rows',              (SELECT COUNT(*) FROM fact_target),                      48, 0, '4 regions x 12 months');
CALL sp_check('1 Control totals', 'dim_date rows',                 (SELECT COUNT(*) FROM dim_date),                        365, 0, 'FY 2025-26');
CALL sp_check('1 Control totals', 'net sales FY25-26 (lakh), excl. cancelled & RTO, before refunds',
              (SELECT ROUND(SUM(net_amount) / 1e5, 2) FROM fact_order_line WHERE order_status NOT IN ('Cancelled','RTO')), 469.48, 1, 'tolerance +/-1 %');
CALL sp_check('1 Control totals', 'refunds (lakh)',                (SELECT ROUND(SUM(refund_amount) / 1e5, 2) FROM fact_return), 30.15, 1, 'tolerance +/-1 %');

-- 2. Keys are unique ------------------------------------------------------------------------------------------
CALL sp_check('2 Unique keys', 'duplicate customer_id in dim_customer',      (SELECT COUNT(*) - COUNT(DISTINCT customer_id) FROM dim_customer), 0, 0, '');
CALL sp_check('2 Unique keys', 'duplicate (order_id, line_no) in fact_order_line', (SELECT COUNT(*) FROM (SELECT 1 FROM fact_order_line GROUP BY order_id, line_no HAVING COUNT(*) > 1) x), 0, 0, '');
CALL sp_check('2 Unique keys', 'duplicate sku in dim_product',               (SELECT COUNT(*) - COUNT(DISTINCT sku) FROM dim_product), 0, 0, '');
CALL sp_check('2 Unique keys', 'duplicate return_id in fact_return',         (SELECT COUNT(*) - COUNT(DISTINCT return_id) FROM fact_return), 0, 0, '');
CALL sp_check('2 Unique keys', 'duplicate store_code in dim_store',          (SELECT COUNT(*) - COUNT(DISTINCT store_code) FROM dim_store), 0, 0, '');
CALL sp_check('2 Unique keys', 'order_id format KN[NSEW]+9 digits',          (SELECT COUNT(*) FROM fact_order_line WHERE order_id NOT REGEXP '^KN[NSEW][0-9]{9}$'), 0, 0, '');
CALL sp_check('2 Unique keys', 'customer_id format C+5 digits',              (SELECT COUNT(*) FROM dim_customer WHERE customer_id COLLATE utf8mb4_0900_bin NOT REGEXP '^C[0-9]{5}$'), 0, 0, '');
CALL sp_check('2 Unique keys', 'sku format KN-XX-0000',                      (SELECT COUNT(*) FROM dim_product WHERE sku COLLATE utf8mb4_0900_bin NOT REGEXP '^KN-[A-Z]{2}-[0-9]{4}$'), 0, 0, '');
CALL sp_check('2 Unique keys', 'master_customer_id points at an existing customer', (SELECT COUNT(*) FROM dim_customer c LEFT JOIN dim_customer m ON m.customer_id = c.master_customer_id WHERE m.customer_id IS NULL), 0, 0, '');

-- 3. Mandatory fields are filled -----------------------------------------------------------------------------------
CALL sp_check('3 Null key fields', 'fact_order_line: NULL order_date / store / sku / price / status',
              (SELECT SUM(order_date IS NULL) + SUM(store_code IS NULL) + SUM(sku IS NULL) + SUM(unit_price IS NULL) + SUM(order_status IS NULL) FROM fact_order_line), 0, 0, '');
CALL sp_check('3 Null key fields', 'dim_customer: NULL customer_id / full_name / signup_date / region',
              (SELECT SUM(customer_id IS NULL) + SUM(full_name IS NULL) + SUM(signup_date IS NULL) + SUM(region IS NULL) FROM dim_customer), 0, 0, '');
CALL sp_check('3 Null key fields', 'dim_product: NULL name / category / sub_category / mrp',
              (SELECT SUM(product_name IS NULL) + SUM(category IS NULL) + SUM(sub_category IS NULL) + SUM(mrp IS NULL) FROM dim_product), 0, 0, '');
CALL sp_check('3 Null key fields', 'fact_return: NULL order_id / sku / reason / return_date',
              (SELECT SUM(order_id IS NULL) + SUM(sku IS NULL) + SUM(return_reason IS NULL) + SUM(return_date IS NULL) FROM fact_return), 0, 0, '');
CALL sp_check('3 Null key fields', 'blank-string key values in fact_order_line',
              (SELECT SUM(TRIM(order_id) = '') + SUM(TRIM(sku) = '') + SUM(TRIM(store_code) = '') FROM fact_order_line), 0, 0, '');
CALL sp_check('3 Null key fields', 'guest checkout lines (customer_id NULL) - legitimate', (SELECT COUNT(*) FROM fact_order_line WHERE customer_id IS NULL), NULL, 0, 'kept as NULL = guest');

-- 4. Missing categories --------------------------------------------------------------------------------------------------
CALL sp_check('4 Categories', 'products with missing / blank category',        (SELECT COUNT(*) FROM dim_product WHERE category IS NULL OR TRIM(category) = ''), 0, 0, '');
CALL sp_check('4 Categories', 'distinct categories',                           (SELECT COUNT(DISTINCT category) FROM dim_product), 8, 0, '');
CALL sp_check('4 Categories', 'distinct sub-categories',                       (SELECT COUNT(DISTINCT sub_category) FROM dim_product), 40, 0, '');
CALL sp_check('4 Categories', 'order lines whose SKU has no category',         (SELECT COUNT(*) FROM fact_order_line f LEFT JOIN dim_product p ON p.sku = f.sku WHERE p.category IS NULL), 0, 0, '');

-- 5. Code lists contain only clean values ---------------------------------------------------------------------------------
CALL sp_check('5 Code lists', 'distinct channel',        (SELECT COUNT(DISTINCT channel) FROM fact_order_line), 3, 0, 'Website / App / Store');
CALL sp_check('5 Code lists', 'distinct payment_mode',   (SELECT COUNT(DISTINCT payment_mode) FROM fact_order_line), 8, 0, '');
CALL sp_check('5 Code lists', 'distinct order_status',   (SELECT COUNT(DISTINCT order_status) FROM fact_order_line), 6, 0, '');
CALL sp_check('5 Code lists', 'distinct region',         (SELECT COUNT(DISTINCT region) FROM fact_order_line), 4, 0, '');
CALL sp_check('5 Code lists', 'distinct return_reason',  (SELECT COUNT(DISTINCT return_reason) FROM fact_return), 6, 0, '');
CALL sp_check('5 Code lists', 'distinct gender / tier values outside the standard lists',
              (SELECT COUNT(*) FROM dim_customer WHERE gender NOT IN ('Male','Female','Other','Unknown') OR loyalty_tier NOT IN ('Platinum','Gold','Silver','None')), 0, 0, '');
CALL sp_check('5 Code lists', 'cities not in the 23 canonical cities',
              (SELECT COUNT(*) FROM dim_customer WHERE city NOT IN (SELECT DISTINCT city FROM map_city_alias WHERE alias = city)), 0, 0, '');

-- 6. Orphan records (referential integrity) -----------------------------------------------------------------------------------
CALL sp_check('6 Orphans', 'order lines -> unknown SKU',     (SELECT COUNT(*) FROM fact_order_line f LEFT JOIN dim_product p ON p.sku = f.sku WHERE p.sku IS NULL), 0, 0, '');
CALL sp_check('6 Orphans', 'order lines -> unknown store',   (SELECT COUNT(*) FROM fact_order_line f LEFT JOIN dim_store s ON s.store_code = f.store_code WHERE s.store_code IS NULL), 0, 0, '');
CALL sp_check('6 Orphans', 'returns -> unknown order line',  (SELECT COUNT(*) FROM fact_return r LEFT JOIN fact_order_line f ON f.order_id = r.order_id AND f.line_no = r.line_no AND f.sku = r.sku WHERE f.order_id IS NULL), 0, 0, '');
CALL sp_check('6 Orphans', 'order lines -> customer in no CRM file (non-guest)',
              (SELECT COUNT(*) FROM fact_order_line f LEFT JOIN dim_customer c ON c.customer_id = f.customer_id WHERE f.customer_id IS NOT NULL AND c.customer_id IS NULL), NULL, 0,
              'real sales kept and flagged ORPHAN_CUSTOMER - explained by customers who never appear in the CRM export');
CALL sp_check('6 Orphans', 'orphan customer lines NOT flagged',
              (SELECT COUNT(*) FROM fact_order_line f LEFT JOIN dim_customer c ON c.customer_id = f.customer_id WHERE f.customer_id IS NOT NULL AND c.customer_id IS NULL AND (f.dq_flag IS NULL OR f.dq_flag NOT LIKE '%ORPHAN_CUSTOMER%')), 0, 0, '');
CALL sp_check('6 Orphans', 'distinct orphan customer ids',
              (SELECT COUNT(DISTINCT f.customer_id) FROM fact_order_line f LEFT JOIN dim_customer c ON c.customer_id = f.customer_id WHERE f.customer_id IS NOT NULL AND c.customer_id IS NULL), NULL, 0, '');
CALL sp_check('6 Orphans', 'fact_target region not in dim_store', (SELECT COUNT(*) FROM fact_target t WHERE t.region NOT IN (SELECT region FROM dim_store)), 0, 0, '');

-- 7. Duplicate transactions ----------------------------------------------------------------------------------------------------------
CALL sp_check('7 Duplicates', 'fully identical lines under different line_no (same order, sku, qty, price, date)',
              (SELECT COUNT(*) FROM (SELECT 1 FROM fact_order_line GROUP BY order_id, sku, quantity, unit_price, order_date, discount_pct HAVING COUNT(*) > 1) x), NULL, 0,
              'same SKU on two lines of one order is real (about 100 orders) - reported, not removed');
CALL sp_check('7 Duplicates', 'orders where the same SKU appears on two lines', (SELECT COUNT(*) FROM (SELECT 1 FROM fact_order_line GROUP BY order_id, sku HAVING COUNT(*) > 1) x), NULL, 0, 'why returns need ROW_NUMBER()');
CALL sp_check('7 Duplicates', 'order spread over two regions / customers / dates (should be none)',
              (SELECT COUNT(*) FROM (SELECT 1 FROM fact_order_line GROUP BY order_id HAVING COUNT(DISTINCT region) > 1 OR COUNT(DISTINCT order_date) > 1 OR COUNT(DISTINCT customer_id) > 1) x), 0, 0, '');
CALL sp_check('7 Duplicates', 'duplicate e-mail among DIFFERENT real people (should be none)',
              (SELECT COUNT(*) FROM (SELECT email FROM dim_customer WHERE email IS NOT NULL GROUP BY email HAVING COUNT(DISTINCT master_customer_id) > 1) x), 0, 0, '');
CALL sp_check('7 Duplicates', 'duplicate registrations merged (ids pointing at another master id)', (SELECT COUNT(*) FROM dim_customer WHERE master_customer_id <> customer_id), 130, 0, '');

-- 8. Dates ------------------------------------------------------------------------------------------------------------------------------------------
CALL sp_check('8 Dates', 'order_date outside FY 2025-26',    (SELECT COUNT(*) FROM fact_order_line WHERE order_date NOT BETWEEN '2025-04-01' AND '2026-03-31'), 0, 0, '');
CALL sp_check('8 Dates', 'future dates (after 2026-03-31): order / delivery / return / signup',
              (SELECT (SELECT COUNT(*) FROM fact_order_line WHERE order_date > '2026-03-31' OR delivery_date > '2026-03-31')
                    + (SELECT COUNT(*) FROM fact_return WHERE return_date > '2026-03-31')
                    + (SELECT COUNT(*) FROM dim_customer WHERE signup_date > '2026-03-31' OR dob > '2026-03-31')), 0, 0, '');
CALL sp_check('8 Dates', 'order_date month disagrees with the month in the order id',
              (SELECT COUNT(*) FROM fact_order_line WHERE DATE_FORMAT(order_date, '%y%m') <> SUBSTRING(order_id, 4, 4)), 0, 0, 'proves the US-date fix for store W-PUN-02');
CALL sp_check('8 Dates', 'order dates missing from dim_date', (SELECT COUNT(*) FROM fact_order_line f LEFT JOIN dim_date d ON d.date_key = f.order_date WHERE d.date_key IS NULL), 0, 0, '');
CALL sp_check('8 Dates', 'delivery before order (kept, flagged)',   (SELECT COUNT(*) FROM fact_order_line WHERE delivery_date < order_date), NULL, 0, 'genuine in the source data (1-5 days earlier); flagged DELIVERY_BEFORE_ORDER');
CALL sp_check('8 Dates', '...of which flagged',                     (SELECT COUNT(*) FROM fact_order_line WHERE delivery_date < order_date AND dq_flag LIKE '%DELIVERY_BEFORE_ORDER%'), (SELECT COUNT(*) FROM fact_order_line WHERE delivery_date < order_date), 0, 'every one is flagged');
CALL sp_check('8 Dates', 'cancelled lines that carry a delivery date (kept, flagged)', (SELECT COUNT(*) FROM fact_order_line WHERE order_status = 'Cancelled' AND delivery_date IS NOT NULL), NULL, 0, 'flagged CANCELLED_WITH_DELIVERY');
CALL sp_check('8 Dates', 'return before order (kept, flagged)',     (SELECT COUNT(*) FROM fact_return r JOIN fact_order_line f ON f.order_id = r.order_id AND f.line_no = r.line_no WHERE r.return_date < f.order_date), NULL, 0, 'flagged RETURN_BEFORE_ORDER');
CALL sp_check('8 Dates', 'customers with a future / implausible date of birth', (SELECT COUNT(*) FROM dim_customer WHERE dob > '2026-03-31' OR dob < '1925-01-01'), 0, 0, '');

-- 9. Negative / impossible amounts --------------------------------------------------------------------------------------------------------------------
CALL sp_check('9 Amounts', 'negative or zero quantity',           (SELECT COUNT(*) FROM fact_order_line WHERE quantity <= 0), 0, 0, '');
CALL sp_check('9 Amounts', 'negative or zero unit_price',         (SELECT COUNT(*) FROM fact_order_line WHERE unit_price <= 0), 0, 0, '');
CALL sp_check('9 Amounts', 'negative sales (net_amount < 0)',     (SELECT COUNT(*) FROM fact_order_line WHERE net_amount < 0 OR gross_amount < 0), 0, 0, '');
CALL sp_check('9 Amounts', 'discount outside 0-100',              (SELECT COUNT(*) FROM fact_order_line WHERE discount_pct NOT BETWEEN 0 AND 100), 0, 0, '');
CALL sp_check('9 Amounts', 'negative refund',                     (SELECT COUNT(*) FROM fact_return WHERE refund_amount < 0), 0, 0, '');
CALL sp_check('9 Amounts', 'net_amount arithmetic: |qty*price*(1-disc) - net| > 0.01',
              (SELECT COUNT(*) FROM fact_order_line WHERE ABS(quantity * unit_price * (1 - discount_pct / 100) - net_amount) > 0.01), 0, 0, '');
CALL sp_check('9 Amounts', 'shipping fee on a line other than the first of its order', (SELECT COUNT(*) FROM fact_order_line f JOIN (SELECT order_id, MIN(line_no) l1 FROM fact_order_line GROUP BY order_id) o ON o.order_id = f.order_id WHERE f.line_no > o.l1 AND f.shipping_fee > 0), 0, 0, '');
CALL sp_check('9 Amounts', 'refund greater than the order line net amount (kept, flagged)', (SELECT COUNT(*) FROM fact_return WHERE dq_flag LIKE '%REFUND_GT_NET%'), NULL, 0, 'flagged REFUND_GT_NET');
CALL sp_check('9 Amounts', 'SKUs with no cost price (margin excluded)', (SELECT COUNT(*) FROM dim_product WHERE cost_price IS NULL), 3, 0, 'documented: affects margin for these SKUs');
CALL sp_check('9 Amounts', 'order lines of SKUs with no cost price',    (SELECT COUNT(*) FROM fact_order_line WHERE cost_amount IS NULL), NULL, 0, 'excluded from profit-margin KPIs');

-- 10. Region consistency and targets ---------------------------------------------------------------------------------------------------------------------
CALL sp_check('10 Consistency', 'order-id region letter disagrees with the region column', (SELECT COUNT(*) FROM fact_order_line WHERE SUBSTRING(order_id, 3, 1) <> LEFT(region, 1)), 0, 0, '');
CALL sp_check('10 Consistency', 'store region disagrees with the order region (online FCs included)',
              (SELECT COUNT(*) FROM fact_order_line f JOIN dim_store s ON s.store_code = f.store_code WHERE s.region <> f.region), 0, 0, '');
CALL sp_check('10 Consistency', 'FY target total (lakh) = sum of the four region totals', (SELECT ROUND(SUM(target_lakh), 2) FROM fact_target), 442.20, 0, '123.66 + 137.13 + 56.33 + 125.08');
CALL sp_check('10 Consistency', 'target_inr = target_lakh x 100,000', (SELECT COUNT(*) FROM fact_target WHERE target_inr <> target_lakh * 100000), 0, 0, '');

-- ------------------------------------------------------------------------------------------------------------------------------------------------------------
SELECT status, COUNT(*) AS checks FROM dq_validation GROUP BY status ORDER BY status;
SELECT check_no, category, check_name, actual, expected, status FROM dq_validation WHERE status = 'FAIL';   -- expect no rows
SELECT check_no, category, check_name, actual, expected, tolerance_pct, status, note FROM dq_validation ORDER BY check_no;
