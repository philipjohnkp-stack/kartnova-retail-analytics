/* ============================================================================
   KartNova Retail Analytics  |  04_analysis_questions.sql
   ----------------------------------------------------------------------------
   18 core questions + 2 stretch. For each one:
     1) write the query below the question,
     2) paste a one-line INSIGHT with a number as a comment,
     3) note any Copilot help in docs/05_Copilot_Prompt_Log.md.
   Definitions are in docs/01_Project_Brief.md (net sales excludes Cancelled and RTO).
   ========================================================================== */

USE kartnova;

/* ===== A. SALES PERFORMANCE ================================================ */

-- Q1. Headline KPIs for FY 2025-26: net sales (Rs lakh), orders, AOV, units, gross margin %.
--     WORKED EXAMPLE
SELECT
  ROUND(SUM(net_amount) / 1e5, 2)                                         AS net_sales_lakh,
  COUNT(DISTINCT order_id)                                                AS orders,
  ROUND(SUM(net_amount) / COUNT(DISTINCT order_id), 0)                    AS aov_inr,
  SUM(quantity)                                                           AS units,
  ROUND(100 * (SUM(net_amount) - SUM(cost_amount)) / SUM(net_amount), 1) AS gross_margin_pct
FROM fact_order_line
WHERE order_status NOT IN ('Cancelled', 'RTO');
-- INSIGHT: ...

-- Q2. Monthly net sales trend. Which month peaked, and by how much did it beat the average month?
--     (GROUP BY month_start via dim_date; compare with AVG() OVER ())

-- Q3. Net sales by region, H1 (Apr-Sep) vs H2 (Oct-Mar). Which region grew fastest?
--     (conditional aggregation: SUM(CASE WHEN ... THEN net_amount END))

-- Q4. Target vs actual by region and month: achievement % using net sales AFTER refunds.
--     Which region missed target most often? (join fact_target; refunds from fact_return by order month)

-- Q5. Channel mix (% of net sales) by fiscal quarter. Is the App growing?

/* ===== B. PRODUCTS, DISCOUNTS & MARGIN ===================================== */

-- Q6. Top 10 SKUs by net sales, and top 10 by units. How many appear in both lists?

-- Q7. Category net sales, gross margin and margin %. Where do we actually make money?

-- Q8. Order lines sold BELOW cost (net_amount < cost_amount): count and loss by category and month.

-- Q9. Discount bands (0, 1-10, 11-20, 21-30, 31-40, 41+) vs gross margin %. Where does margin turn negative?

/* ===== C. CUSTOMERS ======================================================== */

-- Q10. Pareto: what share of net sales comes from the top 10% of customers? (NTILE(10) on customer revenue;
--      use master_customer_id so duplicate registrations count as one person; exclude guests)

-- Q11. Loyalty tiers: customers, orders per customer, AOV and share of net sales per tier.

-- Q12. Repeat purchase rate: % of customers with 2+ orders in the year.

-- Q13. New customers per month (month of FIRST order) by region.

/* ===== D. RETURNS, DELIVERY & PAYMENTS ===================================== */

-- Q14. Return rate by category (returned lines / delivered online lines) and the top 2 reasons per category.

-- Q15. Return reasons by warehouse. Is 'Damaged in transit' really worse in the East? By how much?

-- Q16. Cancellation + RTO rate by payment mode (online orders only). What does COD cost in lost net sales?

-- Q17. Average delivery days (online, delivered) by region and channel. Which region is slowest?

-- Q18. Refunds as % of net sales by region.

/* ===== E. STRETCH ========================================================== */

-- Q19. Month-over-month growth % with LAG() and a 3-month moving average with AVG() OVER (ROWS 2 PRECEDING).

-- Q20. RFM segmentation: recency (days since last order on 31-Mar-2026), frequency, monetary;
--      NTILE(5) each, then label segments (Champions, Loyal, At risk, Lost ...).
