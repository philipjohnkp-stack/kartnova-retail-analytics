/* ============================================================================
   KartNova Retail Analytics  |  00_create_database.sql
   ----------------------------------------------------------------------------
   Creates the `kartnova` database and the STAGING tables.
   Staging = raw text exactly as it appears in the files. Every column is
   VARCHAR on purpose: we load first, then clean with SQL (02_cleaning_TODO.sql).
   Target: MySQL 8.x (tested on 8.4).  Safe to re-run.
   ========================================================================== */

CREATE DATABASE IF NOT EXISTS kartnova
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;

USE kartnova;

-- ---------------------------------------------------------------------------
-- Orders: all four regions land in ONE table. The load script maps South's
-- different header order onto these columns and stamps region/file_month.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS stg_orders;
CREATE TABLE stg_orders (
  stg_id         INT AUTO_INCREMENT PRIMARY KEY,
  order_id       VARCHAR(60),
  line_no        VARCHAR(20),
  order_date     VARCHAR(30),
  customer_id    VARCHAR(30),
  store_code     VARCHAR(20),
  channel        VARCHAR(30),
  sku            VARCHAR(30),
  product_name   VARCHAR(150),
  quantity       VARCHAR(20),
  unit_price     VARCHAR(30),
  discount       VARCHAR(20),
  shipping_fee   VARCHAR(20),
  payment_mode   VARCHAR(40),
  order_status   VARCHAR(40),
  delivery_date  VARCHAR(30),
  ship_pincode   VARCHAR(20),
  region         VARCHAR(10),
  file_month     CHAR(7),          -- 'YYYY-MM' of the export file (used for de-duplication)
  source_file    VARCHAR(60),
  loaded_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Customers: full CRM export (from your CSV copy of the .xlsx) ...
DROP TABLE IF EXISTS stg_customers_master;
CREATE TABLE stg_customers_master (
  stg_id            INT AUTO_INCREMENT PRIMARY KEY,
  customer_id       VARCHAR(30),
  customer_name     VARCHAR(120),
  gender            VARCHAR(30),
  date_of_birth     VARCHAR(30),
  email             VARCHAR(120),
  mobile            VARCHAR(30),
  city              VARCHAR(60),
  state             VARCHAR(60),
  signup_date       VARCHAR(30),
  loyalty_tier      VARCHAR(30),
  marketing_opt_in  VARCHAR(10)
);

-- ... and the Q1 2026 delta (new sign-ups + profile updates)
DROP TABLE IF EXISTS stg_customers_delta;
CREATE TABLE stg_customers_delta (
  stg_id         INT AUTO_INCREMENT PRIMARY KEY,
  cust_id        VARCHAR(30),
  name           VARCHAR(120),
  gender         VARCHAR(30),
  dob            VARCHAR(30),
  email          VARCHAR(120),
  phone          VARCHAR(30),
  city           VARCHAR(60),
  state          VARCHAR(60),
  signup_dt      VARCHAR(30),
  tier           VARCHAR(30),
  opt_in         VARCHAR(10),
  last_modified  VARCHAR(30)
);

DROP TABLE IF EXISTS stg_products;
CREATE TABLE stg_products (
  stg_id        INT AUTO_INCREMENT PRIMARY KEY,
  sku           VARCHAR(30),
  product_name  VARCHAR(150),
  category      VARCHAR(60),
  sub_category  VARCHAR(60),
  brand         VARCHAR(60),
  mrp           VARCHAR(30),
  cost_price    VARCHAR(30),
  launch_date   VARCHAR(30),
  status        VARCHAR(30),
  last_updated  VARCHAR(30)
);

DROP TABLE IF EXISTS stg_returns;
CREATE TABLE stg_returns (
  stg_id          INT AUTO_INCREMENT PRIMARY KEY,
  return_id       VARCHAR(30),
  order_ref       VARCHAR(60),
  sku             VARCHAR(30),
  return_date     VARCHAR(30),
  return_reason   VARCHAR(80),
  refund_amt      VARCHAR(30),
  item_condition  VARCHAR(30),
  processed_by    VARCHAR(20)
);

DROP TABLE IF EXISTS stg_stores;
CREATE TABLE stg_stores (
  stg_id      INT AUTO_INCREMENT PRIMARY KEY,
  store_code  VARCHAR(20),
  store_name  VARCHAR(80),
  city        VARCHAR(60),
  state       VARCHAR(60),
  region      VARCHAR(20),
  store_type  VARCHAR(30),
  opened_on   VARCHAR(30)
);

-- Targets arrive WIDE (one column per month, values in Rs lakh). You will unpivot them in 02.
DROP TABLE IF EXISTS stg_targets_wide;
CREATE TABLE stg_targets_wide (
  region    VARCHAR(20),
  apr_25    VARCHAR(20), may_25 VARCHAR(20), jun_25 VARCHAR(20),
  jul_25    VARCHAR(20), aug_25 VARCHAR(20), sep_25 VARCHAR(20),
  oct_25    VARCHAR(20), nov_25 VARCHAR(20), dec_25 VARCHAR(20),
  jan_26    VARCHAR(20), feb_26 VARCHAR(20), mar_26 VARCHAR(20),
  fy_total  VARCHAR(20)
);

SELECT 'Staging tables created. Next: 01_load_raw_data.sql' AS next_step;
