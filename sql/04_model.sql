/* ============================================================================
   KartNova Retail Analytics  |  04_model.sql
   ----------------------------------------------------------------------------
   Analytics layer (star schema) built from the clean tables. Run after 02/03:
        scripts/run_sql.sh sql/04_model.sql
   Tables:  DimCustomer  DimProduct  DimDate  DimStore  FactSales  FactReturn  FactTarget
   Rules:   * FactSales has exactly one row per order line (24,175) - never more.
            * Every FactSales row has a customer: a real id, 'GUEST' (checkout without an account)
              or 'UNKNOWN' (id exists in no CRM file) -> no missing relationships.
            * is_revenue = 1 when order_status is not Cancelled / RTO (the kit's definition of net sales).
            * Refunds are attached to the ONE order line each return was matched to (no inflation).
            * gross_profit = net_amount - cost_amount; NULL for the 3 SKUs without a cost price.
   ========================================================================== */
SET NAMES utf8mb4;
USE kartnova;

DROP TABLE IF EXISTS FactSales, FactReturn, FactTarget, DimCustomer, DimProduct, DimDate, DimStore, model_checks;

CREATE TABLE DimDate AS
SELECT date_key, year, month, month_name, month_start, DATE_FORMAT(date_key, '%Y-%m') AS year_month_label,
       fiscal_year, fiscal_quarter, fiscal_month, week_day, is_weekend
FROM dim_date;
ALTER TABLE DimDate ADD PRIMARY KEY (date_key);

CREATE TABLE DimStore AS SELECT * FROM dim_store;
ALTER TABLE DimStore ADD PRIMARY KEY (store_code);

CREATE TABLE DimProduct AS
SELECT sku, product_name, category, sub_category, brand, mrp, cost_price,
       ROUND(100 * (mrp - cost_price) / mrp, 2) AS list_margin_pct, launch_date, status, last_updated, dq_flag
FROM dim_product;
ALTER TABLE DimProduct ADD PRIMARY KEY (sku);

CREATE TABLE DimCustomer (
  customer_key        VARCHAR(8) PRIMARY KEY,      -- = customer_id for real customers; 'GUEST' / 'UNKNOWN' for the two special members
  full_name           VARCHAR(80),
  gender              VARCHAR(10),
  dob                 DATE,
  age_band            VARCHAR(8),
  email               VARCHAR(100),
  mobile              CHAR(10),
  city                VARCHAR(40),
  state               VARCHAR(40),
  region              VARCHAR(10),
  signup_date         DATE,
  loyalty_tier        VARCHAR(10),
  marketing_opt_in    TINYINT(1),
  master_customer_id  VARCHAR(8),                  -- the real person (duplicate registrations share one)
  is_duplicate_id     TINYINT(1),
  source              VARCHAR(6),
  dq_flag             VARCHAR(100)
);
INSERT INTO DimCustomer
SELECT customer_id, full_name, gender, dob,
       CASE WHEN dob IS NULL THEN 'Unknown'
            WHEN TIMESTAMPDIFF(YEAR, dob, '2026-03-31') < 25 THEN '<25'
            WHEN TIMESTAMPDIFF(YEAR, dob, '2026-03-31') < 35 THEN '25-34'
            WHEN TIMESTAMPDIFF(YEAR, dob, '2026-03-31') < 45 THEN '35-44'
            WHEN TIMESTAMPDIFF(YEAR, dob, '2026-03-31') < 55 THEN '45-54' ELSE '55+' END,
       email, mobile, city, state, region, signup_date, loyalty_tier, marketing_opt_in,
       master_customer_id, master_customer_id <> customer_id, source, dq_flag
FROM dim_customer;
INSERT INTO DimCustomer (customer_key, full_name, gender, age_band, city, state, region, loyalty_tier, master_customer_id, is_duplicate_id, source, dq_flag) VALUES
 ('GUEST',   'Guest checkout',                'Unknown', 'Unknown', 'Unknown', 'Unknown', 'Unknown', 'None', 'GUEST',   0, 'model', 'SPECIAL_MEMBER'),
 ('UNKNOWN', 'Unknown customer (not in CRM)', 'Unknown', 'Unknown', 'Unknown', 'Unknown', 'Unknown', 'None', 'UNKNOWN', 0, 'model', 'SPECIAL_MEMBER');

CREATE TABLE FactSales (
  order_id        VARCHAR(15) NOT NULL,
  line_no         TINYINT     NOT NULL,
  date_key        DATE        NOT NULL,
  customer_key    VARCHAR(8)  NOT NULL,
  master_customer_id VARCHAR(8) NOT NULL,
  store_code      VARCHAR(10) NOT NULL,
  region          VARCHAR(10) NOT NULL,
  channel         VARCHAR(10) NOT NULL,
  sku             VARCHAR(10) NOT NULL,
  quantity        INT         NOT NULL,
  unit_price      DECIMAL(10,2) NOT NULL,
  discount_pct    DECIMAL(5,2)  NOT NULL,
  gross_amount    DECIMAL(12,2) NOT NULL,
  net_amount      DECIMAL(12,2) NOT NULL,
  cost_amount     DECIMAL(12,2),
  gross_profit    DECIMAL(12,2),
  shipping_fee    DECIMAL(8,2)  NOT NULL,
  payment_mode    VARCHAR(15) NOT NULL,
  order_status    VARCHAR(10) NOT NULL,
  is_revenue      TINYINT(1)  NOT NULL,
  net_revenue     DECIMAL(12,2) NOT NULL,          -- net_amount when is_revenue = 1 else 0 (safe to SUM)
  profit_revenue  DECIMAL(12,2),                   -- gross_profit on revenue lines with a known cost, else NULL
  delivery_date   DATE,
  delivery_days   INT,
  return_id       VARCHAR(8),
  refund_amount   DECIMAL(10,2) NOT NULL DEFAULT 0,
  dq_flag         VARCHAR(200),
  PRIMARY KEY (order_id, line_no),
  KEY (date_key), KEY (customer_key), KEY (sku), KEY (store_code)
);
INSERT INTO FactSales
SELECT f.order_id, f.line_no, f.order_date,
       CASE WHEN f.customer_id IS NULL THEN 'GUEST' WHEN c.customer_id IS NULL THEN 'UNKNOWN' ELSE f.customer_id END,
       CASE WHEN f.customer_id IS NULL THEN 'GUEST' WHEN c.customer_id IS NULL THEN 'UNKNOWN' ELSE c.master_customer_id END,
       f.store_code, f.region, f.channel, f.sku, f.quantity, f.unit_price, f.discount_pct, f.gross_amount, f.net_amount, f.cost_amount,
       f.net_amount - f.cost_amount, f.shipping_fee, f.payment_mode, f.order_status,
       f.order_status NOT IN ('Cancelled', 'RTO'),
       IF(f.order_status NOT IN ('Cancelled', 'RTO'), f.net_amount, 0),
       IF(f.order_status NOT IN ('Cancelled', 'RTO') AND f.cost_amount IS NOT NULL, f.net_amount - f.cost_amount, NULL),
       f.delivery_date, DATEDIFF(f.delivery_date, f.order_date),
       r.return_id, COALESCE(r.refund_amount, 0), f.dq_flag
FROM fact_order_line f
LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
LEFT JOIN fact_return  r ON r.order_id = f.order_id AND r.line_no = f.line_no;

CREATE TABLE FactReturn AS SELECT * FROM fact_return;
ALTER TABLE FactReturn ADD PRIMARY KEY (return_id);
CREATE TABLE FactTarget AS SELECT * FROM fact_target;
ALTER TABLE FactTarget ADD PRIMARY KEY (region, month_start);

-- ---------------------------------------------------------------------------------------------------- join validation
CREATE TABLE model_checks (check_no INT AUTO_INCREMENT PRIMARY KEY, check_name VARCHAR(140), actual DECIMAL(16,2), expected DECIMAL(16,2), status VARCHAR(6));
INSERT INTO model_checks (check_name, actual, expected, status)
SELECT check_name, actual, expected, IF(ABS(actual - expected) < 0.005, 'PASS', 'FAIL') FROM (
  SELECT 'FactSales rows = fact_order_line rows (no inflation / loss)' AS check_name, (SELECT COUNT(*) FROM FactSales) AS actual, (SELECT COUNT(*) FROM fact_order_line) AS expected
  UNION ALL SELECT 'FactSales distinct (order_id, line_no) = rows', (SELECT COUNT(*) FROM (SELECT 1 FROM FactSales GROUP BY order_id, line_no) x), (SELECT COUNT(*) FROM FactSales)
  UNION ALL SELECT 'FactSales net_amount total = fact_order_line total', (SELECT SUM(net_amount) FROM FactSales), (SELECT SUM(net_amount) FROM fact_order_line)
  UNION ALL SELECT 'FactSales net_revenue (lakh) = control net sales (lakh)', (SELECT ROUND(SUM(net_revenue) / 1e5, 2) FROM FactSales), (SELECT ROUND(SUM(net_amount) / 1e5, 2) FROM fact_order_line WHERE order_status NOT IN ('Cancelled','RTO'))
  UNION ALL SELECT 'FactSales refunds total = FactReturn refunds total (no double count)', (SELECT SUM(refund_amount) FROM FactSales), (SELECT SUM(refund_amount) FROM FactReturn)
  UNION ALL SELECT 'FactSales rows with return_id = FactReturn rows', (SELECT COUNT(return_id) FROM FactSales), (SELECT COUNT(*) FROM FactReturn)
  UNION ALL SELECT 'DimCustomer rows = 7,150 customers + GUEST + UNKNOWN', (SELECT COUNT(*) FROM DimCustomer), 7152
  UNION ALL SELECT 'DimCustomer distinct real people (excl. GUEST / UNKNOWN)', (SELECT COUNT(DISTINCT master_customer_id) FROM DimCustomer WHERE customer_key NOT IN ('GUEST','UNKNOWN')), 7020
  UNION ALL SELECT 'DimProduct rows', (SELECT COUNT(*) FROM DimProduct), 240
  UNION ALL SELECT 'DimDate rows', (SELECT COUNT(*) FROM DimDate), 365
  UNION ALL SELECT 'FactSales -> DimCustomer missing relationships', (SELECT COUNT(*) FROM FactSales f LEFT JOIN DimCustomer d ON d.customer_key = f.customer_key WHERE d.customer_key IS NULL), 0
  UNION ALL SELECT 'FactSales -> DimProduct missing relationships',  (SELECT COUNT(*) FROM FactSales f LEFT JOIN DimProduct d ON d.sku = f.sku WHERE d.sku IS NULL), 0
  UNION ALL SELECT 'FactSales -> DimDate missing relationships',     (SELECT COUNT(*) FROM FactSales f LEFT JOIN DimDate d ON d.date_key = f.date_key WHERE d.date_key IS NULL), 0
  UNION ALL SELECT 'FactSales -> DimStore missing relationships',    (SELECT COUNT(*) FROM FactSales f LEFT JOIN DimStore d ON d.store_code = f.store_code WHERE d.store_code IS NULL), 0
  UNION ALL SELECT 'FactReturn -> FactSales missing relationships',  (SELECT COUNT(*) FROM FactReturn r LEFT JOIN FactSales f ON f.order_id = r.order_id AND f.line_no = r.line_no WHERE f.order_id IS NULL), 0
  UNION ALL SELECT 'Join FactSales x DimCustomer x DimProduct x DimDate x DimStore keeps row count', (SELECT COUNT(*) FROM FactSales f JOIN DimCustomer c ON c.customer_key = f.customer_key JOIN DimProduct p ON p.sku = f.sku JOIN DimDate d ON d.date_key = f.date_key JOIN DimStore s ON s.store_code = f.store_code), (SELECT COUNT(*) FROM FactSales)
  UNION ALL SELECT 'Duplicate keys in DimCustomer / DimProduct / DimDate', (SELECT (SELECT COUNT(*) - COUNT(DISTINCT customer_key) FROM DimCustomer) + (SELECT COUNT(*) - COUNT(DISTINCT sku) FROM DimProduct) + (SELECT COUNT(*) - COUNT(DISTINCT date_key) FROM DimDate)), 0
) t;

SELECT check_no, check_name, actual, expected, status FROM model_checks;
SELECT customer_key, COUNT(*) AS n_lines FROM FactSales WHERE customer_key IN ('GUEST','UNKNOWN') GROUP BY customer_key;
