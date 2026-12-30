-- 01_load.sql : load the raw DataCo CSV into a staging table (all text)
-- Expects the CSV at C:/dataco/DataCoSupplyChainDataset.csv (see \copy below)
\set ON_ERROR_STOP on
SET client_min_messages = warning;

DROP SCHEMA IF EXISTS staging CASCADE;
CREATE SCHEMA staging;

-- Everything arrives as text, so one odd value cannot break the load.
CREATE TABLE staging.raw_orders (
    "Type" text,
    "Days for shipping (real)" text,
    "Days for shipment (scheduled)" text,
    "Benefit per order" text,
    "Sales per customer" text,
    "Delivery Status" text,
    "Late_delivery_risk" text,
    "Category Id" text,
    "Category Name" text,
    "Customer City" text,
    "Customer Country" text,
    "Customer Email" text,
    "Customer Fname" text,
    "Customer Id" text,
    "Customer Lname" text,
    "Customer Password" text,
    "Customer Segment" text,
    "Customer State" text,
    "Customer Street" text,
    "Customer Zipcode" text,
    "Department Id" text,
    "Department Name" text,
    "Latitude" text,
    "Longitude" text,
    "Market" text,
    "Order City" text,
    "Order Country" text,
    "Order Customer Id" text,
    "order date (DateOrders)" text,
    "Order Id" text,
    "Order Item Cardprod Id" text,
    "Order Item Discount" text,
    "Order Item Discount Rate" text,
    "Order Item Id" text,
    "Order Item Product Price" text,
    "Order Item Profit Ratio" text,
    "Order Item Quantity" text,
    "Sales" text,
    "Order Item Total" text,
    "Order Profit Per Order" text,
    "Order Region" text,
    "Order State" text,
    "Order Status" text,
    "Order Zipcode" text,
    "Product Card Id" text,
    "Product Category Id" text,
    "Product Description" text,
    "Product Image" text,
    "Product Name" text,
    "Product Price" text,
    "Product Status" text,
    "shipping date (DateOrders)" text,
    "Shipping Mode" text
);

-- HEADER MATCH stops the load if the file's columns are not in this order.
-- It needs PostgreSQL 15+. On an older version, change MATCH to TRUE.
\copy staging.raw_orders FROM 'C:/dataco/DataCoSupplyChainDataset.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'LATIN1')

-- Privacy: names, emails, passwords and streets are not needed for analysis.
ALTER TABLE staging.raw_orders
    DROP COLUMN "Customer Email",
    DROP COLUMN "Customer Password",
    DROP COLUMN "Customer Fname",
    DROP COLUMN "Customer Lname",
    DROP COLUMN "Customer Street",
    DROP COLUMN "Product Description",
    DROP COLUMN "Product Image";

\echo '--- Rows loaded (expect roughly 180,500) ---'
SELECT COUNT(*) AS rows_loaded,
       COUNT(DISTINCT "Order Id") AS orders,
       COUNT(DISTINCT "Order Item Id") AS order_items
FROM staging.raw_orders;
