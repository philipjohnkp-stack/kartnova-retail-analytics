/* ============================================================================
   KartNova Retail Analytics  |  02_cleaning.sql
   ----------------------------------------------------------------------------
   Builds the CLEAN star schema from the staging tables (stg_*), which are never modified.
   Re-run the whole script top-to-bottom to rebuild every clean table.
   Run with:  scripts/run_sql.sh sql/02_cleaning.sql

     Section A  helper functions fn_parse_date, fn_num, fn_proper
     Section B  clean tables (target schema) + dq_rule_log
     Section C  map_city_alias, map_state + dim_store
     Section D  dim_date
     Section E  dim_product (+ product_price_history)
     Section F  dim_customer (+ duplicate-registration linking)
     Section G  fact_order_line  (G1-G8, one cleaning rule per step)
     Section H  fact_return
     Section I  fact_target (unpivot)
     Section J  dq_rule_log: rows affected per rule (feeds docs/03_Data_Cleaning_Log.md)

   Every rule cites its issue id (-- DQ-nn) from docs/Data_Quality_Issues.xlsx.
   Tip: the default collation is case-INsensitive, so SELECT DISTINCT hides 'CHENNAI' vs 'Chennai'.
   To see every raw variant use:  SELECT DISTINCT city COLLATE utf8mb4_bin FROM stg_customers_master;
   ========================================================================== */

SET NAMES utf8mb4;
USE kartnova;

/* ---------------------------------------------------------------------------
   A. HELPER FUNCTIONS
   If CREATE FUNCTION fails with error 1418, run once as admin:
        SET GLOBAL log_bin_trust_function_creators = 1;
   --------------------------------------------------------------------------- */

/* fn_parse_date(text, us_format): recognises every date layout found in the raw files and returns a DATE.
   p_us_format = TRUE -> treat nn/nn/nnnn as MM/DD/YYYY (only store W-PUN-02, files Aug-25..Jan-26: DQ-14). */
DROP FUNCTION IF EXISTS fn_parse_date;
DELIMITER $$
CREATE FUNCTION fn_parse_date(p_txt VARCHAR(30), p_us_format BOOLEAN)
RETURNS DATE
DETERMINISTIC NO SQL
BEGIN
  DECLARE t VARCHAR(30) DEFAULT TRIM(p_txt);
  IF t IS NULL OR t = '' THEN RETURN NULL; END IF;
  IF t REGEXP '^[0-9]{5}$' THEN                                   -- Excel serial number, e.g. 45762
    RETURN DATE_ADD('1899-12-30', INTERVAL CAST(t AS UNSIGNED) DAY);
  END IF;
  IF t REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN STR_TO_DATE(t, '%Y-%m-%d'); END IF;   -- 2025-10-31
  IF t REGEXP '^[0-9]{2}-[A-Za-z]{3}-[0-9]{4}$' THEN RETURN STR_TO_DATE(t, '%d-%b-%Y'); END IF; -- 31-Oct-2025
  IF t REGEXP '^[0-9]{2}-[A-Za-z]{3}-[0-9]{2}$' THEN RETURN STR_TO_DATE(t, '%d-%b-%y'); END IF; -- 31-Oct-25
  IF t REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{2}$' THEN RETURN STR_TO_DATE(t, '%d/%m/%y'); END IF;     -- 31/10/25  (watch the century!)
  IF t REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$' THEN RETURN STR_TO_DATE(t, '%d-%m-%Y'); END IF;     -- 31-10-2025
  IF t REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$' THEN                                               -- 31/10/2025 or 10/31/2025
    RETURN IF(p_us_format, STR_TO_DATE(t, '%m/%d/%Y'), STR_TO_DATE(t, '%d/%m/%Y'));
  END IF;
  RETURN NULL;                                                     -- unknown layout: investigate!
END$$
DELIMITER ;

/* fn_num: text -> DECIMAL.  Handles '₹1,299', 'Rs. 1299', '1,299.00', '10%', '2 pcs'; returns NULL when there is no
   number ('Free', blank).  Careful: stripping every non-digit from 'Rs. 1299' would leave '.1299', so 'Rs.' is removed as a unit first. */
DROP FUNCTION IF EXISTS fn_num;
DELIMITER $$
CREATE FUNCTION fn_num(p_txt VARCHAR(60))
RETURNS DECIMAL(14,2)
DETERMINISTIC NO SQL
BEGIN
  DECLARE t VARCHAR(60) DEFAULT REGEXP_REPLACE(IFNULL(p_txt, ''), 'rs\\.?|₹|,|%|pcs|[[:space:]]', '', 1, 0, 'i');
  IF t REGEXP '^-?[0-9]+(\\.[0-9]+)?$' THEN RETURN CAST(t AS DECIMAL(14,2)); END IF;
  RETURN NULL;
END$$
DELIMITER ;

/* fn_proper: 'SUNIL kUMAR' -> 'Sunil Kumar' (also capitalises after - . and apostrophe) */
DROP FUNCTION IF EXISTS fn_proper;
DELIMITER $$
CREATE FUNCTION fn_proper(p VARCHAR(120))
RETURNS VARCHAR(120)
DETERMINISTIC NO SQL
BEGIN
  DECLARE i INT DEFAULT 1;
  DECLARE res VARCHAR(120) DEFAULT '';
  DECLARE ch VARCHAR(1);
  DECLARE prev VARCHAR(1) DEFAULT ' ';
  WHILE i <= CHAR_LENGTH(p) DO
    SET ch = SUBSTRING(p, i, 1);
    SET res = CONCAT(res, IF(prev IN (' ', '-', '.', CHAR(39)), UPPER(ch), LOWER(ch)));
    SET prev = ch;
    SET i = i + 1;
  END WHILE;
  RETURN res;
END$$
DELIMITER ;

-- Quick self-tests
SELECT fn_parse_date('45961', FALSE) AS serial, fn_parse_date('2025-10-31', FALSE) AS iso,           -- every cell = 2025-10-31
       fn_parse_date('31-Oct-25', FALSE) AS dmon, fn_parse_date('31-10-2025', FALSE) AS dmy_dash,
       fn_parse_date('31/10/2025', FALSE) AS dmy, fn_parse_date('10/31/2025', TRUE) AS us;
SELECT fn_num('₹1,299') AS inr_comma, fn_num('Rs. 1299') AS rs_dot, fn_num('1,299.00') AS commas, fn_num('10%') AS pct,
       fn_num('2 pcs') AS pcs, fn_num('Free') AS free_is_null, fn_proper('SUNIL kUMAR') AS proper;      -- 1299 1299 1299 10 2 NULL Sunil Kumar

/* ---------------------------------------------------------------------------
   B. CLEAN TABLES (target schema). No foreign keys yet: orphans are FOUND first
      (03_validation.sql) and then flagged, never silently deleted.
   --------------------------------------------------------------------------- */
DROP TABLE IF EXISTS fact_target, fact_return, fact_order_line, dim_customer, dim_product, dim_store, dim_date,
                     map_city_alias, map_state, product_price_history, wrk_orders, wrk_cust_link, dq_rule_log;

-- one row per cleaning rule with the number of rows it touched (filled in Section J)
CREATE TABLE dq_rule_log (
  rule_seq       INT AUTO_INCREMENT PRIMARY KEY,
  dq_id          VARCHAR(8)   NOT NULL,
  clean_table    VARCHAR(30)  NOT NULL,
  rule           VARCHAR(250) NOT NULL,
  rows_affected  INT          NOT NULL
);

CREATE TABLE map_city_alias (
  alias   VARCHAR(40) PRIMARY KEY,     -- any spelling seen in the raw data (compared case-insensitively)
  city    VARCHAR(40) NOT NULL,        -- canonical city name
  region  VARCHAR(10) NOT NULL         -- sales region of that city
);

CREATE TABLE map_state (
  alias  VARCHAR(30) PRIMARY KEY,      -- full name or 2-letter code, any case
  state  VARCHAR(40) NOT NULL
);

CREATE TABLE dim_store (
  store_code  VARCHAR(10) PRIMARY KEY,
  store_name  VARCHAR(60) NOT NULL,
  city        VARCHAR(40) NOT NULL,
  state       VARCHAR(40) NOT NULL,
  region      VARCHAR(10) NOT NULL,
  store_type  VARCHAR(12) NOT NULL,
  opened_on   DATE
);

CREATE TABLE dim_date (
  date_key        DATE PRIMARY KEY,
  year            SMALLINT NOT NULL,
  month           TINYINT NOT NULL,
  month_name      CHAR(3) NOT NULL,
  month_start     DATE NOT NULL,
  fiscal_year     CHAR(7) NOT NULL,
  fiscal_quarter  CHAR(2) NOT NULL,
  fiscal_month    TINYINT NOT NULL,       -- April = 1 ... March = 12
  week_day        CHAR(3) NOT NULL,
  is_weekend      TINYINT(1) NOT NULL
);

CREATE TABLE dim_product (
  sku           VARCHAR(10) PRIMARY KEY,
  product_name  VARCHAR(80) NOT NULL,
  category      VARCHAR(30) NOT NULL,
  sub_category  VARCHAR(30) NOT NULL,
  brand         VARCHAR(30),
  mrp           DECIMAL(10,2),
  cost_price    DECIMAL(10,2),
  launch_date   DATE,
  status        VARCHAR(12),
  last_updated  DATE,
  dq_flag       VARCHAR(100)
);

-- every catalogue row incl. superseded prices; used to price-fill order lines whose unit_price is blank
CREATE TABLE product_price_history (
  sku         VARCHAR(10) NOT NULL,
  valid_from  DATE        NOT NULL,       -- the catalogue row's last_updated
  mrp         DECIMAL(10,2),
  cost_price  DECIMAL(10,2),
  PRIMARY KEY (sku, valid_from)
);

CREATE TABLE dim_customer (
  customer_id         VARCHAR(6) PRIMARY KEY,
  full_name           VARCHAR(80),
  gender              VARCHAR(10),
  dob                 DATE,
  email               VARCHAR(100),
  mobile              CHAR(10),
  city                VARCHAR(40),
  state               VARCHAR(40),
  region              VARCHAR(10),
  signup_date         DATE,
  loyalty_tier        VARCHAR(10),
  marketing_opt_in    TINYINT(1),
  master_customer_id  VARCHAR(6),      -- same as customer_id, or the surviving ID for a duplicate registration
  source              VARCHAR(6),      -- 'master' or 'delta'
  dq_flag             VARCHAR(100)
);

CREATE TABLE fact_order_line (
  order_id       VARCHAR(15) NOT NULL,
  line_no        TINYINT NOT NULL,
  order_date     DATE NOT NULL,
  customer_id    VARCHAR(6) NULL,        -- NULL = guest checkout
  store_code     VARCHAR(10) NOT NULL,
  region         VARCHAR(10) NOT NULL,
  channel        VARCHAR(10) NOT NULL,
  sku            VARCHAR(10) NOT NULL,
  quantity       INT NOT NULL,
  unit_price     DECIMAL(10,2) NOT NULL,
  discount_pct   DECIMAL(5,2) NOT NULL,
  gross_amount   DECIMAL(12,2) NOT NULL, -- quantity * unit_price
  net_amount     DECIMAL(12,2) NOT NULL, -- gross_amount * (1 - discount_pct/100)
  cost_amount    DECIMAL(12,2),          -- quantity * cost_price
  shipping_fee   DECIMAL(8,2) NOT NULL DEFAULT 0,  -- order-level: only on line 1
  payment_mode   VARCHAR(15) NOT NULL,
  order_status   VARCHAR(10) NOT NULL,
  delivery_date  DATE NULL,
  ship_pincode   CHAR(6) NULL,
  source_file    VARCHAR(60),
  dq_flag        VARCHAR(200),
  PRIMARY KEY (order_id, line_no)
);

CREATE TABLE fact_return (
  return_id       VARCHAR(8) PRIMARY KEY,
  order_id        VARCHAR(15) NOT NULL,
  line_no         TINYINT,                -- the order line the return was matched to (added so FactSales can join 1:1)
  sku             VARCHAR(10) NOT NULL,
  return_date     DATE,
  return_reason   VARCHAR(30) NOT NULL,   -- one of the 6 standard reasons
  refund_amount   DECIMAL(10,2),
  item_condition  VARCHAR(12),
  warehouse       VARCHAR(6),
  dq_flag         VARCHAR(100)
);

CREATE TABLE fact_target (
  region       VARCHAR(10) NOT NULL,
  month_start  DATE NOT NULL,
  target_lakh  DECIMAL(10,2) NOT NULL,
  target_inr   DECIMAL(14,2) NOT NULL,
  PRIMARY KEY (region, month_start)
);

/* ---------------------------------------------------------------------------
   C. city alias map, state map + dim_store
   Pattern: TRIM / UPPER for codes, a mapping table for spellings, CASE for small code lists,
   fn_parse_date for dates, WHERE to drop test rows.
   --------------------------------------------------------------------------- */
INSERT INTO map_city_alias (alias, city, region) VALUES
  -- canonical names map to themselves (matching is case-insensitive, so 'CHENNAI' also hits 'Chennai')
  ('New Delhi','New Delhi','North'), ('Gurugram','Gurugram','North'), ('Noida','Noida','North'),
  ('Chandigarh','Chandigarh','North'), ('Jaipur','Jaipur','North'), ('Lucknow','Lucknow','North'),
  ('Bengaluru','Bengaluru','South'), ('Chennai','Chennai','South'), ('Hyderabad','Hyderabad','South'),
  ('Kochi','Kochi','South'), ('Coimbatore','Coimbatore','South'), ('Mysuru','Mysuru','South'),
  ('Kolkata','Kolkata','East'), ('Bhubaneswar','Bhubaneswar','East'), ('Patna','Patna','East'),
  ('Guwahati','Guwahati','East'), ('Ranchi','Ranchi','East'),
  ('Mumbai','Mumbai','West'), ('Pune','Pune','West'), ('Ahmedabad','Ahmedabad','West'),
  ('Surat','Surat','West'), ('Nagpur','Nagpur','West'), ('Indore','Indore','West'),
  -- aliases found in stores_master.csv (DQ-81)
  ('N. Delhi','New Delhi','North'), ('Bangalore','Bengaluru','South'), ('Calcutta','Kolkata','East'),
  ('BBSR','Bhubaneswar','East'), ('Amdavad','Ahmedabad','West'),
  -- DQ-54: aliases found in the CRM master/delta (old city names, abbreviations, alternate spellings)
  ('Delhi','New Delhi','North'), ('Gurgaon','Gurugram','North'), ('Lko','Lucknow','North'),
  ('Bombay','Mumbai','West'), ('Poona','Pune','West'),
  ('BLR','Bengaluru','South'), ('Hyd','Hyderabad','South'), ('Cochin','Kochi','South'), ('Kovai','Coimbatore','South'),
  ('Madras','Chennai','South'), ('Mysore','Mysuru','South'),
  ('Gauhati','Guwahati','East');

-- DQ-55: state codes / spellings -> full state name
INSERT INTO map_state (alias, state) VALUES
  ('MH','Maharashtra'),('Maharashtra','Maharashtra'),('KA','Karnataka'),('Karnataka','Karnataka'),
  ('TN','Tamil Nadu'),('Tamil Nadu','Tamil Nadu'),('TS','Telangana'),('Telangana','Telangana'),
  ('KL','Kerala'),('Kerala','Kerala'),('DL','Delhi'),('Delhi','Delhi'),('UP','Uttar Pradesh'),('Uttar Pradesh','Uttar Pradesh'),
  ('HR','Haryana'),('Haryana','Haryana'),('RJ','Rajasthan'),('Rajasthan','Rajasthan'),('GJ','Gujarat'),('Gujarat','Gujarat'),
  ('MP','Madhya Pradesh'),('Madhya Pradesh','Madhya Pradesh'),('CH','Chandigarh'),('Chandigarh','Chandigarh'),
  ('WB','West Bengal'),('West Bengal','West Bengal'),('OD','Odisha'),('Odisha','Odisha'),('BR','Bihar'),('Bihar','Bihar'),
  ('JH','Jharkhand'),('Jharkhand','Jharkhand'),('AS','Assam'),('Assam','Assam');

INSERT INTO dim_store (store_code, store_name, city, state, region, store_type, opened_on)
SELECT
  UPPER(TRIM(s.store_code))                       AS store_code,   -- DQ-17: lower case / trailing space
  TRIM(s.store_name)                              AS store_name,
  COALESCE(m.city, TRIM(s.city))                  AS city,         -- DQ-81: city aliases / upper case
  TRIM(s.state)                                   AS state,
  CASE UPPER(LEFT(TRIM(s.region), 1))                              -- DQ-80: 'N', 'north', 'North'
       WHEN 'N' THEN 'North' WHEN 'S' THEN 'South'
       WHEN 'E' THEN 'East'  WHEN 'W' THEN 'West' END AS region,
  TRIM(s.store_type)                              AS store_type,
  fn_parse_date(s.opened_on, FALSE)               AS opened_on     -- DQ-82: mixed ISO and dd/mm/yyyy
FROM stg_stores AS s
LEFT JOIN map_city_alias AS m
       ON m.alias = TRIM(s.city)
WHERE UPPER(TRIM(s.store_code)) <> 'QA-TEST';                      -- DQ-79: QA test store

SELECT * FROM dim_store ORDER BY region, store_code;               -- expect 16 rows, no NULLs

/* ---------------------------------------------------------------------------
   D. dim_date with a recursive CTE (Indian fiscal year: April = month 1)
   --------------------------------------------------------------------------- */
INSERT INTO dim_date
WITH RECURSIVE d AS (
  SELECT DATE('2025-04-01') AS dt
  UNION ALL
  SELECT dt + INTERVAL 1 DAY FROM d WHERE dt < '2026-03-31'
)
SELECT
  dt,
  YEAR(dt),
  MONTH(dt),
  DATE_FORMAT(dt, '%b'),
  DATE_FORMAT(dt, '%Y-%m-01'),
  'FY25-26',
  CONCAT('Q', FLOOR(MOD(MONTH(dt) + 8, 12) / 3) + 1),     -- Apr-Jun = Q1 ... Jan-Mar = Q4
  MOD(MONTH(dt) + 8, 12) + 1,                             -- April = 1
  DATE_FORMAT(dt, '%a'),
  DAYOFWEEK(dt) IN (1, 7)
FROM d;

SELECT fiscal_quarter, MIN(date_key), MAX(date_key), COUNT(*) FROM dim_date GROUP BY fiscal_quarter;  -- 4 rows, 365 days

/* ---------------------------------------------------------------------------
   E. dim_product  (expected: 240 rows)
   - DQ-61 SKU: UPPER(TRIM()).             - DQ-62 price revisions: latest last_updated wins, older rows -> price history
   - DQ-63 category derived from the SKU code (KN-EL- = Electronics ...). The code is the safer source: it never has
     spelling variants, whereas the text column has 30 spellings of 8 categories.
   - DQ-64 sub_category: most frequent spelling per lower-case key.
   - DQ-65 MRP / DQ-66-67 cost: fn_num, flag blank cost and cost > MRP (kept, never deleted).
   --------------------------------------------------------------------------- */
INSERT INTO product_price_history (sku, valid_from, mrp, cost_price)
SELECT sku, valid_from, mrp, cost_price
FROM (
  SELECT UPPER(TRIM(sku)) AS sku, fn_parse_date(last_updated, FALSE) AS valid_from, fn_num(mrp) AS mrp, fn_num(cost_price) AS cost_price,
         ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(sku)), fn_parse_date(last_updated, FALSE) ORDER BY stg_id DESC) AS rn
  FROM stg_products
  WHERE TRIM(sku) <> ''
) x
WHERE rn = 1;

INSERT INTO dim_product (sku, product_name, category, sub_category, brand, mrp, cost_price, launch_date, status, last_updated, dq_flag)
WITH sub AS (                                   -- DQ-64: canonical sub-category spelling = the most frequent one
  SELECT lk, raw AS canon
  FROM (
    SELECT lk, raw, ROW_NUMBER() OVER (PARTITION BY lk ORDER BY COUNT(*) DESC, raw) AS rn
    FROM (SELECT LOWER(TRIM(sub_category)) AS lk, TRIM(sub_category) COLLATE utf8mb4_bin AS raw FROM stg_products) t
    GROUP BY lk, raw
  ) z
  WHERE rn = 1
), p AS (
  SELECT stg_id,
         UPPER(TRIM(sku))                               AS sku,
         TRIM(product_name)                             AS product_name,
         CASE SUBSTRING(UPPER(TRIM(sku)), 4, 2)
              WHEN 'EL' THEN 'Electronics'      WHEN 'FA' THEN 'Fashion'
              WHEN 'HK' THEN 'Home & Kitchen'   WHEN 'BP' THEN 'Beauty & Personal Care'
              WHEN 'GR' THEN 'Grocery & Gourmet' WHEN 'SF' THEN 'Sports & Fitness'
              WHEN 'BS' THEN 'Books & Stationery' WHEN 'TB' THEN 'Toys & Baby' END AS category,
         (SELECT canon FROM sub WHERE sub.lk = LOWER(TRIM(g.sub_category))) AS sub_category,
         NULLIF(TRIM(brand), '')                        AS brand,          -- DQ-70
         fn_num(mrp)                                    AS mrp,
         fn_num(cost_price)                             AS cost_price,
         fn_parse_date(launch_date, FALSE)              AS launch_date,    -- DQ-68
         IF(LOWER(TRIM(status)) = 'active', 'Active', 'Discontinued') AS status,   -- DQ-69 ('DISC' = Discontinued)
         fn_parse_date(last_updated, FALSE)             AS last_updated
  FROM stg_products g
  WHERE TRIM(sku) <> ''
), r AS (
  SELECT p.*, ROW_NUMBER() OVER (PARTITION BY sku ORDER BY last_updated DESC, stg_id DESC) AS rn FROM p
)
SELECT sku, product_name, category, sub_category, brand, mrp, cost_price, launch_date, status, last_updated,
       NULLIF(CONCAT_WS(';', IF(cost_price IS NULL, 'NO_COST', NULL), IF(cost_price > mrp, 'COST_GT_MRP', NULL)), '')
FROM r
WHERE rn = 1;

SELECT COUNT(*) AS dim_product_rows, SUM(dq_flag IS NOT NULL) AS flagged, COUNT(DISTINCT category) AS categories FROM dim_product;  -- 240 / 5 / 8

/* ---------------------------------------------------------------------------
   F. dim_customer  (expected: 7,150 customer IDs = 7,020 real people)
   - DQ-37/38 id UPPER(TRIM), master IDs exported twice -> keep one;  DQ-39 the delta wins over the master (newer)
   - DQ-41..44 name: collapse spaces, 'Last, First' -> 'First Last', drop Mr./Ms., proper-case ALL CAPS / lower case
   - DQ-45 gender, DQ-56 tier ('Bronze' is a legacy tier -> None), DQ-57 opt-in
   - DQ-46/47 dob: fn_parse_date; a 2-digit year that lands in the future gets -100 years; 1900-01-01 is a placeholder -> NULL
   - DQ-49..51/60 e-mail: LOWER(TRIM()), invalid (incl. 'na') -> NULL;   DQ-52/53 mobile: last 10 digits, must start 6-9
   - DQ-54/55 city + state through the alias maps;  DQ-58 signup date
   - DQ-59 duplicate registrations -> master_customer_id = earliest-signup ID of the group (valid e-mail OR valid mobile)
   --------------------------------------------------------------------------- */
INSERT INTO dim_customer (customer_id, full_name, gender, dob, email, mobile, city, state, region, signup_date,
                          loyalty_tier, marketing_opt_in, master_customer_id, source, dq_flag)
WITH u AS (
  SELECT UPPER(TRIM(customer_id)) AS cid, customer_name AS nm, gender AS g, date_of_birth AS dob, email, mobile AS ph, city, state,
         signup_date AS sd, loyalty_tier AS tier, marketing_opt_in AS opt, 1 AS src_rank, stg_id, 'master' AS src
  FROM stg_customers_master WHERE TRIM(IFNULL(customer_id, '')) <> ''                          -- blank rows
  UNION ALL
  SELECT UPPER(TRIM(cust_id)), name, gender, dob, email, phone, city, state, signup_dt, tier, opt_in, 2, stg_id, 'delta'
  FROM stg_customers_delta WHERE TRIM(IFNULL(cust_id, '')) <> ''
), k AS (                                                  -- one row per customer id: delta beats master, later duplicate beats earlier
  SELECT u.*, ROW_NUMBER() OVER (PARTITION BY cid ORDER BY src_rank DESC, stg_id DESC) AS rn FROM u
), n1 AS (
  SELECT k.*,
         REGEXP_REPLACE(TRIM(nm), ' +', ' ') AS n_sp,
         fn_parse_date(dob, FALSE)           AS dob_p,
         LOWER(TRIM(email))                  AS em,
         RIGHT(REGEXP_REPLACE(IFNULL(ph, ''), '[^0-9]', ''), 10) AS mb,
         LENGTH(REGEXP_REPLACE(IFNULL(ph, ''), '[^0-9]', ''))    AS mb_digits
  FROM k WHERE rn = 1
), n2 AS (
  SELECT n1.*,
         IF(n_sp LIKE '%,%', CONCAT(TRIM(SUBSTRING_INDEX(n_sp, ',', -1)), ' ', TRIM(SUBSTRING_INDEX(n_sp, ',', 1))), n_sp) AS n_swap
  FROM n1
), n3 AS (
  SELECT n2.*, REGEXP_REPLACE(n_swap, '^(Mr|Mrs|Ms|Miss|Dr)\\.? +', '', 1, 1, 'i') AS n_nohon FROM n2
), c AS (
  SELECT n3.*,
         IF(n_nohon COLLATE utf8mb4_bin = UPPER(n_nohon) OR n_nohon COLLATE utf8mb4_bin = LOWER(n_nohon), fn_proper(n_nohon), n_nohon) AS full_name,
         CASE LEFT(UPPER(TRIM(g)), 1) WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' WHEN 'O' THEN 'Other' ELSE 'Unknown' END AS gender,
         IF(dob_p > '2026-03-31', DATE_SUB(dob_p, INTERVAL 100 YEAR), dob_p) AS dob_fix,
         (em REGEXP '^[^@ ]+@[^@ ]+\\.[^@ ]+$')                              AS em_ok,
         (mb_digits >= 10 AND mb REGEXP '^[6-9][0-9]{9}$')                    AS mb_ok
  FROM n3
)
SELECT c.cid,
       c.full_name,
       c.gender,
       IF(c.dob_fix = '1900-01-01', NULL, c.dob_fix)                                                      AS dob,
       IF(c.em_ok, c.em, NULL)                                                                             AS email,
       IF(c.mb_ok, c.mb, NULL)                                                                             AS mobile,
       COALESCE(ma.city, TRIM(c.city))                                                                     AS city,
       COALESCE(ms.state, TRIM(c.state))                                                                   AS state,
       ma.region                                                                                           AS region,
       fn_parse_date(c.sd, FALSE)                                                                          AS signup_date,
       CASE LOWER(TRIM(c.tier)) WHEN 'platinum' THEN 'Platinum' WHEN 'plat.' THEN 'Platinum'
                                WHEN 'gold' THEN 'Gold' WHEN 'silver' THEN 'Silver' ELSE 'None' END         AS loyalty_tier,
       CASE LOWER(TRIM(c.opt)) WHEN 'y' THEN 1 WHEN 'yes' THEN 1 WHEN 'true' THEN 1 WHEN '1' THEN 1
                               WHEN 'n' THEN 0 WHEN 'no' THEN 0 WHEN 'false' THEN 0 WHEN '0' THEN 0 END    AS marketing_opt_in,
       c.cid                                                                                               AS master_customer_id,   -- re-pointed below
       c.src                                                                                               AS source,
       NULLIF(CONCAT_WS(';',
         IF(c.dob_fix = '1900-01-01', 'DOB_PLACEHOLDER', NULL),
         IF(c.dob_p > '2026-03-31', 'DOB_CENTURY_FIXED', NULL),
         IF(TRIM(IFNULL(c.dob, '')) = '', 'DOB_BLANK', NULL),
         IF(c.dob_fix <> '1900-01-01' AND TIMESTAMPDIFF(YEAR, c.dob_fix, '2026-03-31') NOT BETWEEN 10 AND 100, 'DOB_IMPLAUSIBLE', NULL),
         IF(c.em <> '' AND NOT c.em_ok, 'EMAIL_INVALID', NULL),
         IF(c.em = '', 'EMAIL_BLANK', NULL),
         IF(c.mb_digits > 0 AND NOT c.mb_ok, 'MOBILE_INVALID', NULL),
         IF(ma.city IS NULL, 'CITY_UNMAPPED', NULL)), '')                                                  AS dq_flag
FROM c
LEFT JOIN map_city_alias ma ON ma.alias = TRIM(c.city)
LEFT JOIN map_state      ms ON ms.alias = TRIM(c.state);

-- DQ-59: link duplicate registrations. Label = signup date + id (sortable); every id in a group gets the smallest label of the
-- group by propagating the minimum through shared valid e-mails and shared valid mobiles until nothing changes.
CREATE TABLE wrk_cust_link (
  customer_id VARCHAR(6) PRIMARY KEY, email VARCHAR(100), mobile CHAR(10), lbl VARCHAR(20),
  KEY (email), KEY (mobile)
);
INSERT INTO wrk_cust_link
SELECT customer_id, email, mobile, CONCAT(DATE_FORMAT(COALESCE(signup_date, '9999-12-31'), '%Y%m%d'), customer_id) FROM dim_customer;

DROP PROCEDURE IF EXISTS sp_link_customers;
DELIMITER $$
CREATE PROCEDURE sp_link_customers()
BEGIN
  DECLARE n INT DEFAULT 1;
  WHILE n > 0 DO
    UPDATE wrk_cust_link l
      JOIN (SELECT email, MIN(lbl) AS m FROM wrk_cust_link WHERE email IS NOT NULL GROUP BY email) e
        ON e.email = l.email AND e.m < l.lbl
       SET l.lbl = e.m;
    SET n = ROW_COUNT();
    UPDATE wrk_cust_link l
      JOIN (SELECT mobile, MIN(lbl) AS m FROM wrk_cust_link WHERE mobile IS NOT NULL GROUP BY mobile) e
        ON e.mobile = l.mobile AND e.m < l.lbl
       SET l.lbl = e.m;
    SET n = n + ROW_COUNT();
  END WHILE;
END$$
DELIMITER ;
CALL sp_link_customers();

UPDATE dim_customer c JOIN wrk_cust_link l ON l.customer_id = c.customer_id
   SET c.master_customer_id = RIGHT(l.lbl, 6),
       c.dq_flag = CONCAT_WS(';', c.dq_flag, IF(RIGHT(l.lbl, 6) <> c.customer_id, 'DUPLICATE_REGISTRATION', NULL));
DROP TABLE wrk_cust_link;

SELECT COUNT(*) AS customer_ids, COUNT(DISTINCT master_customer_id) AS real_people, SUM(source = 'delta') AS from_delta FROM dim_customer;  -- 7150 / 7020

/* ---------------------------------------------------------------------------
   G. fact_order_line  (expected: 24,175 rows, 15,036 distinct orders)
   G1  junk rows out (DQ-01..05)           G2  normalised keys (DQ-06, 15, 17, 18)       G3  raw text kept for the rule log
   G4  de-duplicate: latest file wins (DQ-07/08)            G5  numbers (DQ-22..33)
   G6  codes (DQ-19..21)                   G7  amounts                                   G8  flags, never deletes
   --------------------------------------------------------------------------- */
CREATE TABLE wrk_orders AS
SELECT s.stg_id, s.file_month, s.source_file, s.region,
       UPPER(TRIM(s.order_id))                                                    AS order_id,            -- DQ-06
       CAST(TRIM(s.line_no) AS UNSIGNED)                                          AS line_no,
       UPPER(TRIM(s.store_code))                                                  AS store_code,          -- DQ-17
       IF(TRIM(IFNULL(s.customer_id, '')) = '', NULL,                                                     -- DQ-15 / DQ-16 (blank = guest)
          CONCAT('C', LPAD(REGEXP_REPLACE(s.customer_id, '[^0-9]', ''), 5, '0'))) AS customer_id,
       REGEXP_REPLACE(UPPER(TRIM(s.sku)), '^KN([A-Z]{2})([0-9]{4})$', 'KN-$1-$2') AS sku,                 -- DQ-18
       s.order_date    AS order_date_raw, s.delivery_date AS delivery_raw,
       s.quantity      AS qty_raw,        s.unit_price    AS price_raw,
       s.discount      AS disc_raw,       s.shipping_fee  AS ship_raw,
       s.channel       AS channel_raw,    s.payment_mode  AS pay_raw,
       s.order_status  AS status_raw,     s.ship_pincode  AS pin_raw,
       (UPPER(TRIM(s.store_code)) = 'W-PUN-02' AND s.file_month BETWEEN '2025-08' AND '2026-01') AS us_fmt   -- DQ-14
FROM stg_orders s
WHERE UPPER(TRIM(s.order_id)) REGEXP '^KN[NSEW][0-9]{9}$';        -- DQ-01..05: footers, TOTAL, repeated headers, blanks, TEST-0001 all fail this test

ALTER TABLE wrk_orders ADD KEY (order_id, line_no);

INSERT INTO fact_order_line (order_id, line_no, order_date, customer_id, store_code, region, channel, sku, quantity, unit_price,
                             discount_pct, gross_amount, net_amount, cost_amount, shipping_fee, payment_mode, order_status,
                             delivery_date, ship_pincode, source_file, dq_flag)
WITH b AS (
  SELECT w.*,
         fn_parse_date(order_date_raw, us_fmt)   AS od,                  -- DQ-09..14
         fn_parse_date(delivery_raw, us_fmt)     AS dd,
         ABS(ROUND(fn_num(qty_raw)))             AS q_abs,               -- DQ-22 ('2 pcs', '1.0'), DQ-24 negative = sign error
         fn_num(qty_raw)                         AS q_signed,
         fn_num(price_raw)                       AS price_num,           -- DQ-26 ₹ / Rs. / commas
         fn_num(disc_raw)                        AS disc_num,            -- DQ-28 '10%', '0.1', '10'
         COALESCE(fn_num(ship_raw), 0)           AS ship_num             -- DQ-31 'Free' -> 0
  FROM wrk_orders w
), r AS (
  SELECT b.*,
         ROW_NUMBER() OVER (PARTITION BY order_id, line_no ORDER BY file_month DESC, stg_id DESC) AS rn,        -- DQ-07/08 latest file wins
         FIRST_VALUE(q_abs)     OVER (PARTITION BY order_id, line_no ORDER BY (q_abs IS NULL OR q_abs = 0), file_month DESC, stg_id DESC) AS q_best,
         FIRST_VALUE(price_num) OVER (PARTITION BY order_id, line_no ORDER BY (price_num IS NULL), file_month DESC, stg_id DESC)         AS price_best
  FROM b
), k AS (
  SELECT r.*,
         CASE WHEN q_abs > 0 THEN q_abs WHEN q_best > 0 THEN q_best ELSE 1 END AS qty,            -- DQ-23: recover from another copy, else 1
         COALESCE(price_num, price_best,                                                           -- DQ-27: other copy, else catalogue price on that date
                  (SELECT h.mrp FROM product_price_history h WHERE h.sku = r.sku AND h.valid_from <= r.od ORDER BY h.valid_from DESC LIMIT 1),
                  (SELECT h.mrp FROM product_price_history h WHERE h.sku = r.sku ORDER BY h.valid_from LIMIT 1)) AS price,
         CASE WHEN disc_num IS NULL THEN 0                                                         -- DQ-29 blank -> 0
              WHEN disc_num > 100 THEN 10                                                          -- DQ-30 '110%' -> 10 (typo)
              WHEN disc_num > 0 AND disc_num <= 1 AND disc_raw LIKE '%.%' THEN disc_num * 100     -- fraction -> percent
              ELSE disc_num END AS disc
  FROM r WHERE rn = 1                                                                              -- G4
), v AS (                                    -- DQ-86: an order has ONE customer; see which of its lines carry a CRM-known id
  SELECT k.*,
         (dc.customer_id IS NOT NULL) AS cust_ok,
         MIN(IF(dc.customer_id IS NOT NULL, k.customer_id, NULL)) OVER (PARTITION BY k.order_id) AS ok_min,
         MAX(IF(dc.customer_id IS NOT NULL, k.customer_id, NULL)) OVER (PARTITION BY k.order_id) AS ok_max
  FROM k LEFT JOIN dim_customer dc ON dc.customer_id = k.customer_id
), m AS (
  SELECT v.*,
         IF(v.customer_id IS NOT NULL AND NOT v.cust_ok AND v.ok_min IS NOT NULL AND v.ok_min = v.ok_max, v.ok_min, v.customer_id) AS cust_final,
         (v.customer_id IS NOT NULL AND NOT v.cust_ok AND v.ok_min IS NOT NULL AND v.ok_min = v.ok_max) AS cust_fixed,
         CASE LOWER(TRIM(channel_raw))                                                             -- DQ-19 (3 values)
              WHEN 'website' THEN 'Website' WHEN 'web' THEN 'Website' WHEN 'web site' THEN 'Website'
              WHEN 'app' THEN 'App' WHEN 'mobile app' THEN 'App'
              WHEN 'store' THEN 'Store' WHEN 'in-store' THEN 'Store' WHEN 'pos' THEN 'Store' END AS channel,
         CASE LOWER(TRIM(pay_raw))                                                                 -- DQ-20 (8 values)
              WHEN 'upi' THEN 'UPI'
              WHEN 'credit card' THEN 'Credit Card' WHEN 'cc' THEN 'Credit Card'
              WHEN 'debit card' THEN 'Debit Card' WHEN 'dc' THEN 'Debit Card'
              WHEN 'cod' THEN 'COD' WHEN 'cash on delivery' THEN 'COD' WHEN 'c.o.d' THEN 'COD'
              WHEN 'net banking' THEN 'Net Banking' WHEN 'netbanking' THEN 'Net Banking'
              WHEN 'wallet' THEN 'Wallet' WHEN 'e-wallet' THEN 'Wallet'
              WHEN 'emi' THEN 'EMI' WHEN 'card emi' THEN 'EMI' WHEN 'no cost emi' THEN 'EMI'
              WHEN 'cash' THEN 'Cash' END AS payment_mode,
         CASE LOWER(TRIM(status_raw))                                                              -- DQ-21 (6 values)
              WHEN 'delivered' THEN 'Delivered' WHEN 'shipped' THEN 'Shipped' WHEN 'in transit' THEN 'Shipped'
              WHEN 'pending' THEN 'Pending' WHEN 'processing' THEN 'Pending'
              WHEN 'cancelled' THEN 'Cancelled' WHEN 'canceled' THEN 'Cancelled'
              WHEN 'returned' THEN 'Returned' WHEN 'return' THEN 'Returned'
              WHEN 'rto' THEN 'RTO' WHEN 'returned to origin' THEN 'RTO' END AS order_status,
         REPLACE(TRIM(IFNULL(pin_raw, '')), ' ', '') AS pin_clean                                   -- DQ-33
  FROM v
)
SELECT m.order_id, m.line_no, m.od, m.cust_final, m.store_code, m.region, m.channel, m.sku,
       m.qty, m.price, m.disc,
       ROUND(m.qty * m.price, 2)                                         AS gross_amount,                 -- G7
       ROUND(m.qty * m.price * (1 - m.disc / 100), 2)                    AS net_amount,
       ROUND(m.qty * p.cost_price, 2)                                    AS cost_amount,
       m.ship_num, m.payment_mode, m.order_status, m.dd,
       IF(m.pin_clean REGEXP '^[0-9]{6}$', m.pin_clean, NULL)            AS ship_pincode,
       m.source_file,
       NULLIF(CONCAT_WS(';',                                                                              -- G8 flags (rows are kept)
         IF(m.q_signed < 0, 'QTY_SIGN_FIXED', NULL),
         IF(NOT (m.q_abs > 0) AND m.q_best > 0, 'QTY_FROM_OTHER_COPY', NULL),
         IF(NOT (m.q_abs > 0) AND NOT (m.q_best > 0), 'QTY_IMPUTED_1', NULL),
         IF(m.qty >= 100, 'BULK_QTY', NULL),
         IF(m.price_num IS NULL AND m.price_best IS NOT NULL, 'PRICE_FROM_OTHER_COPY', NULL),
         IF(m.price_num IS NULL AND m.price_best IS NULL, 'PRICE_FROM_CATALOGUE', NULL),
         IF(m.disc_num IS NULL, 'DISC_BLANK_0', NULL),
         IF(m.disc_num > 100, 'DISC_GT_100_AS_10', NULL),
         IF(m.dd < m.od, 'DELIVERY_BEFORE_ORDER', NULL),
         IF(m.order_status = 'Cancelled' AND m.dd IS NOT NULL, 'CANCELLED_WITH_DELIVERY', NULL),
         IF(m.cust_fixed, 'CUSTOMER_FROM_ORDER', NULL),
         IF(m.cust_final IS NOT NULL AND c.customer_id IS NULL, 'ORPHAN_CUSTOMER', NULL),
         IF(m.pin_clean <> '' AND NOT (m.pin_clean REGEXP '^[0-9]{6}$'), 'PIN_INVALID', NULL),
         IF(p.cost_price IS NULL, 'NO_COST', NULL)), '')                AS dq_flag
FROM m
LEFT JOIN dim_product  p ON p.sku = m.sku
LEFT JOIN dim_customer c ON c.customer_id = m.cust_final;

-- DQ-32: shipping_fee is ORDER-level. South repeats it on every line -> keep it on the first line only.
UPDATE fact_order_line f
  JOIN (SELECT order_id, MIN(line_no) AS first_line, MAX(shipping_fee) AS fee FROM fact_order_line GROUP BY order_id) o
    ON o.order_id = f.order_id
   SET f.shipping_fee = IF(f.line_no = o.first_line, o.fee, 0);

SELECT COUNT(*) AS fact_order_line_rows, COUNT(DISTINCT order_id) AS distinct_orders,
       ROUND(SUM(CASE WHEN order_status NOT IN ('Cancelled','RTO') THEN net_amount END) / 1e5, 2) AS net_sales_lakh FROM fact_order_line;   -- 24175 / 15036 / ~469.5

/* ---------------------------------------------------------------------------
   H. fact_return  (expected: 1,383 rows)
   DQ-71 blank rows out, DQ-72 duplicate return_id (keep first), DQ-73 'ORD#...' / lower-case order ref, DQ-74 sku,
   DQ-75 dates, DQ-76 free-text reason -> 6 standard reasons, DQ-77 refund text, DQ-78 condition case,
   DQ-85 orphan returns (order line does not exist) removed and counted.
   Trap: ~100 orders hold the SAME SKU on two lines -> join may match twice; ROW_NUMBER keeps exactly one line per return.
   --------------------------------------------------------------------------- */
INSERT INTO fact_return (return_id, order_id, line_no, sku, return_date, return_reason, refund_amount, item_condition, warehouse, dq_flag)
WITH base AS (
  SELECT stg_id,
         UPPER(TRIM(return_id))                                                       AS rid,
         REGEXP_REPLACE(UPPER(TRIM(order_ref)), '^ORD#', '')                          AS oid,
         REGEXP_REPLACE(UPPER(TRIM(sku)), '^KN([A-Z]{2})([0-9]{4})$', 'KN-$1-$2')     AS sku,
         fn_parse_date(return_date, FALSE)                                            AS rdate,
         CASE LOWER(TRIM(return_reason))
              WHEN 'too big' THEN 'Size/fit issue' WHEN 'fit issue' THEN 'Size/fit issue' WHEN 'size too small' THEN 'Size/fit issue'
              WHEN 'size issue' THEN 'Size/fit issue' WHEN 'size/fit issue' THEN 'Size/fit issue'
              WHEN 'ordered by mistake' THEN 'Changed mind' WHEN 'no longer needed' THEN 'Changed mind'
              WHEN 'changed my mind' THEN 'Changed mind' WHEN 'changed mind' THEN 'Changed mind'
              WHEN 'quality not as expected' THEN 'Quality not as expected' WHEN 'not as described' THEN 'Quality not as expected'
              WHEN 'defective' THEN 'Quality not as expected' WHEN 'poor quality' THEN 'Quality not as expected'
              WHEN 'quality issue' THEN 'Quality not as expected'
              WHEN 'damaged' THEN 'Damaged in transit' WHEN 'item damaged in transit' THEN 'Damaged in transit'
              WHEN 'damaged in transit' THEN 'Damaged in transit' WHEN 'box damaged' THEN 'Damaged in transit'
              WHEN 'different item received' THEN 'Wrong item delivered' WHEN 'wrong product sent' THEN 'Wrong item delivered'
              WHEN 'wrong item delivered' THEN 'Wrong item delivered' WHEN 'wrong item' THEN 'Wrong item delivered'
              WHEN 'late delivery' THEN 'Late delivery' WHEN 'delivered late' THEN 'Late delivery'
              WHEN 'delivery delayed' THEN 'Late delivery' END                        AS reason,
         fn_num(refund_amt)                                                           AS refund,
         CONCAT(UPPER(LEFT(TRIM(item_condition), 1)), LOWER(SUBSTRING(TRIM(item_condition), 2))) AS cond,
         UPPER(TRIM(processed_by))                                                    AS wh
  FROM stg_returns
  WHERE TRIM(IFNULL(return_id, '')) <> ''                                             -- DQ-71
), d AS (
  SELECT base.*, ROW_NUMBER() OVER (PARTITION BY rid ORDER BY stg_id) AS rn FROM base  -- DQ-72 keep the first copy
), j AS (
  SELECT d.*, f.line_no, f.order_date, f.net_amount,
         ROW_NUMBER() OVER (PARTITION BY d.rid ORDER BY (d.refund > f.net_amount), f.line_no) AS pick   -- one order line per return
  FROM d JOIN fact_order_line f ON f.order_id = d.oid AND f.sku = d.sku                 -- inner join drops orphans (DQ-85)
  WHERE d.rn = 1
)
SELECT rid, oid, line_no, sku, rdate, reason, refund, cond, wh,
       NULLIF(CONCAT_WS(';', IF(rdate < order_date, 'RETURN_BEFORE_ORDER', NULL), IF(refund > net_amount, 'REFUND_GT_NET', NULL)), '')
FROM j WHERE pick = 1;

SELECT COUNT(*) AS fact_return_rows, ROUND(SUM(refund_amount) / 1e5, 2) AS refunds_lakh FROM fact_return;   -- 1383 / ~30.1

/* ---------------------------------------------------------------------------
   I. fact_target  (expected: 48 rows = 4 regions x 12 months)  DQ-83: unpivot the wide table (UNION ALL), lakh -> rupees.
   --------------------------------------------------------------------------- */
INSERT INTO fact_target (region, month_start, target_lakh, target_inr)
SELECT region, month_start, lakh, lakh * 100000
FROM (
  SELECT TRIM(region) AS region, DATE('2025-04-01') AS month_start, fn_num(apr_25) AS lakh FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-05-01'), fn_num(may_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-06-01'), fn_num(jun_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-07-01'), fn_num(jul_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-08-01'), fn_num(aug_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-09-01'), fn_num(sep_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-10-01'), fn_num(oct_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-11-01'), fn_num(nov_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2025-12-01'), fn_num(dec_25) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2026-01-01'), fn_num(jan_26) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2026-02-01'), fn_num(feb_26) FROM stg_targets_wide UNION ALL
  SELECT TRIM(region), DATE('2026-03-01'), fn_num(mar_26) FROM stg_targets_wide
) t;

SELECT COUNT(*) AS fact_target_rows, ROUND(SUM(target_lakh), 2) AS fy_target_lakh FROM fact_target;           -- 48 / 442.20

/* ---------------------------------------------------------------------------
   J. dq_rule_log: rows affected by every rule (one row per DQ id, DQ-01 .. DQ-86).
      Counts are computed live from the staging / clean tables, so the log always matches the data.
      'rows_affected' = raw staged rows the rule changed or removed, unless the rule text says otherwise.
      Comparisons use utf8mb4_0900_bin (case-sensitive and NO PAD): the older utf8mb4_bin ignores trailing spaces.
   --------------------------------------------------------------------------- */
INSERT INTO dq_rule_log (dq_id, clean_table, rule, rows_affected) VALUES
-- ---- orders: junk rows removed (G1) -------------------------------------------------------------
('DQ-01','fact_order_line','Delete footer rows (--- End of export / *** End of Report ***)',            (SELECT COUNT(*) FROM stg_orders WHERE TRIM(order_id) REGEXP '^(---|\\*\\*\\*)')),
('DQ-02','fact_order_line','Delete West TOTAL rows',                                                    (SELECT COUNT(*) FROM stg_orders WHERE UPPER(TRIM(IFNULL(product_name,''))) = 'TOTAL')),
('DQ-03','fact_order_line','Delete repeated header rows',                                               (SELECT COUNT(*) FROM stg_orders WHERE LOWER(TRIM(order_id)) IN ('order_id','order no'))),
('DQ-04','fact_order_line','Delete blank lines',                                                        (SELECT COUNT(*) FROM stg_orders WHERE TRIM(IFNULL(order_id,'')) = '' AND UPPER(TRIM(IFNULL(product_name,''))) <> 'TOTAL')),
('DQ-05','fact_order_line','Delete QA test orders (TEST-0001 / TEST001 / QA-TEST)',                     (SELECT COUNT(*) FROM stg_orders WHERE UPPER(TRIM(order_id)) LIKE 'TEST%')),
-- ---- orders: keys and de-duplication --------------------------------------------------------------
('DQ-06','fact_order_line','UPPER(TRIM(order_id))',                                                     (SELECT COUNT(*) FROM stg_orders WHERE UPPER(TRIM(order_id)) REGEXP '^KN[NSEW][0-9]{9}$' AND order_id COLLATE utf8mb4_0900_bin <> UPPER(TRIM(order_id)))),
('DQ-07','fact_order_line','De-duplicate to one row per (order_id, line_no): surplus rows removed',    (SELECT COUNT(*) FROM wrk_orders) - (SELECT COUNT(*) FROM fact_order_line)),
('DQ-08','fact_order_line','...lines present in two monthly files: latest file wins (distinct lines)',  (SELECT COUNT(*) FROM (SELECT 1 FROM wrk_orders GROUP BY order_id, line_no HAVING COUNT(DISTINCT file_month) > 1) x)),
-- ---- orders: dates --------------------------------------------------------------------------------
('DQ-09','fact_order_line','Parse dd/mm/yyyy order dates',                                              (SELECT COUNT(*) FROM wrk_orders WHERE order_date_raw REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$')),
('DQ-10','fact_order_line','Parse dd-mm-yyyy order dates',                                              (SELECT COUNT(*) FROM wrk_orders WHERE order_date_raw REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$')),
('DQ-11','fact_order_line','Parse dd-Mon-yy order dates',                                               (SELECT COUNT(*) FROM wrk_orders WHERE order_date_raw REGEXP '^[0-9]{2}-[A-Za-z]{3}-[0-9]{2}$')),
('DQ-12','fact_order_line','Convert Excel serial numbers to dates',                                     (SELECT COUNT(*) FROM wrk_orders WHERE order_date_raw REGEXP '^[0-9]{5}$')),
('DQ-13','fact_order_line','Parse dd/mm/yy two-digit-year dates (2025/26)',                             (SELECT COUNT(*) FROM wrk_orders WHERE order_date_raw REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{2}$')),
('DQ-14','fact_order_line','Read W-PUN-02 Aug-25..Jan-26 slash dates as MM/DD/YYYY (rows where the reading changes the date)',
                                                                                                       (SELECT COUNT(*) FROM wrk_orders WHERE us_fmt AND order_date_raw REGEXP '^[0-9]{2}/[0-9]{2}/[0-9]{4}$'
                                                                                                           AND LEFT(order_date_raw, 2) <> SUBSTRING(order_date_raw, 4, 2))),   -- dd/mm and mm/dd differ unless day = month
-- ---- orders: keys / codes ---------------------------------------------------------------------------
('DQ-15','fact_order_line','Customer id -> C + 5 digits (CUST-01234, c1234 ...)',                      (SELECT COUNT(*) FROM stg_orders WHERE UPPER(TRIM(order_id)) REGEXP '^KN[NSEW][0-9]{9}$' AND TRIM(IFNULL(customer_id,'')) <> '' AND customer_id COLLATE utf8mb4_0900_bin NOT REGEXP '^C[0-9]{5}$')),
('DQ-16','fact_order_line','Blank customer_id kept as NULL = guest checkout (clean lines)',             (SELECT COUNT(*) FROM fact_order_line WHERE customer_id IS NULL)),
('DQ-17','fact_order_line','UPPER(TRIM(store_code))',                                                  (SELECT COUNT(*) FROM stg_orders WHERE UPPER(TRIM(order_id)) REGEXP '^KN[NSEW][0-9]{9}$' AND store_code COLLATE utf8mb4_0900_bin <> UPPER(TRIM(store_code)))),
('DQ-18','fact_order_line','SKU -> KN-XX-0000',                                                        (SELECT COUNT(*) FROM stg_orders WHERE UPPER(TRIM(order_id)) REGEXP '^KN[NSEW][0-9]{9}$' AND sku COLLATE utf8mb4_0900_bin NOT REGEXP '^KN-[A-Z]{2}-[0-9]{4}$')),
('DQ-19','fact_order_line','channel -> Website / App / Store',                                          (SELECT COUNT(*) FROM wrk_orders WHERE channel_raw COLLATE utf8mb4_0900_bin NOT IN ('Website','App','Store'))),
('DQ-20','fact_order_line','payment_mode -> 8 standard values',                                        (SELECT COUNT(*) FROM wrk_orders WHERE pay_raw COLLATE utf8mb4_0900_bin NOT IN ('UPI','Credit Card','Debit Card','COD','Net Banking','Wallet','EMI','Cash'))),
('DQ-21','fact_order_line','order_status -> 6 standard values',                                        (SELECT COUNT(*) FROM wrk_orders WHERE status_raw COLLATE utf8mb4_0900_bin NOT IN ('Delivered','Shipped','Pending','Cancelled','Returned','RTO'))),
-- ---- orders: numbers ------------------------------------------------------------------------------------
('DQ-22','fact_order_line','Quantity: strip unit / decimal (2 pcs, 1.0)',                              (SELECT COUNT(*) FROM wrk_orders WHERE qty_raw REGEXP 'pcs|\\.')),
('DQ-23','fact_order_line','Blank/zero quantity: from another copy, else 1 (clean lines flagged)',      (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%QTY_FROM_OTHER_COPY%' OR dq_flag LIKE '%QTY_IMPUTED_1%')),
('DQ-24','fact_order_line','Negative quantity -> ABS (clean lines flagged)',                            (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%QTY_SIGN_FIXED%')),
('DQ-25','fact_order_line','Bulk quantity kept and flagged',                                           (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%BULK_QTY%')),
('DQ-26','fact_order_line','unit_price: strip ₹ / Rs. / commas',                                       (SELECT COUNT(*) FROM wrk_orders WHERE price_raw REGEXP '₹|,|rs')),
('DQ-27','fact_order_line','Blank unit_price: other copy, else catalogue price on the order date (clean lines flagged)', (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%PRICE_FROM%')),
('DQ-28','fact_order_line','discount -> percent (strip %, fraction x 100)',                            (SELECT COUNT(*) FROM wrk_orders WHERE disc_raw LIKE '%\%%' OR (disc_raw LIKE '%.%' AND fn_num(disc_raw) > 0 AND fn_num(disc_raw) <= 1))),
('DQ-29','fact_order_line','Blank discount -> 0 (clean lines flagged)',                                (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%DISC_BLANK_0%')),
('DQ-30','fact_order_line','Discount > 100% -> 10 (clean lines flagged)',                              (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%DISC_GT_100_AS_10%')),
('DQ-31','fact_order_line','shipping_fee: Free -> 0, strip ₹',                                         (SELECT COUNT(*) FROM wrk_orders WHERE ship_raw REGEXP 'free|₹')),
('DQ-32','fact_order_line','Shipping kept on line 1 only (surplus fee copies zeroed)',                  (SELECT COUNT(*) FROM wrk_orders w WHERE line_no > 1 AND fn_num(ship_raw) > 0 AND EXISTS (SELECT 1 FROM fact_order_line f WHERE f.order_id = w.order_id AND f.line_no = w.line_no))),
('DQ-33','fact_order_line','ship_pincode: remove spaces; invalid -> NULL (clean lines flagged)',       (SELECT COUNT(*) FROM wrk_orders WHERE REPLACE(TRIM(IFNULL(pin_raw,'')),' ','') <> '' AND (pin_raw LIKE '% %' OR REPLACE(TRIM(pin_raw),' ','') NOT REGEXP '^[0-9]{6}$'))),
('DQ-34','fact_order_line','South files loaded with an explicit column map (files)',                   (SELECT COUNT(DISTINCT source_file) FROM stg_orders WHERE region = 'South')),
('DQ-35','fact_order_line','East files loaded with ; delimiter (files)',                               (SELECT COUNT(DISTINCT source_file) FROM stg_orders WHERE region = 'East')),
-- ---- customers --------------------------------------------------------------------------------------------
('DQ-36','dim_customer','Title rows skipped + blank rows dropped in the staging CSV export',            7),
('DQ-37','dim_customer','UPPER(TRIM(customer_id))',                                                    (SELECT COUNT(*) FROM stg_customers_master WHERE customer_id COLLATE utf8mb4_0900_bin <> UPPER(TRIM(customer_id)))),
('DQ-38','dim_customer','Duplicate customer_id in the master -> one row kept',                         (SELECT COUNT(*) FROM stg_customers_master WHERE TRIM(IFNULL(customer_id,'')) <> '') - (SELECT COUNT(DISTINCT UPPER(TRIM(customer_id))) FROM stg_customers_master WHERE TRIM(IFNULL(customer_id,'')) <> '')),
('DQ-39','dim_customer','Delta record replaces the master record',                                     (SELECT COUNT(*) FROM stg_customers_delta WHERE UPPER(TRIM(cust_id)) IN (SELECT UPPER(TRIM(customer_id)) FROM stg_customers_master))),
('DQ-40','dim_customer','Delta-only (new) customers appended',                                         (SELECT COUNT(*) FROM stg_customers_delta WHERE UPPER(TRIM(cust_id)) NOT IN (SELECT UPPER(TRIM(customer_id)) FROM stg_customers_master))),
('DQ-41','dim_customer','Name: trim and collapse spaces',                                              (SELECT COUNT(*) FROM (SELECT customer_name AS n FROM stg_customers_master UNION ALL SELECT name FROM stg_customers_delta) x WHERE n <> TRIM(REGEXP_REPLACE(n, ' +', ' ')))),
('DQ-42','dim_customer','Name: ''Last, First'' -> ''First Last''',                                    (SELECT COUNT(*) FROM (SELECT customer_name AS n FROM stg_customers_master UNION ALL SELECT name FROM stg_customers_delta) x WHERE n LIKE '%,%')),
('DQ-43','dim_customer','Name: remove Mr./Ms./Mrs./Dr.',                                               (SELECT COUNT(*) FROM (SELECT customer_name AS n FROM stg_customers_master UNION ALL SELECT name FROM stg_customers_delta) x WHERE n REGEXP '^ *(Mr|Mrs|Ms|Miss|Dr)\\.? ')),
('DQ-44','dim_customer','Name: proper-case ALL CAPS / lower case',                                      (SELECT COUNT(*) FROM (SELECT customer_name AS n FROM stg_customers_master UNION ALL SELECT name FROM stg_customers_delta) x WHERE CHAR_LENGTH(TRIM(n)) > 3 AND (n COLLATE utf8mb4_0900_bin = UPPER(n) OR n COLLATE utf8mb4_0900_bin = LOWER(n)))),
('DQ-45','dim_customer','Gender -> Male / Female / Other / Unknown (rows whose spelling changed)',        (SELECT COUNT(*) FROM (SELECT gender AS g FROM stg_customers_master UNION ALL SELECT gender FROM stg_customers_delta) x WHERE g COLLATE utf8mb4_0900_bin NOT IN ('Male','Female','Other','Unknown'))),
('DQ-46','dim_customer','DOB parsed from non-ISO layouts (incl. 2-digit years); future dates -100 years',(SELECT COUNT(*) FROM (SELECT date_of_birth AS d FROM stg_customers_master UNION ALL SELECT dob FROM stg_customers_delta) x WHERE TRIM(IFNULL(d,'')) <> '' AND d NOT REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$')),
('DQ-47','dim_customer','Placeholder DOB 1900-01-01 -> NULL (clean customers flagged)',                  (SELECT COUNT(*) FROM dim_customer WHERE dq_flag LIKE '%DOB_PLACEHOLDER%')),
('DQ-48','dim_customer','Blank DOB kept NULL (clean customers flagged)',                               (SELECT COUNT(*) FROM dim_customer WHERE dq_flag LIKE '%DOB_BLANK%')),
('DQ-49','dim_customer','Invalid e-mail -> NULL (clean customers flagged)',                            (SELECT COUNT(*) FROM dim_customer WHERE dq_flag LIKE '%EMAIL_INVALID%')),
('DQ-50','dim_customer','E-mail lower-cased / trimmed',                                                (SELECT COUNT(*) FROM (SELECT email AS e FROM stg_customers_master UNION ALL SELECT email FROM stg_customers_delta) x WHERE TRIM(IFNULL(e,'')) <> '' AND e COLLATE utf8mb4_0900_bin <> LOWER(TRIM(e)))),
('DQ-51','dim_customer','Blank e-mail kept NULL (clean customers flagged)',                            (SELECT COUNT(*) FROM dim_customer WHERE dq_flag LIKE '%EMAIL_BLANK%')),
('DQ-52','dim_customer','Mobile -> last 10 digits',                                                    (SELECT COUNT(*) FROM (SELECT mobile AS m FROM stg_customers_master UNION ALL SELECT phone FROM stg_customers_delta) x WHERE TRIM(IFNULL(m,'')) <> '' AND m NOT REGEXP '^[0-9]{10}$')),
('DQ-53','dim_customer','Invalid mobile -> NULL (clean customers flagged)',                            (SELECT COUNT(*) FROM dim_customer WHERE dq_flag LIKE '%MOBILE_INVALID%')),
('DQ-54','dim_customer','City -> canonical city via map_city_alias (rows whose spelling changed)',     (SELECT COUNT(*) FROM (SELECT city AS c FROM stg_customers_master UNION ALL SELECT city FROM stg_customers_delta) x WHERE c COLLATE utf8mb4_0900_bin NOT IN (SELECT city COLLATE utf8mb4_0900_bin FROM map_city_alias))),
('DQ-55','dim_customer','State code / spelling -> full state name (rows changed)',                     (SELECT COUNT(*) FROM (SELECT state AS s FROM stg_customers_master UNION ALL SELECT state FROM stg_customers_delta) x WHERE s COLLATE utf8mb4_0900_bin NOT IN (SELECT state COLLATE utf8mb4_0900_bin FROM map_state))),
('DQ-56','dim_customer','Loyalty tier -> Platinum / Gold / Silver / None (rows changed)',               (SELECT COUNT(*) FROM (SELECT loyalty_tier AS t FROM stg_customers_master UNION ALL SELECT tier FROM stg_customers_delta) x WHERE t COLLATE utf8mb4_0900_bin NOT IN ('Platinum','Gold','Silver','None'))),
('DQ-57','dim_customer','Marketing opt-in -> 1 / 0 (rows changed)',                                   (SELECT COUNT(*) FROM (SELECT marketing_opt_in AS o FROM stg_customers_master UNION ALL SELECT opt_in FROM stg_customers_delta) x WHERE o COLLATE utf8mb4_0900_bin NOT IN ('1','0'))),
('DQ-58','dim_customer','Signup date parsed (dd-mm-yyyy layout)',                                      (SELECT COUNT(*) FROM (SELECT signup_date AS s FROM stg_customers_master UNION ALL SELECT signup_dt FROM stg_customers_delta) x WHERE s REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$')),
('DQ-59','dim_customer','Duplicate registrations linked: ids re-pointed to the earliest-signup master id', (SELECT COUNT(*) FROM dim_customer WHERE master_customer_id <> customer_id)),
('DQ-60','dim_customer','Placeholder e-mail ''na'' set to NULL (so it is not used to match customers)',  (SELECT COUNT(*) FROM (SELECT email AS e FROM stg_customers_master UNION ALL SELECT email FROM stg_customers_delta) x WHERE LOWER(TRIM(IFNULL(e,''))) = 'na')),
-- ---- products ------------------------------------------------------------------------------------------------
('DQ-61','dim_product','UPPER(TRIM(sku))',                                                             (SELECT COUNT(*) FROM stg_products WHERE sku COLLATE utf8mb4_0900_bin <> UPPER(TRIM(sku)))),
('DQ-62','dim_product','Price revisions: latest row kept, older rows in product_price_history',         (SELECT COUNT(*) FROM stg_products) - (SELECT COUNT(*) FROM dim_product)),
('DQ-63','dim_product','Category derived from the SKU code',                                            (SELECT COUNT(*) FROM stg_products WHERE category COLLATE utf8mb4_0900_bin NOT IN ('Electronics','Fashion','Home & Kitchen','Beauty & Personal Care','Grocery & Gourmet','Sports & Fitness','Books & Stationery','Toys & Baby'))),
('DQ-64','dim_product','Sub-category: canonical (most frequent) spelling',                             (SELECT COUNT(*) FROM stg_products s WHERE TRIM(s.sub_category) COLLATE utf8mb4_0900_bin NOT IN (SELECT sub_category COLLATE utf8mb4_0900_bin FROM dim_product))),
('DQ-65','dim_product','MRP: strip ₹ and commas',                                                      (SELECT COUNT(*) FROM stg_products WHERE mrp REGEXP '₹|,')),
('DQ-66','dim_product','Blank cost price kept NULL and flagged NO_COST',                               (SELECT COUNT(*) FROM dim_product WHERE dq_flag LIKE '%NO_COST%')),
('DQ-67','dim_product','Cost > MRP kept and flagged COST_GT_MRP',                                      (SELECT COUNT(*) FROM dim_product WHERE dq_flag LIKE '%COST_GT_MRP%')),
('DQ-68','dim_product','launch_date parsed (dd-mm-yyyy layout)',                                       (SELECT COUNT(*) FROM stg_products WHERE launch_date REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$')),
('DQ-69','dim_product','Status -> Active / Discontinued',                                              (SELECT COUNT(*) FROM stg_products WHERE status COLLATE utf8mb4_0900_bin NOT IN ('Active','Discontinued'))),
('DQ-70','dim_product','Blank brand kept NULL',                                                        (SELECT COUNT(*) FROM dim_product WHERE brand IS NULL)),
-- ---- returns -----------------------------------------------------------------------------------------------------
('DQ-71','fact_return','Delete blank rows',                                                            (SELECT COUNT(*) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) = '')),
('DQ-72','fact_return','Delete duplicate return_id rows (keep first)',                                  (SELECT COUNT(*) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '') - (SELECT COUNT(DISTINCT UPPER(TRIM(return_id))) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '')),
('DQ-73','fact_return','order_ref: strip ORD#, UPPER',                                                  (SELECT COUNT(*) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '' AND order_ref COLLATE utf8mb4_0900_bin NOT REGEXP '^KN[NSEW][0-9]{9}$')),
('DQ-74','fact_return','SKU -> KN-XX-0000',                                                            (SELECT COUNT(*) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '' AND sku COLLATE utf8mb4_0900_bin NOT REGEXP '^KN-[A-Z]{2}-[0-9]{4}$')),
('DQ-75','fact_return','return_date parsed (dd/mm/yyyy and dd-Mon-yyyy layouts)',                       (SELECT COUNT(*) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '' AND return_date NOT REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$')),
('DQ-76','fact_return','Free-text reason -> 6 standard reasons (rows changed)',                         (SELECT COUNT(*) FROM stg_returns WHERE return_reason COLLATE utf8mb4_0900_bin NOT IN ('Damaged in transit','Wrong item delivered','Size/fit issue','Quality not as expected','Changed mind','Late delivery'))),
('DQ-77','fact_return','refund_amt: strip ₹ and commas',                                               (SELECT COUNT(*) FROM stg_returns WHERE refund_amt REGEXP '₹|,')),
('DQ-78','fact_return','item_condition proper-cased',                                                  (SELECT COUNT(*) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '' AND item_condition COLLATE utf8mb4_0900_bin NOT IN ('Resaleable','Opened','Damaged'))),
-- ---- stores / targets --------------------------------------------------------------------------------------------------
('DQ-79','dim_store','Exclude QA test store',                                                          (SELECT COUNT(*) FROM stg_stores WHERE UPPER(TRIM(store_code)) = 'QA-TEST')),
('DQ-80','dim_store','Region letter / case -> North South East West',                                  (SELECT COUNT(*) FROM stg_stores WHERE region COLLATE utf8mb4_0900_bin NOT IN ('North','South','East','West') AND UPPER(TRIM(store_code)) <> 'QA-TEST')),
('DQ-81','dim_store','City alias -> canonical city',                                                   (SELECT COUNT(*) FROM stg_stores s JOIN dim_store d ON d.store_code = UPPER(TRIM(s.store_code)) WHERE s.city COLLATE utf8mb4_0900_bin <> d.city COLLATE utf8mb4_0900_bin)),
('DQ-82','dim_store','opened_on parsed (dd/mm/yyyy layout)',                                           (SELECT COUNT(*) FROM stg_stores WHERE opened_on REGEXP '^[0-9]{2}/')),
('DQ-83','fact_target','Unpivot 12 month columns, lakh -> rupees (rows produced)',                      (SELECT COUNT(*) FROM fact_target)),
-- ---- referential integrity (flag, do not delete) ------------------------------------------------------------------------------
('DQ-84','fact_order_line','Orphan customer ids (in no CRM file) kept and flagged ORPHAN_CUSTOMER (clean lines)',        (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%ORPHAN_CUSTOMER%')),
('DQ-85','fact_return','Orphan returns (order line not found) removed',                                (SELECT COUNT(DISTINCT UPPER(TRIM(return_id))) FROM stg_returns WHERE TRIM(IFNULL(return_id,'')) <> '') - (SELECT COUNT(*) FROM fact_return)),
('DQ-86','fact_order_line','Orphan customer id on one line of an order whose other lines carry a valid customer -> order customer used',
 (SELECT COUNT(*) FROM fact_order_line WHERE dq_flag LIKE '%CUSTOMER_FROM_ORDER%'));

DROP TABLE wrk_orders;            -- work table only needed for the rule log

SELECT dq_id, clean_table, rows_affected, rule FROM dq_rule_log ORDER BY rule_seq;
