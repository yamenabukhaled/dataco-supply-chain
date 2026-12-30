-- 03_analysis.sql : business questions + exports for Excel
-- "Late" always means: late orders / orders that were not canceled in shipping
\set ON_ERROR_STOP on
\pset pager off

\echo 'Q1. Headline KPIs (counted per order, not per item)'
CREATE OR REPLACE VIEW mart.v_kpis AS
SELECT COUNT(*)                                        AS orders,
       COUNT(DISTINCT customer_id)                     AS customers,
       SUM(net_sales)                                  AS net_sales,
       SUM(profit)                                     AS profit,
       ROUND(100 * SUM(profit) / SUM(net_sales), 2)    AS profit_margin_pct,
       ROUND(SUM(net_sales) / COUNT(*), 2)             AS avg_order_value,
       ROUND(100.0 * COUNT(*) FILTER (WHERE delivery_status = 'Late delivery')
             / NULLIF(COUNT(*) FILTER (WHERE delivery_status <> 'Shipping canceled'), 0), 2) AS late_pct
FROM mart.v_orders;
SELECT * FROM mart.v_kpis;

\echo 'Q2. Which shipping modes miss their promise?'
CREATE OR REPLACE VIEW mart.v_shipping_mode AS
SELECT shipping_mode,
       COUNT(*)                                AS orders,
       ROUND(AVG(scheduled_days), 2)           AS avg_scheduled_days,
       ROUND(AVG(actual_days), 2)              AS avg_actual_days,
       ROUND(100.0 * COUNT(*) FILTER (WHERE delivery_status = 'Late delivery') / COUNT(*), 2) AS late_pct,
       COUNT(*) FILTER (WHERE delivery_status = 'Late delivery') AS late_orders,
       MIN(actual_days)                        AS min_actual_days,
       MAX(actual_days)                        AS max_actual_days
FROM mart.v_orders
WHERE delivery_status <> 'Shipping canceled'
GROUP BY shipping_mode;
SELECT * FROM mart.v_shipping_mode ORDER BY late_pct DESC;

\echo 'Q2b. How are actual days spread within each mode? (percent of the mode''s shipped orders)'
SELECT shipping_mode, actual_days, COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY shipping_mode), 1) AS pct_of_mode
FROM mart.v_orders
WHERE delivery_status <> 'Shipping canceled'
GROUP BY shipping_mode, actual_days ORDER BY shipping_mode, actual_days;

\echo 'Q2c. What if First Class promised 2 days? (an order is late when actual days > promised days)'
SELECT ROUND(100.0 * COUNT(*) FILTER (WHERE actual_days > scheduled_days) / COUNT(*), 2) AS late_pct_now,
       ROUND(100.0 * COUNT(*) FILTER (WHERE actual_days >
             CASE WHEN shipping_mode = 'First Class' THEN 2 ELSE scheduled_days END) / COUNT(*), 2) AS late_pct_what_if
FROM mart.v_orders
WHERE delivery_status <> 'Shipping canceled';

\echo 'Q2d. Does location matter? Late rate by market, and the lowest and highest region'
WITH o AS (
    SELECT DISTINCT f.order_id, f.delivery_status, l.market, l.region
    FROM mart.fact_order_items f JOIN mart.dim_location l USING (location_id)
    WHERE f.delivery_status <> 'Shipping canceled'
), r AS (
    SELECT 'market' AS level, market AS name, COUNT(*) AS orders,
           ROUND(100.0 * COUNT(*) FILTER (WHERE delivery_status = 'Late delivery') / COUNT(*), 2) AS late_pct
    FROM o GROUP BY market
    UNION ALL
    SELECT 'region', region, COUNT(*),
           ROUND(100.0 * COUNT(*) FILTER (WHERE delivery_status = 'Late delivery') / COUNT(*), 2)
    FROM o GROUP BY region
), k AS (
    SELECT *, RANK() OVER (PARTITION BY level ORDER BY late_pct DESC) AS from_top,
              RANK() OVER (PARTITION BY level ORDER BY late_pct)      AS from_bottom
    FROM r
)
SELECT level, name, orders, late_pct FROM k
WHERE level = 'market' OR from_top = 1 OR from_bottom = 1
ORDER BY level, late_pct DESC;

\echo 'Q3. Monthly sales, month-over-month change and 3-month average (LAG, AVG OVER)'
CREATE OR REPLACE VIEW mart.v_monthly AS
WITH m AS (
    SELECT DATE_TRUNC('month', order_date)::date AS month,
           COUNT(*) AS orders, SUM(net_sales) AS net_sales, SUM(profit) AS profit
    FROM mart.v_orders GROUP BY 1
)
SELECT month, orders, net_sales, profit,
       ROUND(100 * (net_sales / NULLIF(LAG(net_sales) OVER (ORDER BY month), 0) - 1), 2) AS mom_pct,
       ROUND(AVG(net_sales) OVER (ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS avg_3_month
FROM m;
SELECT * FROM mart.v_monthly ORDER BY month;

\echo 'Q4. Top 3 products by profit in each market (RANK)'
WITH p AS (
    SELECT l.market, d.product_name, SUM(f.profit) AS profit,
           RANK() OVER (PARTITION BY l.market ORDER BY SUM(f.profit) DESC) AS rnk
    FROM mart.fact_order_items f
    JOIN mart.dim_location l USING (location_id)
    JOIN mart.dim_product  d USING (product_id)
    GROUP BY l.market, d.product_name
)
SELECT market, rnk, product_name, profit FROM p WHERE rnk <= 3 ORDER BY market, rnk;

\echo 'Q5. What do discounts cost? (margin % hides it, profit per item shows it)'
CREATE OR REPLACE VIEW mart.v_discount AS
SELECT CASE WHEN discount_rate = 0     THEN '0. None'
            WHEN discount_rate <= 0.05 THEN '1. Up to 5%'
            WHEN discount_rate <= 0.10 THEN '2. 5-10%'
            WHEN discount_rate <= 0.20 THEN '3. 10-20%'
            ELSE '4. Over 20%' END                   AS discount_band,
       COUNT(*)                                      AS items,
       ROUND(AVG(quantity), 2)                       AS avg_quantity,
       ROUND(AVG(gross_sales), 2)                    AS sales_before_discount_per_item,
       ROUND(SUM(profit) / COUNT(*), 2)              AS profit_per_item,
       ROUND(100 * SUM(profit) / SUM(net_sales), 2)  AS margin_pct
FROM mart.fact_order_items
GROUP BY 1;
SELECT * FROM mart.v_discount ORDER BY discount_band;

\echo 'Q5b. How much was given away in discounts, compared with total profit?'
SELECT SUM(discount_amount)                               AS discounts_given,
       SUM(profit)                                        AS total_profit,
       ROUND(100 * SUM(discount_amount) / SUM(profit), 1) AS discounts_pct_of_profit
FROM mart.fact_order_items;

\echo 'Q6. One-time vs repeat customers'
WITH c AS (
    SELECT customer_id, COUNT(*) AS orders, SUM(net_sales) AS net_sales
    FROM mart.v_orders GROUP BY customer_id
)
SELECT CASE WHEN orders = 1 THEN 'One-time' ELSE 'Repeat' END AS customer_type,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS customers_pct,
       ROUND(100 * SUM(net_sales) / SUM(SUM(net_sales)) OVER (), 2) AS sales_pct
FROM c GROUP BY 1;

\echo 'Q7. Pareto: products that make up the first 80% of sales'
WITH s AS (
    SELECT product_name, SUM(net_sales) AS net_sales
    FROM mart.fact_order_items JOIN mart.dim_product USING (product_id) GROUP BY product_name
), r AS (
    SELECT *, SUM(net_sales) OVER (ORDER BY net_sales DESC, product_name) AS running,
              SUM(net_sales) OVER () AS total
    FROM s
)
SELECT product_name, net_sales, ROUND(100 * running / total, 2) AS cumulative_pct
FROM r WHERE running - net_sales < 0.8 * total ORDER BY net_sales DESC;

\echo 'Q8. How much of net sales is on orders canceled in shipping?'
SELECT COUNT(DISTINCT order_id) AS canceled_orders,
       SUM(net_sales)           AS net_sales,
       ROUND(100 * SUM(net_sales) / (SELECT SUM(net_sales) FROM mart.fact_order_items), 2) AS pct_of_net_sales
FROM mart.fact_order_items
WHERE delivery_status = 'Shipping canceled';

-- ---------- Exports: open these in Excel ----------
\copy (SELECT * FROM mart.v_kpis) TO 'C:/dataco/excel_kpis.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT * FROM mart.v_monthly ORDER BY month) TO 'C:/dataco/excel_monthly.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT * FROM mart.v_shipping_mode ORDER BY late_pct DESC) TO 'C:/dataco/excel_shipping_mode.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT * FROM mart.v_discount ORDER BY discount_band) TO 'C:/dataco/excel_discount.csv' WITH (FORMAT csv, HEADER)
\echo 'Done. Four CSV files are in C:/dataco'
