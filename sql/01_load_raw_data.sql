/* ============================================================================
   KartNova Retail Analytics  |  01_load_raw_data.sql
   ----------------------------------------------------------------------------
   Loads every raw file into the staging tables created by 00_create_database.sql.

   BEFORE YOU RUN
   1. Allow LOCAL INFILE on the server (once, as an admin user):
        SET GLOBAL local_infile = 1;
   2. Allow it in the client:
        MySQL Workbench: Database > Manage Connections > your connection > Advanced >
        'Others' box: add the line  OPT_LOCAL_INFILE=1   then reconnect.
        mysql command line:  mysql --local-infile=1 -u root -p
   3. Find & Replace  C:/bootcamp/KartNova_Retail_Bootcamp_Kit  with the full path of YOUR kit folder.
      Use forward slashes, e.g.  D:/Training/KartNova_Retail_Bootcamp_Kit
   4. Day 1 task: create these three CSVs from the .xlsx sources (File > Save As >
      'CSV UTF-8 (Comma delimited)'), keeping ONLY the header row + data rows:
        outputs/staging_csv/customers_master.csv     (from raw_data/customers/*.xlsx, sheet CRM_Export)
        outputs/staging_csv/product_catalogue.csv    (from raw_data/products/*.xlsx, sheet Catalogue)
        outputs/staging_csv/regional_targets_wide.csv (from raw_data/reference/*.xlsx, sheet Targets,
                                                       region rows only - no 'Total' row)

   Generated from the files in raw_data/ - one LOAD statement per file.
   ========================================================================== */

USE kartnova;

TRUNCATE TABLE stg_orders;
TRUNCATE TABLE stg_customers_master;
TRUNCATE TABLE stg_customers_delta;
TRUNCATE TABLE stg_products;
TRUNCATE TABLE stg_returns;
TRUNCATE TABLE stg_stores;
TRUNCATE TABLE stg_targets_wide;

-- ---------------------------------------------------------------- ORDERS: NORTH (standard layout)
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-04.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-04', source_file = 'orders_north_2025-04.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-05.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-05', source_file = 'orders_north_2025-05.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-06.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-06', source_file = 'orders_north_2025-06.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-07.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-07', source_file = 'orders_north_2025-07.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-08.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-08', source_file = 'orders_north_2025-08.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-09.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-09', source_file = 'orders_north_2025-09.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-10.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-10', source_file = 'orders_north_2025-10.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-11.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-11', source_file = 'orders_north_2025-11.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2025-12.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2025-12', source_file = 'orders_north_2025-12.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2026-01.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2026-01', source_file = 'orders_north_2026-01.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2026-02.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2026-02', source_file = 'orders_north_2026-02.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/north/orders_north_2026-03.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'North', file_month = '2026-03', source_file = 'orders_north_2026-03.csv';

-- ---------------------------------------------------------------- ORDERS: SOUTH (different header order, UTF-8 BOM)
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_APR2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-04', source_file = 'SOUTH_SALES_EXPORT_APR2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_MAY2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-05', source_file = 'SOUTH_SALES_EXPORT_MAY2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_JUN2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-06', source_file = 'SOUTH_SALES_EXPORT_JUN2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_JUL2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-07', source_file = 'SOUTH_SALES_EXPORT_JUL2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_AUG2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-08', source_file = 'SOUTH_SALES_EXPORT_AUG2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_SEP2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-09', source_file = 'SOUTH_SALES_EXPORT_SEP2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_OCT2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-10', source_file = 'SOUTH_SALES_EXPORT_OCT2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_NOV2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-11', source_file = 'SOUTH_SALES_EXPORT_NOV2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_DEC2025.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2025-12', source_file = 'SOUTH_SALES_EXPORT_DEC2025.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_JAN2026.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2026-01', source_file = 'SOUTH_SALES_EXPORT_JAN2026.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_FEB2026.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2026-02', source_file = 'SOUTH_SALES_EXPORT_FEB2026.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/south/SOUTH_SALES_EXPORT_MAR2026.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, sku, product_name, quantity, unit_price, discount, shipping_fee, store_code, channel, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'South', file_month = '2026-03', source_file = 'SOUTH_SALES_EXPORT_MAR2026.csv';

-- ---------------------------------------------------------------- ORDERS: EAST (semicolon-separated, LF line endings)
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202504.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-04', source_file = 'kn_east_orders_202504.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202505.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-05', source_file = 'kn_east_orders_202505.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202506.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-06', source_file = 'kn_east_orders_202506.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202507.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-07', source_file = 'kn_east_orders_202507.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202508.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-08', source_file = 'kn_east_orders_202508.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202509.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-09', source_file = 'kn_east_orders_202509.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202510.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-10', source_file = 'kn_east_orders_202510.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202511.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-11', source_file = 'kn_east_orders_202511.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202512.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2025-12', source_file = 'kn_east_orders_202512.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202601.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2026-01', source_file = 'kn_east_orders_202601.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202602.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2026-02', source_file = 'kn_east_orders_202602.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/east/kn_east_orders_202603.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ';' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'East', file_month = '2026-03', source_file = 'kn_east_orders_202603.csv';

-- ---------------------------------------------------------------- ORDERS: WEST (standard layout)
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-04.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-04', source_file = 'orders_west_2025-04.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-05.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-05', source_file = 'orders_west_2025-05.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-06.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-06', source_file = 'orders_west_2025-06.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-07.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-07', source_file = 'orders_west_2025-07.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-08.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-08', source_file = 'orders_west_2025-08.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-09.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-09', source_file = 'orders_west_2025-09.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-10.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-10', source_file = 'orders_west_2025-10.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-11.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-11', source_file = 'orders_west_2025-11.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2025-12.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2025-12', source_file = 'orders_west_2025-12.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2026-01.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2026-01', source_file = 'orders_west_2026-01.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2026-02.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2026-02', source_file = 'orders_west_2026-02.csv';

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/orders/west/orders_west_2026-03.csv'
  INTO TABLE stg_orders
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (order_id, line_no, order_date, customer_id, store_code, channel, sku, product_name, quantity, unit_price, discount, shipping_fee, payment_mode, order_status, delivery_date, ship_pincode)
  SET region = 'West', file_month = '2026-03', source_file = 'orders_west_2026-03.csv';

-- ---------------------------------------------------------------- CUSTOMERS
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/outputs/staging_csv/customers_master.csv'
  INTO TABLE stg_customers_master
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (customer_id, customer_name, gender, date_of_birth, email, mobile, city, state, signup_date, loyalty_tier, marketing_opt_in);

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/customers/delta/crm_delta_2026Q1.csv'
  INTO TABLE stg_customers_delta
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (cust_id, name, gender, dob, email, phone, city, state, signup_dt, tier, opt_in, last_modified);

-- ---------------------------------------------------------------- PRODUCTS
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/outputs/staging_csv/product_catalogue.csv'
  INTO TABLE stg_products
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (sku, product_name, category, sub_category, brand, mrp, cost_price, launch_date, status, last_updated);

-- ---------------------------------------------------------------- RETURNS (pipe-delimited)
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/returns/returns_log_FY2025-26.txt'
  INTO TABLE stg_returns
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY '|' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\n'
  IGNORE 1 LINES
  (return_id, order_ref, sku, return_date, return_reason, refund_amt, item_condition, processed_by);

-- ---------------------------------------------------------------- REFERENCE
LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/raw_data/reference/stores_master.csv'
  INTO TABLE stg_stores
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (store_code, store_name, city, state, region, store_type, opened_on);

LOAD DATA LOCAL INFILE 'C:/bootcamp/KartNova_Retail_Bootcamp_Kit/outputs/staging_csv/regional_targets_wide.csv'
  INTO TABLE stg_targets_wide
  CHARACTER SET utf8mb4
  FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
  LINES TERMINATED BY '\r\n'
  IGNORE 1 LINES
  (region, apr_25, may_25, jun_25, jul_25, aug_25, sep_25, oct_25, nov_25, dec_25, jan_26, feb_26, mar_26, fy_total);

-- ---------------------------------------------------------------- LOAD CHECK
-- Compare with the expected staging counts below. A mismatch means a file was skipped,
-- loaded twice, or loaded with the wrong delimiter / line ending.
SELECT region, COUNT(DISTINCT source_file) AS files, COUNT(*) AS staged_rows
FROM stg_orders
GROUP BY region
ORDER BY region;

-- Expected stg_orders rows: East = 4,215, North = 6,824, South = 8,405, West = 7,734  (total 27,178, 12 files each)
-- Expected other tables: stg_customers_master = 6,368 (+4 if you kept the blank rows),
--   stg_customers_delta = 880, stg_products = 252, stg_returns = 1,426,
--   stg_stores = 17, stg_targets_wide = 4

SELECT 'stg_customers_master' AS staging_table, COUNT(*) AS staged_rows FROM stg_customers_master
UNION ALL SELECT 'stg_customers_delta', COUNT(*) FROM stg_customers_delta
UNION ALL SELECT 'stg_products', COUNT(*) FROM stg_products
UNION ALL SELECT 'stg_returns', COUNT(*) FROM stg_returns
UNION ALL SELECT 'stg_stores', COUNT(*) FROM stg_stores
UNION ALL SELECT 'stg_targets_wide', COUNT(*) FROM stg_targets_wide;

-- If MySQL reports 'Loading local data is disabled', repeat steps 1-2 above.
-- If Workbench shows 'Error Code: 2068', the client setting OPT_LOCAL_INFILE=1 is missing.
