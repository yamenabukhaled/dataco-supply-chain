-- 04_data_break_check.sql : is the late-2017 sales drop real, and are markets comparable?
\set ON_ERROR_STOP on
\pset pager off

\echo 'C1. What changes in October 2017?'
SELECT TO_CHAR(order_date,'YYYY-MM') AS month,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(COUNT(*)::numeric / COUNT(DISTINCT order_id), 2) AS items_per_order,
       COUNT(DISTINCT product_id) AS products,
       COUNT(DISTINCT customer_id) AS customers
FROM mart.fact_order_items
WHERE order_date >= '2017-07-01'
GROUP BY 1 ORDER BY 1;

\echo 'C1b. Which day does it change?'
SELECT order_date, COUNT(DISTINCT order_id) AS orders, COUNT(*) AS items, COUNT(DISTINCT customer_id) AS customers
FROM mart.fact_order_items
WHERE order_date BETWEEN '2017-09-29' AND '2017-10-06'
GROUP BY 1 ORDER BY 1;

\echo 'C2. Are one-time customers mostly from the later period?'
WITH c AS (
    SELECT customer_id, COUNT(*) AS orders, MIN(order_date) AS first_order
    FROM mart.v_orders GROUP BY customer_id
)
SELECT CASE WHEN first_order < '2017-10-01' THEN 'Before Oct 2017' ELSE 'Oct 2017 on' END AS joined,
       COUNT(*) AS customers,
       COUNT(*) FILTER (WHERE orders = 1) AS one_time
FROM c GROUP BY 1 ORDER BY 1;

\echo 'C3. Does the late-delivery finding hold in both periods?'
SELECT CASE WHEN order_date < '2017-10-01' THEN 'Before Oct 2017' ELSE 'Oct 2017 on' END AS period,
       shipping_mode,
       COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE delivery_status = 'Late delivery') / COUNT(*), 2) AS late_pct
FROM mart.v_orders
WHERE delivery_status <> 'Shipping canceled'
GROUP BY 1, 2 ORDER BY 1, 2;

\echo 'C4. When does each market trade?'
SELECT l.market, MIN(f.order_date) AS first_order, MAX(f.order_date) AS last_order,
       COUNT(DISTINCT TO_CHAR(f.order_date,'YYYY-MM')) AS active_months,
       SUM(f.net_sales) AS net_sales
FROM mart.fact_order_items f JOIN mart.dim_location l USING (location_id)
GROUP BY 1 ORDER BY net_sales DESC;

\echo 'C5. Fair market comparison: sales per day on days when only one market traded (before the break)'
WITH d AS (
    SELECT f.order_date, COUNT(DISTINCT l.market) AS markets, MIN(l.market) AS market, SUM(f.net_sales) AS net_sales
    FROM mart.fact_order_items f JOIN mart.dim_location l USING (location_id)
    WHERE f.order_date < '2017-10-02'
    GROUP BY 1
)
SELECT market, COUNT(*) AS solo_days, ROUND(AVG(net_sales), 0) AS sales_per_day
FROM d WHERE markets = 1 GROUP BY 1 ORDER BY sales_per_day DESC;

\echo 'C6. Does total sales per day depend on how many markets trade? (before the break)'
WITH d AS (
    SELECT f.order_date, COUNT(DISTINCT l.market) AS markets, SUM(f.net_sales) AS net_sales
    FROM mart.fact_order_items f JOIN mart.dim_location l USING (location_id)
    WHERE f.order_date < '2017-10-02'
    GROUP BY 1
)
SELECT markets, COUNT(*) AS days, ROUND(AVG(net_sales), 0) AS sales_per_day
FROM d GROUP BY 1 ORDER BY 1;

\echo 'C7. Signs that the data may be computer-generated'
SELECT 'fewest orders per day, from 3 Oct 2017' AS measure, MIN(n) AS value
FROM (SELECT COUNT(*) AS n FROM mart.v_orders WHERE order_date >= '2017-10-03' GROUP BY order_date) a
UNION ALL
SELECT 'most orders per day, from 3 Oct 2017', MAX(n)
FROM (SELECT COUNT(*) AS n FROM mart.v_orders WHERE order_date >= '2017-10-03' GROUP BY order_date) a
UNION ALL
SELECT 'different discount rates', COUNT(DISTINCT discount_rate) FROM mart.fact_order_items
UNION ALL
SELECT 'fewest items at one discount rate', MIN(n)
FROM (SELECT COUNT(*) AS n FROM mart.fact_order_items GROUP BY discount_rate) b
UNION ALL
SELECT 'most items at one discount rate', MAX(n)
FROM (SELECT COUNT(*) AS n FROM mart.fact_order_items GROUP BY discount_rate) b;

\echo 'C8. Does actual_days measure days to SHIP or days to ARRIVE? (0 = it always ends at the shipping date)'
SELECT COUNT(*) AS items_where_actual_days_is_not_ship_date_minus_order_date
FROM mart.fact_order_items
WHERE actual_days <> ship_date - order_date;
