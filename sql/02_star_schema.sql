-- 02_star_schema.sql : clean the staging data and build a star schema
-- Grain of the fact table: one row per order item
\set ON_ERROR_STOP on
SET client_min_messages = warning;

DROP SCHEMA IF EXISTS mart CASCADE;
CREATE SCHEMA mart;

-- ---------- Dimensions ----------
CREATE TABLE mart.dim_customer AS
SELECT DISTINCT ON ("Customer Id"::int)
       "Customer Id"::int       AS customer_id,
       TRIM("Customer Segment") AS segment,
       TRIM("Customer City")    AS city,
       TRIM("Customer State")   AS state,
       TRIM("Customer Country") AS country
FROM staging.raw_orders
ORDER BY "Customer Id"::int, "Order Item Id"::int;
ALTER TABLE mart.dim_customer ADD PRIMARY KEY (customer_id);

CREATE TABLE mart.dim_product AS
SELECT DISTINCT ON ("Product Card Id"::int)
       "Product Card Id"::int   AS product_id,
       TRIM("Product Name")     AS product_name,
       TRIM("Category Name")    AS category,
       TRIM("Department Name")  AS department
FROM staging.raw_orders
ORDER BY "Product Card Id"::int, "Order Item Id"::int;
ALTER TABLE mart.dim_product ADD PRIMARY KEY (product_id);

CREATE TABLE mart.dim_location AS
SELECT ROW_NUMBER() OVER (ORDER BY market, region, country, state, city)::int AS location_id, l.*
FROM (
    SELECT DISTINCT
           TRIM("Market")        AS market,
           TRIM("Order Region")  AS region,
           TRIM("Order Country") AS country,
           TRIM("Order State")   AS state,
           TRIM("Order City")    AS city
    FROM staging.raw_orders
) l;
ALTER TABLE mart.dim_location ADD PRIMARY KEY (location_id);

-- ---------- Fact ----------
CREATE TABLE mart.fact_order_items AS
SELECT r."Order Item Id"::int                 AS order_item_id,
       r."Order Id"::int                      AS order_id,
       r."Customer Id"::int                   AS customer_id,
       r."Product Card Id"::int               AS product_id,
       l.location_id,
       TO_TIMESTAMP(r."order date (DateOrders)",    'MM/DD/YYYY HH24:MI')::date AS order_date,
       TO_TIMESTAMP(r."shipping date (DateOrders)", 'MM/DD/YYYY HH24:MI')::date AS ship_date,
       TRIM(r."Shipping Mode")                AS shipping_mode,
       TRIM(r."Order Status")                 AS order_status,
       TRIM(r."Delivery Status")              AS delivery_status,
       r."Days for shipping (real)"::int      AS actual_days,
       r."Days for shipment (scheduled)"::int AS scheduled_days,
       r."Order Item Quantity"::int           AS quantity,
       ROUND(r."Sales"::numeric, 2)                    AS gross_sales,
       ROUND(r."Order Item Discount"::numeric, 2)      AS discount_amount,
       ROUND(r."Order Item Discount Rate"::numeric, 4) AS discount_rate,
       ROUND(r."Order Item Total"::numeric, 2)         AS net_sales,
       ROUND(r."Order Profit Per Order"::numeric, 2)   AS profit
FROM staging.raw_orders r
LEFT JOIN mart.dim_location l
       ON  l.market  IS NOT DISTINCT FROM TRIM(r."Market")
       AND l.region  IS NOT DISTINCT FROM TRIM(r."Order Region")
       AND l.country IS NOT DISTINCT FROM TRIM(r."Order Country")
       AND l.state   IS NOT DISTINCT FROM TRIM(r."Order State")
       AND l.city    IS NOT DISTINCT FROM TRIM(r."Order City");

ALTER TABLE mart.fact_order_items
    ADD PRIMARY KEY (order_item_id),
    ADD FOREIGN KEY (customer_id) REFERENCES mart.dim_customer,
    ADD FOREIGN KEY (product_id)  REFERENCES mart.dim_product,
    ADD FOREIGN KEY (location_id) REFERENCES mart.dim_location;

-- ---------- Date dimension ----------
CREATE TABLE mart.dim_date AS
SELECT d::date                         AS date,
       EXTRACT(YEAR FROM d)::int       AS year,
       EXTRACT(QUARTER FROM d)::int    AS quarter,
       EXTRACT(MONTH FROM d)::int      AS month_number,
       TO_CHAR(d, 'Mon')               AS month_name,
       TO_CHAR(d, 'YYYY-MM')           AS year_month,
       EXTRACT(ISODOW FROM d)::int     AS weekday_number,
       TO_CHAR(d, 'Dy')                AS weekday_name
FROM (SELECT DATE_TRUNC('year', MIN(order_date)) AS a,
             DATE_TRUNC('year', MAX(ship_date)) + INTERVAL '1 year - 1 day' AS b
      FROM mart.fact_order_items) x,
     GENERATE_SERIES(x.a, x.b, INTERVAL '1 day') d;
ALTER TABLE mart.dim_date ADD PRIMARY KEY (date);

-- ---------- One row per ORDER (use this for order counts and lateness) ----------
CREATE VIEW mart.v_orders AS
SELECT order_id,
       MIN(customer_id)     AS customer_id,
       MIN(order_date)      AS order_date,
       MIN(shipping_mode)   AS shipping_mode,
       MIN(delivery_status) AS delivery_status,
       MAX(actual_days)     AS actual_days,
       MAX(scheduled_days)  AS scheduled_days,
       SUM(net_sales)       AS net_sales,
       SUM(profit)          AS profit
FROM mart.fact_order_items
GROUP BY order_id;

-- ---------- Checks: every "problems" value should be 0 ----------
\echo '--- Data quality checks (problems should all be 0) ---'
SELECT 'rows lost or added vs staging' AS check_name,
       ABS((SELECT COUNT(*) FROM staging.raw_orders) - (SELECT COUNT(*) FROM mart.fact_order_items)) AS problems
UNION ALL
SELECT 'missing location, date or sales', COUNT(*) FROM mart.fact_order_items
WHERE location_id IS NULL OR order_date IS NULL OR ship_date IS NULL OR net_sales IS NULL
UNION ALL
SELECT 'shipped before ordered', COUNT(*) FROM mart.fact_order_items WHERE ship_date < order_date
UNION ALL
SELECT 'orders with conflicting customer, date, mode or status', COUNT(*) FROM (
    SELECT order_id FROM mart.fact_order_items GROUP BY order_id
    HAVING COUNT(DISTINCT (customer_id, order_date, shipping_mode, delivery_status)) > 1) c
UNION ALL
SELECT 'products with conflicting name or category', COUNT(*) FROM (
    SELECT "Product Card Id" FROM staging.raw_orders GROUP BY 1
    HAVING COUNT(DISTINCT ("Product Name", "Category Name", "Department Name")) > 1) p
UNION ALL
SELECT 'late flag disagrees with actual vs scheduled days', COUNT(*) FROM mart.fact_order_items
WHERE delivery_status <> 'Shipping canceled'
  AND (delivery_status = 'Late delivery') <> (actual_days > scheduled_days);
