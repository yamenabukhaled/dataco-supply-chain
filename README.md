# DataCo Supply Chain: Late Delivery and Profit Analysis

**First Class shipping promises 1 day, takes 2, and is late on every order.** Promising 2 days instead would cut the overall late rate from 57% to 42%. Nothing would ship faster, but customers would get what they were promised.

![Delivery page of the dashboard](images/delivery.png)

| Orders | Net sales | Total profit | Profit margin | Late rate |
|---|---|---|---|---|
| 65,752 | 33.05M | 3.97M | 12.0% | 57.3% |

**Go straight to:** [SQL scripts](sql) · [Excel workbook](excel/dataco_analysis.xlsx) · [Power BI file](powerbi/dataco_dashboard.pbix) · [DAX measures](powerbi/measures.dax)

## Contents
1. [Introduction](#introduction)
2. [Objective](#objective)
3. [Data source](#data-source)
4. [Data preparation](#data-preparation)
5. [Dashboard](#dashboard)
6. [Key findings](#key-findings)
7. [Questioning the data](#questioning-the-data)
8. [Challenges and solutions](#challenges-and-solutions)
9. [Conclusion and recommendations](#conclusion-and-recommendations)
10. [Limitations](#limitations)
11. [Files](#files)
12. [Run it yourself](#run-it-yourself)
13. [Tools](#tools)
14. [Licence and citation](#licence-and-citation)

## Introduction
This project analyses 65,752 orders (180,519 order items) placed between January 2015 and January 2018. **PostgreSQL** cleans and models the data, **Excel** checks the results, and **Power BI** presents them in a three-page interactive dashboard.

## Objective
1. **Delivery:** which shipping modes miss their promise, and what would fix it?
2. **Sales:** how are sales changing over time?
3. **Products and markets:** which products bring in the sales, and can markets be compared?
4. **Discounts:** what do they cost?

## Data source
[DataCo Smart Supply Chain](https://data.mendeley.com/datasets/8gx2fvg2k6/5) on Mendeley Data. Each row is one order *item*, with its product, customer, destination, shipping mode, discount and profit.

The raw file is not in this repository because it contains customer detail columns, including names, emails, passwords and streets.

### Data model
```mermaid
erDiagram
    dim_customer ||--o{ fact_order_items : customer_id
    dim_product ||--o{ fact_order_items : product_id
    dim_location ||--o{ fact_order_items : location_id
    dim_date ||--o{ fact_order_items : order_date
    fact_order_items {
        int order_item_id PK
        int order_id
        int customer_id FK
        int product_id FK
        int location_id FK
        date order_date FK
        text shipping_mode
        text delivery_status
        int actual_days
        int scheduled_days
        numeric net_sales
        numeric discount_amount
        numeric profit
    }
    dim_customer {
        int customer_id PK
        text segment
        text country
    }
    dim_product {
        int product_id PK
        text product_name
        text category
    }
    dim_location {
        int location_id PK
        text market
        text region
        text country
    }
    dim_date {
        date date PK
        int year
        text year_month
    }
```

| Table | Rows | One row per |
|---|---|---|
| `fact_order_items` | 180,519 | Order item |
| `dim_customer` | 20,652 | Customer |
| `dim_product` | 118 | Product |
| `dim_location` | 3,772 | Delivery location |
| `dim_date` | 1,461 | Day |

## Data preparation

### Step 1: Load and clean in PostgreSQL
- Loaded every column as text, so one odd value could not stop the load.
- Removed personal details straight after loading.
- Converted dates and numbers with explicit formats.
- Built the star schema and ran six quality checks, such as lost rows, conflicting orders and items shipped before they were ordered.

### Step 2: Answer the questions in SQL
The analysis uses CTEs and window functions (`LAG`, `RANK`, running totals). This query tests the main finding, a 2-day promise for First Class:

```sql
SELECT ROUND(100.0 * COUNT(*) FILTER (WHERE actual_days > scheduled_days) / COUNT(*), 2) AS late_pct_now,
       ROUND(100.0 * COUNT(*) FILTER (WHERE actual_days >
             CASE WHEN shipping_mode = 'First Class' THEN 2 ELSE scheduled_days END) / COUNT(*), 2) AS late_pct_what_if
FROM mart.v_orders
WHERE delivery_status <> 'Shipping canceled';
```

| late_pct_now | late_pct_what_if |
|---|---|
| 57.31 | 42.05 |

### Step 3: Check in Excel
The workbook compares SQL totals with Power BI, includes a what-if calculator for late rates, and logs ten data issues with how each was handled.

![KPI check in Excel](images/validation.png)

### Step 4: Model in Power BI
25 DAX measures cover the KPIs, the delivery what-if and the discount comparison. They are readable as text in [`measures.dax`](powerbi/measures.dax).

## Dashboard
Year and market filters are shared across the three pages. Orange marks late orders and lost money. Grey marks context, or months after the October 2017 data break. Point at a chart and select the **?** icon for definitions.

### Page 1: Overview
![Overview page](images/overview.png)

**What it shows**
- More than half of shipped orders are late (57.3%).
- Markets take turns while total sales stay level.
- Items per order drop from about 3 to 1 in October 2017, which is a break in the data.

### Page 2: Delivery
![Delivery page](images/delivery.png)

**What it shows**
- First Class misses its 1-day promise on every order.
- Second Class customers wait as long as Standard Class customers, so its 2-day promise fails 80% of the time.
- The buttons test other promises for First and Second Class, and the late rate recalculates.

### Page 3: Profit
![Profit page](images/profit.png)

**What it shows**
- Judged by margin %, discounts look almost free. Judged by profit per item, they are not.
- Discounts given away nearly match total profit.
- 8 of 118 products make up 85% of net sales.

## Key findings
| Finding | Evidence |
|---|---|
| Two shipping modes account for most late orders | First and Second Class are 35% of shipped orders but 54% of late ones |
| First Class has an unrealistic promise | 1 day promised, exactly 2 days taken on all 9,602 shipped orders |
| Second Class is no faster than Standard Class | Both are spread evenly over 2 to 6 days, but Second Class promises 2 days and Standard Class 4 |
| Location makes little difference to lateness | Late rates run from 56.55% to 57.68% across the 5 markets. The 23 regions vary more (52.58% to 60.04%), but both extremes have fewer than 600 shipped orders |
| Discounts cost profit, and margin % hides it | Profit per item falls 28%, from 26.67 with no discount to 19.13 at over 20% off, while margin stays between 11.7% and 13.1% |
| Discounts given away nearly match total profit | 3.73 million in discounts against 3.97 million in profit |
| Sales depend on a few products | 8 of 118 products make up 85% of net sales |

## Questioning the data
Four results looked convincing until I checked them.

- **Sales appear to fall 71% from September 2017 to January 2018.** From 2 October 2017, orders drop from about 3 items to 1, and 8,322 of the 8,403 orders from that month on come from customers not seen before. I flagged this as a break in the data, not a fall in demand.
- **Europe appears to be the largest market.** Markets mostly take turns: often only one is trading. On days when a single market traded, daily sales were almost equal, from 30,027 (USCA) to 31,278 (Europe). A bigger total mostly means more time in the data.
- **43% of customers appear to buy only once.** 94% of them first appear after the break. Among earlier customers, the figure is 4.6%.
- **Discounts appear harmless.** Margin % barely moves, because a discount shrinks sales and profit together. Profit per item shows the cost.

The late delivery finding holds both before and after the break.

## Challenges and solutions
| Challenge | Solution |
|---|---|
| Each row is an order item, so counting rows overstates orders almost three times | Built a view with one row per order in SQL, and used `DISTINCTCOUNT` in DAX |
| The raw file holds personal details | Dropped those columns straight after loading and kept the raw file out of the repository |
| Month-first dates can swap day and month in Excel | Loaded the CSV directly into PostgreSQL and parsed dates with an explicit format |
| The same number could differ between tools | Compared SQL and Power BI totals side by side in Excel |
| A fixed what-if answers only one question | Made the promised days adjustable on the dashboard |

## Conclusion and recommendations
The biggest delivery problem is the promise, not only the speed. Fixing it starts with promising what already happens.

1. **Promise 2 days for First Class.** It would then match the Second Class promise, but First Class would keep it every time, while Second Class ships within 2 days only 20% of the time.
2. **Review Second Class.** Either make it faster than Standard Class or stop promising 2 days.
3. **Track profit per item next to margin %** when setting discounts. Larger discounts did not come with larger quantities (2.13 per order item in every band).

## Limitations
- **The data may be partly computer-generated.** Every discount rate covers 10,028 or 10,029 items, and there are exactly 68 or 69 orders a day from 3 October 2017. The findings describe this dataset, not a real company.
- **"Days taken" ends at the shipping date.** The dataset labels orders as late deliveries, but it has no date for arrival at the customer.
- The late rate leaves out orders canceled in shipping. Sales and profit totals still include them: 2,855 orders, 4.3% of net sales.
- The what-if assumes delivery times stay the same and customers accept the longer promise.
- The discount comparison shows a pattern, not proof of what would happen if discounts were cut. Profit might not rise by the full 3.73 million, because some sales may depend on the discount.
- The dataset does not state its currency, so amounts have no symbol.

## Files
```
├── README.md
├── sql/
│   ├── 01_load.sql               Loads the CSV and removes personal details
│   ├── 02_star_schema.sql        Builds the star schema and runs the quality checks
│   ├── 03_analysis.sql           Answers the business questions and exports to CSV
│   └── 04_data_break_check.sql   Investigates the October 2017 break and market coverage
├── excel/
│   └── dataco_analysis.xlsx      KPI check, trends, what-if, discounts and issues log
├── powerbi/
│   ├── dataco_dashboard.pbix     The dashboard
│   └── measures.dax              The DAX as text
└── images/                       Dashboard pages, data model and KPI check
```

## Run it yourself
**To explore the dashboard,** download [`dataco_dashboard.pbix`](powerbi/dataco_dashboard.pbix) and open it in Power BI Desktop. The data is already inside.

**To rebuild everything:**
1. Download the [dataset](https://data.mendeley.com/datasets/8gx2fvg2k6/5) and save `DataCoSupplyChainDataset.csv` in `C:/dataco`. To use another folder, change the path in `01_load.sql` and `03_analysis.sql`.
2. In PostgreSQL 15 or later, run `CREATE DATABASE dataco;`, then `\c dataco`.
3. Run the four scripts in order with `\i`. The first should report 180,519 rows and 65,752 orders, and every quality check in the second should show 0.
4. Refresh the `.pbix` file. It reads from the `dataco` database at `localhost`.

## Tools
- **PostgreSQL:** cleaning, star schema, quality checks and analysis
- **Excel:** KPI check, what-if calculator and issues log
- **Power BI and DAX:** data model, measures and dashboard

Built with AI assistance for the SQL scripts, workbook, DAX, dashboard layout and review of the findings.

## Licence and citation
Constante, Fabian; Silva, Fernando; Pereira, António (2019), "DataCo SMART SUPPLY CHAIN FOR BIG DATA ANALYSIS", Mendeley Data, V5, [doi: 10.17632/8gx2fvg2k6.5](https://doi.org/10.17632/8gx2fvg2k6.5). Used under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). I removed personal details, converted data types and restructured the data into a star schema.
