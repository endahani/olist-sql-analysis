# Data Quality Notes

**Project:** Olist E-Commerce SQL Analysis
**Audit script:** [sql/03_data_quality.sql](../sql/03_data_quality.sql)
**Database:** PostgreSQL 18, 8 tables loaded from Olist public dataset

## Purpose

Before analysing review scores and delivery performance, I audited the data for problems that could silently distort results: duplicated keys, impossible dates, missing values, and a customer identifier that does not mean what its name suggests. Each check below records what it returned and the decision it led to. Every decision is applied either in `sql/04_views.sql` (the `order_facts` view) or in the `WHERE` clause of the analysis module it affects.

## Load verification

Row counts after loading, from the check at the end of `sql/02_load.sql`:

| Table | Expected | Loaded | Match? |
|---|---:|---:|:---:|
| orders | 99,441 | 99,441 | YES |
| customers | 99,441 | 99,441 | YES |
| order_items | 112,650 | 112,650 | YES |
| order_payments | 103,886 | 103,886 | YES |
| order_reviews | 99,224 | 99,224 | YES |
| products | 32,951 | 32,951 | YES |
| sellers | 3,095 | 3,095 | YES |
| product_category_name_translation | 71 | 71 | YES |

Counts match the published dataset: YES

## Audit results and decisions

### Check 1: Date range
- **Query:** `MIN` and `MAX` of `order_purchase_timestamp` in `orders`.
- **Result:** earliest purchase **2016-09-04 21:15:19**, latest purchase **2018-10-17 17:30:18**.
- **Why it matters:** growth rates computed on sparsely populated or partially observed months are misleading.
- **Decision:** months at the start with very few orders, and the final month if it does not cover a full calendar month, are excluded from growth and trend claims.
- **Months excluded:** **2016-09, 2016-10, 2016-12, 2018-09, 2018-10** (fewer than 500 orders); threshold chosen because the smallest remaining month, 2017-01, has 800 orders and the excluded months all have 324 or fewer. 2016-11 has no orders at all. They remain in the dataset and in totals; only growth percentages skip them.

### Check 2: Order status mix
- **Query:** `COUNT(*)` of orders grouped by `order_status`.
- **Result:**

    | order_status | orders | % of all orders |
    |---|---:|---:|
    | delivered | 96,478 | 97.0 |
    | shipped | 1,107 | 1.1 |
    | canceled | 625 | 0.6 |
    | unavailable | 609 | 0.6 |
    | invoiced | 314 | 0.3 |
    | processing | 301 | 0.3 |
    | created | 5 | 0.0 |
    | approved | 2 | 0.0 |

- **Why it matters:** orders that were canceled, unavailable or still in transit have no completed delivery and no meaningful review of the delivery.
- **Decision:** revenue, delivery and review analyses use **`order_status = 'delivered'` only**. All other statuses are excluded from those modules. They are reported here so the exclusion is visible: **2,963 non-delivered orders (3.0%)**.

### Check 3: Delivered orders with no delivery date
- **Query:** delivered orders where `order_delivered_customer_date IS NULL`.
- **Result:** **8** orders.
- **Why it matters:** delivery time and lateness cannot be computed without a delivery date.
- **Decision:** these 8 orders get `NULL` for `delivery_days`, `days_vs_estimate` and `lateness_bucket` in `order_facts`, so they drop out of delivery and lateness modules automatically. They stay in revenue figures, because the sale happened. At 8 of 96,478 delivered orders, the effect on any average is negligible.

### Check 4: Impossible dates (delivered before purchase)
- **Query:** orders where `order_purchase_timestamp > order_delivered_customer_date`.
- **Result:** **0** orders.
- **Why it matters:** a negative delivery time would pull average delivery days down and misclassify lateness.
- **Decision:**
    - *Since 0 orders:* no action needed; the data is consistent on this point.
    - *If it were greater than 0:* those rows would be treated as data errors and excluded from delivery metrics by adding `AND delivery_days >= 0` to the delivery modules.

### Check 5: Orders with no items
- **Query:** orders with no matching rows in `order_items`.
- **Result:** **775** orders, none of which has status `delivered`.
- **Why it matters:** an order with no items has no revenue, so it would count as an order but add zero revenue.
- **Decision:** `order_facts` uses a `LEFT JOIN` to items, so those orders keep their rows with `NULL` revenue, and `SUM` ignores `NULL`. Because analysis modules filter for delivered orders, and every delivered order has at least one item, these 775 orders do not affect any result.

### Check 6: Duplicate `review_id` values
- **Query:** `review_id` values appearing more than once in `order_reviews`.
- **Result:** **789** duplicate review IDs.
- **Why it matters:** `review_id` cannot serve as a primary key or be used to count distinct reviews.
- **Decision:** `order_reviews` uses a generated surrogate key (`review_pk`). `review_id` is treated as a plain attribute and never used to count reviews.

### Check 7: Orders with more than one review
- **Query:** orders with more than one row in `order_reviews`.
- **Result:** **547** orders.
- **Why it matters:** joining reviews straight onto orders would duplicate order rows and inflate order counts, revenue and averages.
- **Decision:** `order_facts` keeps exactly one review per order: the one with the latest `review_answer_timestamp`, with `review_pk` as the tiebreaker. The latest review is treated as the customer's final opinion.
- **Verification:** `SELECT COUNT(*) FROM order_facts` return **99,441**, equal to the `orders` row count, confirming no duplication. Total item revenue in the view also matches `SUM(price)` in `order_items`, and the view shows 775 orders with `NULL` revenue and 8 delivered orders with no delivery time, matching Checks 5 and 3.

### Check 8: `customer_id` vs. real customers
- **Query:** `COUNT(*)` vs. `COUNT(DISTINCT customer_unique_id)` in `customers`.
- **Result:** **99,441** `customer_id` vs **96,096** distinct `customer_unique_id` values.
- **Why it matters:** customer_id is generated per order, so counting it makes every customer look like a one-time buyer.
- **Decision:** customers are identified by **`customer_unique_id`** in all retention and repeat-purchase analysis.

### Check 9a: Products with no category
- **Query:** products where `product_category_name IS NULL`.
- **Result:** **610** products.
- **Decision:** reported as category `'unknown'` in category analysis (via `COALESCE`), never silently dropped.

### Check 9b: Categories with no English translation
- **Query:** distinct category names in `products` with no row in `product_category_name_translation`.
- **Result:** **2** categories: **portateis_cozinha_e_preparadores_de_alimentos, pc_gamer**.
- **Decision:** the original Portuguese name is shown when no translation exists (via `COALESCE`). No foreign key was added from `products` to the translation table, so these rows load without error.

## Summary of decisions and where they are applied

| Decision | Applied in |
|---|---|
| Analyse delivered orders only | `WHERE order_status = 'delivered'` in each module |
| Keep the latest review per order | `latest_review` CTE in `order_facts` (`ROW_NUMBER`) |
| Identify customers by `customer_unique_id` | `order_facts`; Module F |
| Revenue = sum of item prices, excluding freight | `items_revenue` in `order_facts` |
| Orders without a delivery date skip delivery metrics | `NULL` in `delivery_days`, `days_vs_estimate`, `lateness_bucket` |
| Exclude sparse or partial months from growth claims | Module A interpretation and README |
| Keep `review_id` out of keys and counts | `review_pk` surrogate key in `01_schema.sql` |
| Missing category or translation shown, not dropped | `COALESCE` in Module D |

## Limitations carried into analysis
- Only delivered orders are analysed, so findings say nothing about cancelled or undelivered orders.
- Reviews are voluntary, and unhappy customers are more likely to leave one.
- "Late" is measured against the platform's own estimated delivery date, not against what the customer expected.
- This audit checks for the problems listed above; it is not a guarantee that the data contains no other errors.