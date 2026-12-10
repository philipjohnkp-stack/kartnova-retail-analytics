/* ============================================================================
   KartNova Retail Analytics  |  02_cleaning_TODO.sql
   ----------------------------------------------------------------------------
   Builds the CLEAN star schema from the staging tables.

     Section A  helper function fn_parse_date ............ GIVEN (study it)
     Section B  clean tables (target schema) ............. GIVEN
     Section C  map_city_alias + dim_store ............... WORKED EXAMPLE
     Section D  dim_date ................................. WORKED EXAMPLE
     Section E  dim_product .............................. TODO
     Section F  dim_customer ............................. TODO
     Section G  fact_order_line .......................... TODO (biggest task)
     Section H  fact_return .............................. TODO
     Section I  fact_target (unpivot) .................... TODO

   Rules: reference a cleaning-log ID in a comment for every rule (-- DQ-07 ...),
   never touch raw_data/, and re-run this whole script top-to-bottom to rebuild.
   Tip: the default collation is case-INsensitive, so SELECT DISTINCT hides
   'CHENNAI' vs 'Chennai'. To see every raw variant use:
        SELECT DISTINCT city COLLATE utf8mb4_bin FROM stg_customers_master;
   ========================================================================== */

USE kartnova;

/* ---------------------------------------------------------------------------
   A. HELPER: fn_parse_date(text, us_format)
   Recognises every date layout found in the raw files and returns a DATE.
   p_us_format = TRUE  -> treat nn/nn/nnnn as MM/DD/YYYY (you decide when!)
   If CREATE FUNCTION fails with error 1418, run once as admin:
        SET GLOBAL log_bin_trust_function_creators = 1;
   --------------------------------------------------------------------------- */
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

-- Quick self-test (expect 2025-10-31 on every row):
SELECT fn_parse_date('45961', FALSE) AS serial, fn_parse_date('2025-10-31', FALSE) AS iso,
       fn_parse_date('31-Oct-25', FALSE) AS dmon, fn_parse_date('31-10-2025', FALSE) AS dmy_dash,
       fn_parse_date('31/10/2025', FALSE) AS dmy, fn_parse_date('10/31/2025', TRUE) AS us;

/* ---------------------------------------------------------------------------
   B. CLEAN TABLES (target schema). No foreign keys yet: you will FIND orphans
      first (03_validation_checks.sql) and decide what to do with them.
   --------------------------------------------------------------------------- */
DROP TABLE IF EXISTS fact_target, fact_return, fact_order_line, dim_customer, dim_product, dim_store, dim_date, map_city_alias;

CREATE TABLE map_city_alias (
  alias   VARCHAR(40) PRIMARY KEY,     -- any spelling seen in the raw data (compared case-insensitively)
  city    VARCHAR(40) NOT NULL,        -- canonical city name
  region  VARCHAR(10) NOT NULL         -- sales region of that city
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
   C. WORKED EXAMPLE: city alias map + dim_store
   Pattern to copy: TRIM / UPPER for codes, a mapping table for spellings,
   CASE for small code lists, fn_parse_date for dates, WHERE to drop test rows.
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
  -- aliases found in stores_master.csv
  ('N. Delhi','New Delhi','North'), ('Bangalore','Bengaluru','South'), ('Calcutta','Kolkata','East'),
  ('BBSR','Bhubaneswar','East'), ('Amdavad','Ahmedabad','West');
  -- TODO (DQ-??): add the other aliases you find in the customer files, e.g. old city names and abbreviations.

INSERT INTO dim_store (store_code, store_name, city, state, region, store_type, opened_on)
SELECT
  UPPER(TRIM(s.store_code))                       AS store_code,   -- DQ-??: 'W-PUN-02 ' has a trailing space
  TRIM(s.store_name)                              AS store_name,
  COALESCE(m.city, TRIM(s.city))                  AS city,         -- DQ-??: city aliases / upper case
  TRIM(s.state)                                   AS state,
  CASE UPPER(LEFT(TRIM(s.region), 1))                              -- DQ-??: 'N', 'north', 'North'
       WHEN 'N' THEN 'North' WHEN 'S' THEN 'South'
       WHEN 'E' THEN 'East'  WHEN 'W' THEN 'West' END AS region,
  TRIM(s.store_type)                              AS store_type,
  fn_parse_date(s.opened_on, FALSE)               AS opened_on     -- DQ-??: mixed ISO and dd/mm/yyyy
FROM stg_stores AS s
LEFT JOIN map_city_alias AS m
       ON m.alias = TRIM(s.city)
WHERE UPPER(TRIM(s.store_code)) <> 'QA-TEST';                      -- DQ-??: QA test store

SELECT * FROM dim_store ORDER BY region, store_code;               -- expect 16 rows, no NULLs

/* ---------------------------------------------------------------------------
   D. WORKED EXAMPLE: dim_date with a recursive CTE (Indian fiscal year)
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
   E. TODO: dim_product  (expected: 240 rows)
   Hints
   - Normalise SKU: UPPER(TRIM(sku)). Some rows have trailing spaces or lower case.
   - A SKU can appear twice (price revision): keep the row with the latest last_updated.
       ROW_NUMBER() OVER (PARTITION BY <clean sku> ORDER BY fn_parse_date(last_updated, FALSE) DESC) = 1
   - MRP sometimes looks like '₹ 1,299.00': strip everything except digits and the dot, then CAST AS DECIMAL(10,2).
   - Category has many spellings: build the 8 canonical names from the SKU code (KN-EL- = Electronics ...)
     or with a mapping table like map_city_alias. Why is the SKU code the safer choice?
   - Look for cost_price > mrp and blank cost_price: decide a rule and set dq_flag (3 SKUs have no cost at all -
     how will that affect margin? Document it).
   - Keep the previous price rows too if you want to price-fill orders by date (optional table product_price_history).
   --------------------------------------------------------------------------- */
-- INSERT INTO dim_product (...)
-- WITH ranked AS ( ... )
-- SELECT ... FROM ranked WHERE rn = 1;


/* ---------------------------------------------------------------------------
   F. TODO: dim_customer  (expected: 7,150 customer IDs)
   Hints
   - Union the master (source = 'master') and the delta (source = 'delta'); for the same ID the delta wins
     (newer). The master also contains a few IDs exported twice.
   - Customer ID: 'c01234' -> 'C01234'.  Drop blank rows.
   - Name: TRIM, collapse double spaces (REGEXP_REPLACE(x, ' +', ' ')), remove 'Mr. '/'Ms. ', fix 'Sharma, Rahul'.
   - Gender -> 'Male' / 'Female' / 'Other' / 'Unknown'.  Tier -> Platinum / Gold / Silver / None ('Bronze' is a legacy tier).
   - Mobile: keep digits only, then the RIGHT 10 digits; valid only if it starts with 6-9 and has 10 digits.
   - Email: LOWER(TRIM()); invalid if it has no '@' -> NULL + dq_flag.
   - DOB: fn_parse_date(...). Two-digit years like '06/07/62' become 2062 - fix with DATE_SUB(..., INTERVAL 100 YEAR)
     when the result is in the future. '01-01-1900' is a placeholder, not a birthday.
   - City and region through map_city_alias (extend it first); state: full names (KA -> Karnataka ...).
   - Duplicate registrations: same email (case-insensitive) or same mobile under two IDs.
     Set master_customer_id = the EARLIEST signup ID for every member of the group.
   --------------------------------------------------------------------------- */


/* ---------------------------------------------------------------------------
   G. TODO: fact_order_line  (expected: 24,175 rows, 15,036 distinct orders)
   Suggested order of work - check the row count after every step:
     G1  Remove junk rows: blank lines, repeated header rows (order_id = 'order_id' / 'Order No'),
         footers ('--- End of export', '*** End of Report ***'), West 'TOTAL' rows, test orders
         (customer TEST001 / store QA-TEST).
     G2  Normalise text keys: order_id, store_code, sku (fix 'KNEL0012' -> 'KN-EL-0012' with
         REGEXP_REPLACE(x, '^KN([A-Z]{2})([0-9]{4})$', 'KN-$1-$2')), customer_id ('CUST-01234', 'C1234' -> 'C01234').
     G3  Dates: fn_parse_date(order_date, <is this a Pune row in an Aug-25..Jan-26 file?>). Same for delivery_date.
     G4  De-duplicate: one row per (order_id, line_no), keeping the LATEST file_month:
            ROW_NUMBER() OVER (PARTITION BY order_id, line_no ORDER BY file_month DESC, stg_id DESC) = 1
     G5  Numbers: quantity ('2 pcs', '-1', '0', ''), unit_price ('₹1,299', 'Rs. 1299', '1,299.00', ''),
         discount ('10%', '0.1', '10', '', '110%'), shipping ('Free', '₹49'; South repeats it on every line).
         Careful: stripping non-digits from 'Rs. 1299' leaves '.1299'!
     G6  Codes: channel (3 values), payment_mode (8 values), order_status (6 values).
     G7  Amounts: gross_amount, net_amount, cost_amount (join dim_product).
     G8  Flags, not deletes: delivery before order, delivery date on a cancelled line, orphan customer
         (an ID that exists in no CRM file), bulk quantity. Keep the rows - they are real sales.
   --------------------------------------------------------------------------- */


/* ---------------------------------------------------------------------------
   H. TODO: fact_return  (expected: 1,383 rows)
   Hints: drop blank and exact-duplicate rows; order_ref may look like 'ORD#KNS250400057' or lower case;
   map free-text reasons to the 6 standard reasons; refund like '₹1,043.10'; remove returns whose order
   line does not exist (log how many); flag return_date < order_date and refund > net_amount.
   Trap: ~100 orders contain the SAME SKU on two lines, so joining on (order_id, sku) can match twice.
   Use ROW_NUMBER() to keep exactly one line per return_id, or the primary key will reject the insert.
   --------------------------------------------------------------------------- */


/* ---------------------------------------------------------------------------
   I. TODO: fact_target  (expected: 48 rows = 4 regions x 12 months)
   Unpivot the wide table with UNION ALL, one SELECT per month, e.g.
     SELECT region, DATE('2025-04-01') AS month_start, CAST(REPLACE(apr_25, ',', '') AS DECIMAL(10,2)) FROM stg_targets_wide
     UNION ALL
     SELECT region, DATE('2025-05-01'), ... may_25 ...
   target_inr = target_lakh * 100000.  (Or unpivot in Power Query before export - but document which!)
   --------------------------------------------------------------------------- */
