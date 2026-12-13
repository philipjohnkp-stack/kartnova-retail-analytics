/* ============================================================================
   KartNova Retail Analytics  |  04_analysis_questions.sql
   ----------------------------------------------------------------------------
   18 core questions + 2 stretch. For each one:
     1) write the query below the question,
     2) paste a one-line INSIGHT with a number as a comment,
     3) note any Copilot help in docs/05_Copilot_Prompt_Log.md.
   Definitions are in docs/01_Project_Brief.md (net sales excludes Cancelled and RTO).

   Conventions used below
     - "Sale" line      = order_status NOT IN ('Cancelled', 'RTO')
     - Gross margin     = only lines WITH a cost (656 NO_COST lines are excluded from
                          margin KPIs but never from revenue - see cleaning log, DQ-66)
     - Customer         = COALESCE(master_customer_id, customer_id), so duplicate
                          registrations count as one person; guests (NULL id) excluded
     - East warehouse   = WH-KOL (each warehouse serves exactly one region)
   ========================================================================== */

USE kartnova;

/* ===== A. SALES PERFORMANCE ================================================ */

-- Q1. Headline KPIs for FY 2025-26: net sales (Rs lakh), orders, AOV, units, gross margin %.
--     WORKED EXAMPLE (margin % now computed on costed lines only - DQ-66)
SELECT
  ROUND(SUM(net_amount) / 1e5, 2)                                         AS net_sales_lakh,
  COUNT(DISTINCT order_id)                                                AS orders,
  ROUND(SUM(net_amount) / COUNT(DISTINCT order_id), 0)                    AS aov_inr,
  SUM(quantity)                                                           AS units,
  ROUND(100 * SUM(net_amount - cost_amount)
            / SUM(CASE WHEN cost_amount IS NOT NULL THEN net_amount END), 1) AS gross_margin_pct
FROM fact_order_line
WHERE order_status NOT IN ('Cancelled', 'RTO');
-- INSIGHT Q1: Net sales Rs 468.95 lakh from 14,141 orders (AOV Rs 3,316, 32,112 units); gross margin 19.7% on costed lines - the template formula showed 23.7% because it treated the 656 NO_COST lines as free.

-- Q2. Monthly net sales trend. Which month peaked, and by how much did it beat the average month?
--     (GROUP BY month_start via dim_date; compare with AVG() OVER ())
WITH m AS (
  SELECT d.month_start, SUM(f.net_amount) AS net
  FROM fact_order_line f
  JOIN dim_date d ON d.date_key = f.order_date
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
  GROUP BY d.month_start
)
SELECT
  DATE_FORMAT(month_start, '%b-%y')                       AS month,
  ROUND(net / 1e5, 2)                                     AS net_sales_lakh,
  ROUND(AVG(net) OVER () / 1e5, 2)                        AS avg_month_lakh,
  ROUND(net / AVG(net) OVER (), 2)                        AS x_avg_month,
  RANK() OVER (ORDER BY net DESC)                         AS rank_by_sales
FROM m
ORDER BY month_start;
-- INSIGHT Q2: Oct-25 (festive season) peaked at Rs 68.75 lakh, 1.76x the average month of Rs 39.08 lakh; May-25 was the low at Rs 27.67 lakh (0.71x).

-- Q3. Net sales by region, H1 (Apr-Sep) vs H2 (Oct-Mar). Which region grew fastest?
--     (conditional aggregation: SUM(CASE WHEN ... THEN net_amount END))
SELECT
  f.region,
  ROUND(SUM(CASE WHEN d.fiscal_month <= 6 THEN f.net_amount END) / 1e5, 2) AS h1_lakh,
  ROUND(SUM(CASE WHEN d.fiscal_month >  6 THEN f.net_amount END) / 1e5, 2) AS h2_lakh,
  ROUND(100 * (SUM(CASE WHEN d.fiscal_month > 6 THEN f.net_amount END)
             / SUM(CASE WHEN d.fiscal_month <= 6 THEN f.net_amount END) - 1), 1) AS h2_vs_h1_pct
FROM fact_order_line f
JOIN dim_date d ON d.date_key = f.order_date
WHERE f.order_status NOT IN ('Cancelled', 'RTO')
GROUP BY f.region
ORDER BY h2_vs_h1_pct DESC;
-- INSIGHT Q3: East grew fastest, +74.8% H2 vs H1 (Rs 24.72 -> 43.21 lakh); North grew slowest at +17.9%.

-- Q4. Target vs actual by region and month: achievement % using net sales AFTER refunds.
--     Which region missed target most often? (join fact_target; refunds from fact_return by order month)
WITH sales AS (
  SELECT f.region, d.month_start, SUM(f.net_amount) AS net
  FROM fact_order_line f
  JOIN dim_date d ON d.date_key = f.order_date
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
  GROUP BY f.region, d.month_start
),
refunds AS (
  SELECT f.region, d.month_start, SUM(r.refund_amount) AS refund
  FROM fact_return r
  JOIN fact_order_line f ON f.order_id = r.order_id AND f.line_no = r.line_no
  JOIN dim_date d        ON d.date_key = f.order_date
  GROUP BY f.region, d.month_start
),
ach AS (
  SELECT
    t.region, t.month_start, t.target_lakh,
    (s.net - COALESCE(rf.refund, 0)) / 1e5                         AS actual_lakh,
    100 * (s.net - COALESCE(rf.refund, 0)) / t.target_inr          AS achievement_pct
  FROM fact_target t
  JOIN sales s        ON s.region = t.region  AND s.month_start = t.month_start
  LEFT JOIN refunds rf ON rf.region = t.region AND rf.month_start = t.month_start
)
SELECT region, DATE_FORMAT(month_start, '%b-%y') AS month, target_lakh,
       ROUND(actual_lakh, 2) AS actual_after_refunds_lakh, ROUND(achievement_pct, 1) AS achievement_pct,
       IF(achievement_pct < 100, 'MISSED', 'met') AS status
FROM ach
ORDER BY region, month_start;

-- Q4b. Summary: months missed and full-year achievement per region (same CTEs as Q4)
WITH sales AS (
  SELECT f.region, d.month_start, SUM(f.net_amount) AS net
  FROM fact_order_line f
  JOIN dim_date d ON d.date_key = f.order_date
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
  GROUP BY f.region, d.month_start
),
refunds AS (
  SELECT f.region, d.month_start, SUM(r.refund_amount) AS refund
  FROM fact_return r
  JOIN fact_order_line f ON f.order_id = r.order_id AND f.line_no = r.line_no
  JOIN dim_date d        ON d.date_key = f.order_date
  GROUP BY f.region, d.month_start
),
ach AS (
  SELECT t.region, t.target_inr, s.net - COALESCE(rf.refund, 0) AS actual
  FROM fact_target t
  JOIN sales s        ON s.region = t.region  AND s.month_start = t.month_start
  LEFT JOIN refunds rf ON rf.region = t.region AND rf.month_start = t.month_start
)
SELECT region,
       SUM(actual < target_inr)                         AS months_missed,
       ROUND(SUM(target_inr) / 1e5, 1)                  AS fy_target_lakh,
       ROUND(SUM(actual) / 1e5, 1)                      AS fy_actual_after_refunds_lakh,
       ROUND(100 * SUM(actual) / SUM(target_inr), 1)    AS fy_achievement_pct
FROM ach
GROUP BY region
ORDER BY months_missed DESC;
-- INSIGHT Q4: North missed target in all 12 months (FY 90.3% of Rs 123.7 lakh); East met all 12 (108.1%); West missed 10 months but finished at 103.7% thanks to Oct-Nov (125.6%, 118.7%).

-- Q5. Channel mix (% of net sales) by fiscal quarter. Is the App growing?
SELECT
  d.fiscal_quarter,
  f.channel,
  ROUND(SUM(f.net_amount) / 1e5, 2)                                                   AS net_sales_lakh,
  ROUND(100 * SUM(f.net_amount) / SUM(SUM(f.net_amount)) OVER (PARTITION BY d.fiscal_quarter), 1) AS share_pct
FROM fact_order_line f
JOIN dim_date d ON d.date_key = f.order_date
WHERE f.order_status NOT IN ('Cancelled', 'RTO')
GROUP BY d.fiscal_quarter, f.channel
ORDER BY d.fiscal_quarter, f.channel;
-- INSIGHT Q5: Yes - App share rose from 33.0% in Q1 to 43.6% in Q4 (+10.6 pts), overtaking Website (43.2% -> 37.9%); Store slipped to 18.4% in Q4.

/* ===== B. PRODUCTS, DISCOUNTS & MARGIN ===================================== */

-- Q6. Top 10 SKUs by net sales, and top 10 by units. How many appear in both lists?
WITH s AS (
  SELECT sku, SUM(net_amount) AS net, SUM(quantity) AS units
  FROM fact_order_line
  WHERE order_status NOT IN ('Cancelled', 'RTO')
  GROUP BY sku
),
r AS (
  SELECT s.*,
         RANK() OVER (ORDER BY net   DESC) AS rank_net,
         RANK() OVER (ORDER BY units DESC) AS rank_units
  FROM s
)
SELECT r.sku, p.product_name, p.category,
       ROUND(r.net / 1e5, 2) AS net_sales_lakh, r.units, r.rank_net, r.rank_units,
       IF(r.rank_net <= 10 AND r.rank_units <= 10, 'BOTH', '')                     AS in_both,
       SUM(r.rank_net <= 10 AND r.rank_units <= 10) OVER ()                        AS skus_in_both
FROM r
JOIN dim_product p ON p.sku = r.sku
WHERE r.rank_net <= 10 OR r.rank_units <= 10
ORDER BY r.rank_net;
-- INSIGHT Q6: Only 4 SKUs are in both top-10 lists (Voltix Fit 3 Smartwatch, UrbanThread Skinny Jeans and Blazer, Kavya Sandwich Maker); the No.1 revenue SKU, Zentro A15 5G 256GB (Rs 34.01 lakh), sold just 170 units.

-- Q7. Category net sales, gross margin and margin %. Where do we actually make money?
SELECT
  p.category,
  ROUND(SUM(f.net_amount) / 1e5, 2)                                                    AS net_sales_lakh,
  ROUND(SUM(f.net_amount - f.cost_amount) / 1e5, 2)                                    AS gross_margin_lakh,
  ROUND(100 * SUM(f.net_amount - f.cost_amount)
            / SUM(CASE WHEN f.cost_amount IS NOT NULL THEN f.net_amount END), 1)       AS margin_pct,
  ROUND(100 * SUM(f.net_amount - f.cost_amount)
            / SUM(SUM(f.net_amount - f.cost_amount)) OVER (), 1)                       AS share_of_margin_pct
FROM fact_order_line f
JOIN dim_product p ON p.sku = f.sku
WHERE f.order_status NOT IN ('Cancelled', 'RTO')
GROUP BY p.category
ORDER BY gross_margin_lakh DESC;
-- INSIGHT Q7: Fashion earns 45.8% of all gross margin (Rs 40.07 lakh at 41.4%), while Electronics brings 39.5% of net sales (Rs 185.3 lakh) but only a 4.1% margin.

-- Q8. Order lines sold BELOW cost (net_amount < cost_amount): count and loss by category and month.
WITH below AS (
  SELECT p.category, d.month_start,
         COUNT(*)                            AS line_count,
         SUM(f.cost_amount - f.net_amount)   AS loss
  FROM fact_order_line f
  JOIN dim_product p ON p.sku = f.sku
  JOIN dim_date d    ON d.date_key = f.order_date
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
    AND f.cost_amount IS NOT NULL
    AND f.net_amount < f.cost_amount
  GROUP BY p.category, d.month_start
)
SELECT category, DATE_FORMAT(month_start, '%b-%y') AS month, line_count, ROUND(loss) AS loss_inr
FROM below
ORDER BY category, month_start;

-- Q8b. Summary by category, with each category's worst month
WITH below AS (
  SELECT p.category, d.month_start, COUNT(*) AS line_count, SUM(f.cost_amount - f.net_amount) AS loss
  FROM fact_order_line f
  JOIN dim_product p ON p.sku = f.sku
  JOIN dim_date d    ON d.date_key = f.order_date
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
    AND f.cost_amount IS NOT NULL
    AND f.net_amount < f.cost_amount
  GROUP BY p.category, d.month_start
),
ranked AS (
  SELECT below.*, ROW_NUMBER() OVER (PARTITION BY category ORDER BY loss DESC) AS rn FROM below
)
SELECT category,
       SUM(line_count)                                                   AS lines_below_cost,
       ROUND(SUM(loss))                                             AS loss_inr,
       ROUND(100 * SUM(loss) / SUM(SUM(loss)) OVER (), 1)           AS share_of_loss_pct,
       MAX(CASE WHEN rn = 1 THEN DATE_FORMAT(month_start, '%b-%y') END) AS worst_month
FROM ranked
GROUP BY category
ORDER BY loss_inr DESC;
-- INSIGHT Q8: 2,266 lines were sold below cost, losing Rs 5.87 lakh; Electronics is 84.9% of that loss (Rs 4.98 lakh), Rs 2.74 lakh of it in Oct-25 alone.

-- Q9. Discount bands (0, 1-10, 11-20, 21-30, 31-40, 41+) vs gross margin %. Where does margin turn negative?
SELECT
  CASE WHEN discount_pct = 0  THEN '0'
       WHEN discount_pct <= 10 THEN '01-10'
       WHEN discount_pct <= 20 THEN '11-20'
       WHEN discount_pct <= 30 THEN '21-30'
       WHEN discount_pct <= 40 THEN '31-40'
       ELSE '41+' END                                                                AS discount_band,
  COUNT(*)                                                                           AS line_count,
  ROUND(SUM(net_amount) / 1e5, 2)                                                    AS net_sales_lakh,
  ROUND(SUM(net_amount - cost_amount) / 1e5, 2)                                      AS gross_margin_lakh,
  ROUND(100 * SUM(net_amount - cost_amount)
            / SUM(CASE WHEN cost_amount IS NOT NULL THEN net_amount END), 1)         AS margin_pct
FROM fact_order_line
WHERE order_status NOT IN ('Cancelled', 'RTO')
GROUP BY discount_band
ORDER BY discount_band;
-- INSIGHT Q9: Margin turns negative in the 21-30% band (-1.9%) and collapses to -34.0% above 40%; undiscounted lines earn 26.2%.

/* ===== C. CUSTOMERS ======================================================== */

-- Q10. Pareto: what share of net sales comes from the top 10% of customers? (NTILE(10) on customer revenue;
--      use master_customer_id so duplicate registrations count as one person; exclude guests)
WITH person AS (
  SELECT COALESCE(c.master_customer_id, f.customer_id) AS person_id, SUM(f.net_amount) AS net
  FROM fact_order_line f
  LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
    AND f.customer_id IS NOT NULL
  GROUP BY person_id
),
decile AS (
  SELECT person_id, net, NTILE(10) OVER (ORDER BY net DESC) AS decile FROM person
)
SELECT decile,
       COUNT(*)                                             AS customers,
       ROUND(SUM(net) / 1e5, 2)                             AS net_sales_lakh,
       ROUND(100 * SUM(net) / SUM(SUM(net)) OVER (), 1)     AS share_pct,
       ROUND(100 * SUM(SUM(net)) OVER (ORDER BY decile) / SUM(SUM(net)) OVER (), 1) AS cumulative_pct
FROM decile
GROUP BY decile
ORDER BY decile;
-- INSIGHT Q10: The top 10% of customers (473 people) generate 41.7% of customer net sales (Rs 189.09 lakh); the top 30% generate 72.6%.

-- Q11. Loyalty tiers: customers, orders per customer, AOV and share of net sales per tier.
--      (tier taken from the master record; guests and orphan IDs shown separately)
WITH sale_lines AS (
  SELECT
    f.order_id, f.net_amount,
    CASE WHEN f.customer_id IS NULL THEN NULL
         ELSE COALESCE(c.master_customer_id, f.customer_id) END              AS person_id,
    CASE WHEN f.customer_id IS NULL THEN 'Guest'
         WHEN m.customer_id IS NULL THEN 'Unknown (orphan ID)'
         ELSE m.loyalty_tier END                                              AS tier
  FROM fact_order_line f
  LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
  LEFT JOIN dim_customer m ON m.customer_id = COALESCE(c.master_customer_id, f.customer_id)
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
)
SELECT
  tier,
  COUNT(DISTINCT person_id)                                            AS customers,
  COUNT(DISTINCT order_id)                                             AS orders,
  ROUND(COUNT(DISTINCT order_id) / NULLIF(COUNT(DISTINCT person_id), 0), 2) AS orders_per_customer,
  ROUND(SUM(net_amount) / COUNT(DISTINCT order_id))                    AS aov_inr,
  ROUND(SUM(net_amount) / 1e5, 2)                                      AS net_sales_lakh,
  ROUND(100 * SUM(net_amount) / SUM(SUM(net_amount)) OVER (), 1)       AS share_pct
FROM sale_lines
GROUP BY tier
ORDER BY FIELD(tier, 'Platinum', 'Gold', 'Silver', 'None', 'Unknown (orphan ID)', 'Guest');
-- INSIGHT Q11: Platinum members order 7.47 times a year vs 1.93 for non-members, but AOV is flat (Rs 3,172-3,431) - tiers drive frequency, not basket size; Silver is the largest revenue tier at 28.9%.

-- Q12. Repeat purchase rate: % of customers with 2+ orders in the year.
WITH person_orders AS (
  SELECT COALESCE(c.master_customer_id, f.customer_id) AS person_id, f.order_id
  FROM fact_order_line f
  LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
    AND f.customer_id IS NOT NULL
)
SELECT
  (SELECT COUNT(DISTINCT person_id) FROM person_orders)                    AS customers,
  COUNT(*)                                                                 AS repeat_customers,
  ROUND(100 * COUNT(*) / (SELECT COUNT(DISTINCT person_id) FROM person_orders), 1) AS repeat_rate_pct
FROM (
  SELECT person_id
  FROM person_orders
  GROUP BY person_id
  HAVING COUNT(DISTINCT order_id) >= 2
) repeaters;
-- INSIGHT Q12: 62.7% of customers (2,959 of 4,721 people, after merging duplicate IDs) bought 2+ times in FY25-26.

-- Q13. New customers per month (month of FIRST order) by region.
--      (region = region of the customer's first order; FY25-26 is the first year of data,
--       so April includes everyone who was already a customer)
WITH firsts AS (
  SELECT COALESCE(c.master_customer_id, f.customer_id) AS person_id, f.order_date, f.region,
         ROW_NUMBER() OVER (PARTITION BY COALESCE(c.master_customer_id, f.customer_id)
                            ORDER BY f.order_date, f.order_id) AS rn
  FROM fact_order_line f
  LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
    AND f.customer_id IS NOT NULL
)
SELECT
  DATE_FORMAT(d.month_start, '%b-%y')       AS first_order_month,
  SUM(x.region = 'North')                   AS north,
  SUM(x.region = 'South')                   AS south,
  SUM(x.region = 'East')                    AS east,
  SUM(x.region = 'West')                    AS west,
  COUNT(*)                                  AS total_new
FROM firsts x
JOIN dim_date d ON d.date_key = x.order_date
WHERE x.rn = 1
GROUP BY d.month_start
ORDER BY d.month_start;
-- INSIGHT Q13: New customers fell from 764 in Apr-25 (inflated - includes existing customers) to 175 in Feb-26; Oct-25 was the only spike (543), and East's best month (95).

/* ===== D. RETURNS, DELIVERY & PAYMENTS ===================================== */

-- Q14. Return rate by category (returned lines / delivered online lines) and the top 2 reasons per category.
--      (delivered online lines = App/Website lines with status Delivered or Returned)
WITH delivered AS (
  SELECT p.category, COUNT(*) AS delivered_lines
  FROM fact_order_line f
  JOIN dim_product p ON p.sku = f.sku
  WHERE f.channel IN ('App', 'Website')
    AND f.order_status IN ('Delivered', 'Returned')
  GROUP BY p.category
),
reasons AS (
  SELECT p.category, r.return_reason, COUNT(*) AS n,
         ROW_NUMBER() OVER (PARTITION BY p.category ORDER BY COUNT(*) DESC, r.return_reason) AS rn
  FROM fact_return r
  JOIN fact_order_line f ON f.order_id = r.order_id AND f.line_no = r.line_no
  JOIN dim_product p     ON p.sku = f.sku
  GROUP BY p.category, r.return_reason
)
SELECT
  d.category,
  SUM(rs.n)                                                              AS returned_lines,
  d.delivered_lines,
  ROUND(100 * SUM(rs.n) / d.delivered_lines, 1)                          AS return_rate_pct,
  MAX(CASE WHEN rs.rn = 1 THEN CONCAT(rs.return_reason, ' (', rs.n, ')') END) AS top_reason_1,
  MAX(CASE WHEN rs.rn = 2 THEN CONCAT(rs.return_reason, ' (', rs.n, ')') END) AS top_reason_2
FROM delivered d
JOIN reasons rs ON rs.category = d.category
GROUP BY d.category, d.delivered_lines
ORDER BY return_rate_pct DESC;
-- INSIGHT Q14: Fashion returns 19.5% of delivered online lines (760 of 3,893), 2.5x the next category (Sports 7.7%), and 466 of those (61%) are Size/fit issues.

-- Q15. Return reasons by warehouse. Is 'Damaged in transit' really worse in the East? By how much?
--      (WH-KOL serves the East)
SELECT
  warehouse,
  COUNT(*)                                                       AS returns,
  SUM(return_reason = 'Size/fit issue')                          AS size_fit,
  SUM(return_reason = 'Quality not as expected')                 AS quality,
  SUM(return_reason = 'Damaged in transit')                      AS damaged,
  SUM(return_reason = 'Changed mind')                            AS changed_mind,
  SUM(return_reason = 'Wrong item delivered')                    AS wrong_item,
  SUM(return_reason = 'Late delivery')                           AS late,
  ROUND(100 * SUM(return_reason = 'Damaged in transit') / COUNT(*), 1) AS damaged_pct_of_returns
FROM fact_return
GROUP BY warehouse
ORDER BY damaged_pct_of_returns DESC;

-- Q15b. Damaged-in-transit per 100 delivered online lines: East vs rest of India
SELECT
  IF(f.region = 'East', 'East (WH-KOL)', 'Rest (BLR/DEL/MUM)')                    AS area,
  COUNT(*)                                                                        AS delivered_online_lines,
  COUNT(r.return_id)                                                              AS returns,
  SUM(r.return_reason = 'Damaged in transit')                                     AS damaged,
  ROUND(100 * SUM(r.return_reason = 'Damaged in transit') / COUNT(*), 2)          AS damaged_per_100_lines,
  ROUND(100 * SUM(r.return_reason = 'Damaged in transit') / COUNT(r.return_id), 1) AS damaged_pct_of_returns
FROM fact_order_line f
LEFT JOIN fact_return r ON r.order_id = f.order_id AND r.line_no = f.line_no
WHERE f.channel IN ('App', 'Website')
  AND f.order_status IN ('Delivered', 'Returned')
GROUP BY area;
-- INSIGHT Q15: Yes - Damaged in transit is 3.41 per 100 delivered online lines in the East vs 0.94 elsewhere (3.6x), and 29.8% of WH-KOL returns vs about 13% at the other warehouses.

-- Q16. Cancellation + RTO rate by payment mode (online orders only). What does COD cost in lost net sales?
SELECT
  payment_mode,
  COUNT(*)                                                                         AS line_count,
  ROUND(100 * SUM(order_status = 'Cancelled') / COUNT(*), 1)                       AS cancel_pct,
  ROUND(100 * SUM(order_status = 'RTO') / COUNT(*), 1)                             AS rto_pct,
  ROUND(100 * SUM(order_status IN ('Cancelled', 'RTO')) / COUNT(*), 1)             AS cancel_plus_rto_pct,
  ROUND(SUM(CASE WHEN order_status IN ('Cancelled', 'RTO') THEN net_amount END) / 1e5, 2) AS lost_net_sales_lakh
FROM fact_order_line
WHERE channel IN ('App', 'Website')
GROUP BY payment_mode
ORDER BY cancel_plus_rto_pct DESC;

-- Q16b. Cost of COD: lost value on COD lines vs what it would be at the prepaid failure rate
WITH x AS (
  SELECT
    payment_mode = 'COD'                                                       AS is_cod,
    SUM(net_amount)                                                            AS value_all,
    SUM(CASE WHEN order_status IN ('Cancelled', 'RTO') THEN net_amount END)    AS value_lost
  FROM fact_order_line
  WHERE channel IN ('App', 'Website')
  GROUP BY is_cod
)
SELECT
  ROUND(100 * cod.value_lost / cod.value_all, 1)                               AS cod_lost_pct_of_value,
  ROUND(100 * pre.value_lost / pre.value_all, 1)                               AS prepaid_lost_pct_of_value,
  ROUND(cod.value_lost / 1e5, 2)                                               AS cod_lost_lakh,
  ROUND((cod.value_lost - cod.value_all * pre.value_lost / pre.value_all) / 1e5, 2) AS cod_excess_loss_lakh
FROM x cod
JOIN x pre ON cod.is_cod = 1 AND pre.is_cod = 0;
-- INSIGHT Q16: COD fails on 18.8% of online lines (8.3% cancelled + 10.5% RTO) vs 3.4-5.8% for prepaid modes; COD lost Rs 12.88 lakh, Rs 10.1 lakh more than at the prepaid failure rate.

-- Q17. Average delivery days (online, delivered) by region and channel. Which region is slowest?
--      (excludes 57 lines flagged DELIVERY_BEFORE_ORDER where delivery_date < order_date)
SELECT
  region,
  ROUND(AVG(CASE WHEN channel = 'App'     THEN DATEDIFF(delivery_date, order_date) END), 2) AS app_days,
  ROUND(AVG(CASE WHEN channel = 'Website' THEN DATEDIFF(delivery_date, order_date) END), 2) AS website_days,
  ROUND(AVG(DATEDIFF(delivery_date, order_date)), 2)                                        AS all_online_days,
  COUNT(*)                                                                                  AS line_count
FROM fact_order_line
WHERE channel IN ('App', 'Website')
  AND order_status IN ('Delivered', 'Returned')
  AND delivery_date >= order_date
GROUP BY region
ORDER BY all_online_days DESC;
-- INSIGHT Q17: East is slowest at 6.10 days vs about 4.1 days in every other region (~49% longer); channel makes no difference (App 6.13 vs Website 6.07 in the East).

-- Q18. Refunds as % of net sales by region.
WITH sales AS (
  SELECT region, SUM(net_amount) AS net
  FROM fact_order_line
  WHERE order_status NOT IN ('Cancelled', 'RTO')
  GROUP BY region
),
refunds AS (
  SELECT f.region, COUNT(*) AS returns, SUM(r.refund_amount) AS refund
  FROM fact_return r
  JOIN fact_order_line f ON f.order_id = r.order_id AND f.line_no = r.line_no
  GROUP BY f.region
)
SELECT s.region,
       ROUND(s.net / 1e5, 2)                AS net_sales_lakh,
       rf.returns,
       ROUND(rf.refund / 1e5, 2)            AS refunds_lakh,
       ROUND(100 * rf.refund / s.net, 2)    AS refunds_pct_of_net_sales
FROM sales s
JOIN refunds rf ON rf.region = s.region
ORDER BY refunds_pct_of_net_sales DESC;
-- INSIGHT Q18: East refunds equal 10.33% of its net sales (Rs 7.02 lakh), nearly double West's 5.23%; across India refunds are Rs 30.35 lakh, 6.5% of net sales.

/* ===== E. STRETCH ========================================================== */

-- Q19. Month-over-month growth % with LAG() and a 3-month moving average with AVG() OVER (ROWS 2 PRECEDING).
WITH m AS (
  SELECT d.month_start, SUM(f.net_amount) AS net
  FROM fact_order_line f
  JOIN dim_date d ON d.date_key = f.order_date
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
  GROUP BY d.month_start
)
SELECT
  DATE_FORMAT(month_start, '%b-%y')                                                         AS month,
  ROUND(net / 1e5, 2)                                                                       AS net_sales_lakh,
  ROUND(100 * (net / LAG(net) OVER (ORDER BY month_start) - 1), 1)                          AS mom_growth_pct,
  ROUND(AVG(net) OVER (ORDER BY month_start ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) / 1e5, 2) AS moving_avg_3m_lakh
FROM m
ORDER BY month_start;
-- INSIGHT Q19: Oct-25 jumped +107.5% MoM, then fell -31.5% in Nov; the 3-month average peaked at Rs 52.53 lakh in Dec-25 and settled at Rs 38.64 lakh by Mar-26, 25% above Jun-25 (Rs 30.82 lakh).

-- Q20. RFM segmentation: recency (days since last order on 31-Mar-2026), frequency, monetary;
--      NTILE(5) each, then label segments (Champions, Loyal, At risk, Lost ...).
WITH person AS (
  SELECT
    COALESCE(c.master_customer_id, f.customer_id)       AS person_id,
    DATEDIFF('2026-03-31', MAX(f.order_date))           AS recency_days,
    COUNT(DISTINCT f.order_id)                          AS frequency,
    SUM(f.net_amount)                                   AS monetary
  FROM fact_order_line f
  LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
  WHERE f.order_status NOT IN ('Cancelled', 'RTO')
    AND f.customer_id IS NOT NULL
  GROUP BY person_id
),
scored AS (
  SELECT person.*,
         NTILE(5) OVER (ORDER BY recency_days DESC) AS r,   -- 5 = most recent
         NTILE(5) OVER (ORDER BY frequency, monetary) AS f, -- 5 = most orders
         NTILE(5) OVER (ORDER BY monetary)          AS m    -- 5 = highest spend
  FROM person
),
segmented AS (
  SELECT scored.*,
         CASE WHEN r >= 4 AND f >= 4 AND m >= 4 THEN '1 Champions'
              WHEN r >= 3 AND f >= 3             THEN '2 Loyal'
              WHEN r >= 4 AND f <= 2             THEN '3 New / promising'
              WHEN r <= 2 AND f >= 3             THEN '4 At risk'
              WHEN r <= 2 AND f <= 2             THEN '6 Lost'
              ELSE                                    '5 Needs attention' END AS segment
  FROM scored
)
SELECT
  segment,
  COUNT(*)                                                  AS customers,
  ROUND(AVG(recency_days))                                  AS avg_recency_days,
  ROUND(AVG(frequency), 2)                                  AS avg_orders,
  ROUND(AVG(monetary))                                      AS avg_spend_inr,
  ROUND(SUM(monetary) / 1e5, 2)                             AS net_sales_lakh,
  ROUND(100 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS share_pct
FROM segmented
GROUP BY segment
ORDER BY segment;
-- INSIGHT Q20: 866 Champions (18% of customers) drive 45.5% of customer net sales; 813 At-risk customers (avg 180 days since last order) hold Rs 79.75 lakh (17.6%) - the win-back priority.
