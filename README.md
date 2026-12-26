# Olist E-commerce: What Drives Bad Reviews?

**A PostgreSQL analysis of about 100k Brazilian e-commerce orders**

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-336791?logo=postgresql&logoColor=white)
![SQL](https://img.shields.io/badge/SQL-CTEs%20%7C%20Window%20Functions-blue)
![License](https://img.shields.io/badge/data-CC%20BY--NC--SA%204.0-lightgrey)

<img src="images/late_vs_review.png" alt="Average review score by delivery lateness bucket" width="700">

## TL;DR

> **Key finding:** Review scores fall steadily as deliveries run later: from 4.29 stars for on-time orders to 1.70 stars for orders 8+ days late, where 79.3% of reviews are 1-2 stars. Late orders are only 6.7% of deliveries but account for 32.5% of all bad reviews. Even so, two-thirds of bad reviews come from on-time orders, so deliveries is a major driver of dissatisfaction, but not the only one.

Other results:
- The quarter of sellers with the highest late-delivery rate holds **25.5% of seller revenue** and averages 3.95 stars, against 4.32 for the most reliable quarter.
- Late deliveries are concentrated in Brazil's northeast: the five highest late rates with 200+ orders are AL, MA, SE, PI and CE (13.8% to 21.4%).
- Only **3.0% of customers ever order twice**, and fewer than 1% order again in the month after their first purchase.

## Table of contents
1. [Business problem](#business-problem)
2. [Dataset](#dataset)
3. [Database design](#database-design)
4. [Data quality audit](#data-quality-audit)
5. [Analysis and findings](#analysis-and-findings)
6. [Recommendations](#recommendations)
7. [How to reproduce](#how-to-reproduce)
8. [Limitations](#limitations)
9. [Repository structure](#repository-structure)

## Business problem

Olist connects small sellers to customers across Brazil. Reviews drive trust and repeat sales. This project asks: **what drives 1-2 star reviews, and how much revenue is exposed?**

Hypothesis: late delivery is the main driver. I test it rather than assume it.

## Dataset

- **Source:** [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle)
- **Size:** about 100k orders, 2016-2018, 8 of the 9 tables used.
- **License:** CC BY-NC-SA 4.0. Raw files are not included in this repo.
- **Excluded:** the geolocation table has about 1M rows, no clean key, and is not needed for these questions.

**Definitions used throughout:**
- *Revenue* = sum of item prices on delivered orders, excluding freight.
- *Late* = delivered after the estimated delivery date.
- *Currency:* monetary values are assumed to be Brazilian reais (BRL). The dataset documentation does not state the currency explicitly; the assumption follows from the Brazilian marketplace context and from independent analyses of the same data.

## Database design

```mermaid
erDiagram
    customers ||--o{ orders : places
    orders ||--o{ order_items : contains
    orders ||--o{ order_payments : "paid by"
    orders ||--o{ order_reviews : receives
    products ||--o{ order_items : "appears in"
    sellers ||--o{ order_items : sells
    product_category_name_translation ||--o{ products : "translates (no FK)"

    customers {
        text customer_id PK
        text customer_unique_id
        text customer_zip_code_prefix
        text customer_city
        char customer_state
    }
    sellers {
        text seller_id PK
        text seller_zip_code_prefix
        text seller_city
        char seller_state
    }
    product_category_name_translation {
        text product_category_name PK
        text product_category_name_english
    }
    products {
        text product_id PK
        text product_category_name
        numeric product_weight_g
    }
    orders {
        text order_id PK
        text customer_id FK
        text order_status
        timestamp order_purchase_timestamp
        timestamp order_delivered_customer_date
        timestamp order_estimated_delivery_date
    }
    order_items {
        text order_id PK, FK
        int order_item_id PK
        text product_id FK
        text seller_id FK
        numeric price
        numeric freight_value
    }
    order_payments {
        text order_id PK, FK
        int payment_sequential PK
        text payment_type
        numeric payment_value
    }
    order_reviews {
        bigserial review_pk PK
        text review_id
        text order_id FK
        smallint review_score
        timestamp review_answer_timestamp
    }
```

*Key columns shown; full definitions in [sql/01_schema.sql](sql/01_schema.sql).*

Design decisions:
- `customer_id` is generated per order; `customer_unique_id` identifies the real person.
- `order_reviews` has a surrogate key because `review_id` is not reliably unique.
- Zip prefixes are stored as `TEXT` to preserve leading zeros.
- All analysis reads from one view, [`order_facts`](sql/04_views.sql), with exactly one row per order. It keeps the latest review per order and derives delivery time and a lateness bucket.

**Load verification:** all 8 tables match the published row counts.

| Table | Rows |
|---|---:|
| orders | 99,441 |
| customers | 99,441 |
| order_items | 112,650 |
| order_payments | 103,886 |
| order_reviews | 99,224 |
| products | 32,951 |
| sellers | 3,095 |
| product_category_name_translation | 71 |

## Data quality audit

Before analysing, I audited the data. Full notes: [docs/data_quality_notes.md](docs/data_quality_notes.md). Script: [sql/03_data_quality.sql](sql/03_data_quality.sql).

| Check | Result | Decision |
|---|---|---|
| Orders delivered | 96,478 (97.0%); 2,963 not delivered | Delivery, review and revenue analyses use delivered orders only |
| Delivered orders with no delivery date | 8 | Excluded from delivery metrics |
| Delivered before purchase | 0 | No action needed |
| Orders with no items | 775 (none delivered) | Kept with `NULL` revenue; no effect on results |
| Duplicated `review_id` values | 789 | Surrogate key; `review_id` never used to count reviews |
| Orders with more than one review | 547 | Latest review kept per order |
| `customer_id` vs. real customers | 99,441 vs. 96,096 | Customers identified by `customer_unique_id` |
| Products with no category | 610 | Shown as `unknown` |
| Categories with no translation | 2 | Original name shown |
| Months with fewer than 500 orders | 2016-09, 2016-10, 2016-12, 2018-09, 2018-10 | Excluded from the trend claims |

The analysis window for trends is therefore **January 2017 to August 2018** (20 full months).

## Analysis and findings

### 1. Revenue trend

<img src="images/monthly_revenue.png" alt="Monthly revenue of delivered orders, Jan 2017 to Aug 2018" width="700">

Revenue grew from about 111,800 in January 2017 to a peak of about 987,800 in November 2017 (+52.4% on October, likely a Black Friday effect), then eased in December. During 2018 monthly revenue stayed in a band of roughly 826,000 to 978,000 and fell from about 977,500 in May to about 838,600 in August. For the same eight months (January to August), 2018 revenue was about 2.4 times 2017. Early 2017 growth rates (such as 109.5% in February) start from a very small base.

<details>
<summary>Show the SQL (Module A)</summary>

```sql
-- Module A: Monthly revenue trend
-- Months with fewer than 500 delivered orders are excluded
WITH monthly AS (
    SELECT
        purchase_month,
        COUNT(*) AS orders,
        SUM(items_revenue) AS revenue
    FROM order_facts
    WHERE order_status = 'delivered'
    GROUP BY purchase_month
    HAVING COUNT(*) >= 500
)

SELECT
    purchase_month,
    orders,
    ROUND(revenue, 0) AS revenue,
    ROUND(100.0 * (revenue - LAG(revenue) OVER w) / LAG(revenue) OVER w, 1) AS mom_pct,
    ROUND(AVG(revenue) OVER(ORDER BY purchase_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 0) AS revenue_3m_avg
FROM monthly
WINDOW w AS (ORDER BY purchase_month)
ORDER BY purchase_month;
```

</details>

Results: [results/monthly_revenue.csv](results/monthly_revenue.csv)

### 2. Delivery performance by state

States with 200+ delivered orders (23 states, 96,137 orders; the remaining states hold 333 orders in total). Showing the five highest late rates plus two reference points. Full table: [results/delivery_by_state.csv](results/delivery_by_state.csv).

| State | Delivered orders | Avg delivery days | % late |
|---|---:|---:|---: |
| AL | 397 | 24.5 | 21.4 |
| MA | 717 | 21.6 | 17.4 |
| SE | 335 | 21.5 | 15.2 |
| PI | 476 | 19.5 | 13.9 |
| CE | 1,279 | 21.3 | 13.8 |
| RJ | 12,350 | 15.3 | 12.1 |
| SP | 40,494 | 8.8 | 4.5 |
| RO | 243 | 19.4 | 2.9 |

- The five worst late rates are all northeastern states (AL, MA, SE, PI, CE), with average deliveries of 19.5 to 24.5 days.
- **Delivery time and lateness are different things.** RO takes 19.4 days on average but only 2.9% of its orders are late, which suggests its delivery estimates are generous. RJ takes 15.3 days, yet 12.1% of its orders are late, the highest rate among the three biggest markets (SP, RJ, MG).
- SP is the biggest market (42% of delivered orders) and one of the fastest and most reliable: 8.8 days and 4.5% late.

<details>
<summary>Show the SQL (Module B)</summary>

```sql
-- Module B: Delivery performance by state
-- Late = delivered after the estimated delivery date. States with fewer than 200 delivered orders are excluded.
SELECT
    customer_state,
    COUNT(*) AS delivered_orders,
    ROUND(AVG(delivery_days), 1) AS avg_delivery_days,
    ROUND(100.0 * COUNT(*) FILTER (WHERE days_vs_estimate > 0) / COUNT(*), 1) AS pct_late
FROM order_facts
WHERE order_status = 'delivered' AND days_vs_estimate IS NOT NULL
GROUP BY customer_state
HAVING COUNT(*) >= 200
ORDER BY pct_late DESC;
```

</details>

### 3. Does lateness drive bad reviews? (core question)

| Lateness bucket | Orders | Avg score | % 1-2 stars |
|---|---:|---:|---:|
| On time or early | 89,443 | 4.29 | 9.3 |
| Late 1-3 days | 1,852 | 3.29 | 32.1 |
| Late 4-7 days | 1,748 | 2.10 | 67.7 |
| Late 8+ days | 2,781 | 1.70 | 79.3 |

- **The penalty grows with every step of delay.** Average score falls and the share of bad reviews rises in each successive bucket.
- **Even a short delay matters.** Being 1-3 days late raises the share of 1-2 star reviews from 9.3% to 32.1%.
- **Late orders are 6.7% of reviewed deliveries but 32.5% of the bad reviews** (3,983 of 12,272), about five times their share.
- **But two-thirds of bad reviews (8,289) come from orders that arrived on time**, so lateness is a major risk factor, not the only one.

<details>
<summary>Show the SQL (Module C)</summary>

```sql
-- Module C1: Review score by lateness bucket
SELECT
    lateness_bucket,
    COUNT(*) AS orders,
    ROUND(AVG(review_score), 2) AS avg_score,
    ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2) / COUNT(*), 1) AS pct_1_2_stars
FROM order_facts
WHERE order_status = 'delivered'
    AND review_score IS NOT NULL
    AND lateness_bucket IS NOT NULL
GROUP BY lateness_bucket
ORDER BY lateness_bucket;

-- Module C2: How much of the bad review volume is late orders?
SELECT
    COUNT(*) FILTER (WHERE review_score <= 2) AS bad_reviews,
    COUNT(*) FILTER (WHERE review_score <= 2 AND days_vs_estimate > 0) AS bad_and_late,
    ROUND(100.0 * COUNT(*) FILTER (WHERE days_vs_estimate > 0) / COUNT(*), 1) AS pct_orders_late,
    ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2 AND days_vs_estimate > 0)
    / NULLIF(COUNT(*) FILTER (WHERE review_score <= 2), 0), 1) AS pct_of_bad_reviews_that_are_late
FROM order_facts
WHERE order_status = 'delivered'
    AND review_score IS NOT NULL
    AND days_vs_estimate IS NOT NULL;
```

</details>

Results: [results/late_vs_review.csv](results/late_vs_review.csv), [results/bad_reviews_late_share.csv](results/bad_reviews_late_share.csv)

### 4. Category concentration

Top 10 categories by revenue (full top 15 in [results/category_revenue.csv](results/category_revenue.csv)):

| Rank | Category | Revenue | Orders | Cumulative % |
|---:|---|---:|---:|---:|
| 1 | health_beauty | 1,233,132 | 8,647 | 9.3 |
| 2 | watches_gifts | 1,166,177 | 5,495 | 18.1 |
| 3 | bed_bath_table | 1,023,435 | 9,272 | 25.9 |
| 4 | sports_leisure | 954,853 | 7,530 | 33.1 |
| 5 | computers_accessories | 888,725 | 6,530 | 39.8 |
| 6 | furniture_decor | 711,928 | 6,307 | 45.2 |
| 7 | housewares | 615,629 | 5,743 | 49.9 |
| 8 | cool_stuff | 610,204 | 3,559 | 54.5 |
| 9 | auto | 578,967 | 3,810 | 58.9 |
| 10 | toys | 471,286 | 3,804 | 62.4 |

Revenue is spread across many categories: the largest accounts for 9.3%, the top 10 for 62.4% and the top 15 for 76.3%. Order volume and revenue rank differently: `bed_bath_table` has the most orders but ranks third on revenue, while `watches_gifts` has about 40% fewer orders and ranks second, because its orders are worth more. An order with items from several categories counts once in each, so the `orders` column should not be summed.

<details>
<summary>Show the SQL (Module D)</summary>

```sql
-- Module D: Category revenue with cumulative share
WITH cat AS (
    SELECT
        COALESCE(t.product_category_name_english, p.product_category_name, 'unknown') AS category,
        SUM(oi.price) AS revenue,
        COUNT(DISTINCT oi.order_id) AS orders
    FROM order_items oi
    JOIN orders o ON o.order_id = oi.order_id
    JOIN products p ON p.product_id = oi.product_id
    LEFT JOIN product_category_name_translation t
        ON t.product_category_name = p.product_category_name
    WHERE o.order_status = 'delivered'
    GROUP BY 1
)

SELECT
    Category,
    ROUND(revenue, 0) AS revenue,
    orders,
    RANK() OVER(ORDER BY revenue DESC) AS revenue_rank,
    ROUND(100.0 * SUM(revenue) OVER (
        ORDER BY revenue DESC
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) / SUM(revenue) OVER(), 1) AS cumulative_pct
FROM cat
ORDER BY revenue DESC
LIMIT 15;
```

</details>

### 5. Seller risk quartiles

627 sellers with at least 30 delivered orders, split into four equal groups by late-delivery rate (quartile 1 = highest late rate).

| Quartile | Sellers | Revenue | % of revenue | Avg review | Avg % late |
|---:|---:|---:|---:|---:|---:|
| 1 (most late) | 157 | 2,602,446 | 25.5 | 3.95 | 13.2 |
| 2 | 157 | 3,402,189 | 33.4 | 4.13 | 7.1 |
| 3 | 157 | 2,722,472 | 26.7 | 4.22 | 4.2 |
| 4 (least late) | 156 | 1,471,092 | 14.4 | 4.32 | 1.5 |

- Seller reliability and reviews move together at every step: the less reliable the quartile, the lower its average review.
- A quarter of this revenue (25.5%) sits with the sellers who deliver late most often. The exposure is spread across many sellers rather than a few large ones.
- These 627 sellers are about 20% of all 3,095 sellers but hold about 77% of total revenue.

<details>
<summary>Show the SQL (Module E)</summary>

```sql
-- Module E: Seller lateness quartiles
-- Sellers with fewer than 30 delivered orders are excluded.
WITH seller_orders AS (
    SELECT
        seller_id,
        order_id,
        SUM(price) AS revenue
    FROM order_items
    GROUP BY seller_id, order_id
),

seller_stats AS (
    SELECT
        so.seller_id,
        COUNT(*) AS orders,
        ROUND(SUM(so.revenue), 0) AS revenue,
        ROUND(AVG(f.review_score), 2) AS avg_review,
        ROUND(100.0 * AVG((f.days_vs_estimate > 0)::int), 1) AS pct_late
    FROM seller_orders so
    JOIN order_facts f ON f.order_id = so.order_id
    WHERE f.order_status = 'delivered' AND f.days_vs_estimate IS NOT NULL
    GROUP BY so.seller_id
    HAVING COUNT(*) >= 30
),

scored AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY pct_late DESC, seller_id) AS risk_quartile
    FROM seller_stats
)

SELECT
    risk_quartile,
    COUNT(*) AS sellers,
    SUM(revenue) AS revenue,
    ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER(), 1) AS pct_of_revenue,
    ROUND(AVG(avg_review), 2) AS avg_review,
    ROUND(AVG(pct_late), 1) AS avg_pct_late
FROM scored
GROUP BY risk_quartile
ORDER BY risk_quartile;
```

</details>

Results: [results/seller_quartiles.csv](results/seller_quartiles.csv)

### 6. Customer retention

<img src="images/retention_month1.png" alt="Share of each 2017 cohort ordering again in the month after their first purchase" width="700">

- **3.0% of customers** (2,801 of 93,358 with a delivered order) have ever placed a second order.
- Across the twelve 2017 monthly cohorts (42,131 customers), only **0.2% to 0.7%** ordered again in the month after their first purchase.
- The large November 2017 cohort (7,060 customers) did not retain better (0.6%) than quieter months, so promotional buyers were no more loyal.
- After the first month, each cohort has only a handful of returning customers per month, so growth has come from acquiring new customers, not from repeat purchases. Differences of a few customers between months are noise.

<details>
<summary>Show the SQL (Module F)</summary>

```sql
-- Module F1: Repeat purchase rate
WITH cust AS (
    SELECT
        customer_unique_id,
        COUNT(*) AS orders
    FROM order_facts
    WHERE order_status = 'delivered'
    GROUP BY 1
)

SELECT
    COUNT(*) AS customers,
    COUNT(*) FILTER (WHERE orders > 1) AS repeat_customers,
    ROUND(100.0 * COUNT(*) FILTER (WHERE orders > 1) / COUNT(*), 2) AS repeat_pct
FROM cust;

-- Module F2: Monthly cohort retention (2017 cohorts)
WITH first_order AS (
    SELECT
        customer_unique_id,
        MIN(purchase_month) AS cohort_month
    FROM order_facts
    WHERE order_status = 'delivered'
    GROUP BY 1
),

activity AS (
    SELECT
        DISTINCT f.customer_unique_id,
        fo.cohort_month,
        (EXTRACT(YEAR FROM AGE(f.purchase_month, fo.cohort_month)) * 12
        + EXTRACT(MONTH FROM AGE(f.purchase_month, fo.cohort_month)))::INT AS month_number
    FROM order_facts f
    JOIN first_order fo
        ON fo.customer_unique_id = f.customer_unique_id
    WHERE f.order_status = 'delivered'
)

SELECT
    cohort_month,
    month_number,
    COUNT(*) AS active_customers,
    ROUND(100.0 * COUNT(*) /
        FIRST_VALUE(COUNT(*)) OVER (PARTITION BY cohort_month ORDER BY month_number), 1) AS retention_pct
FROM activity
WHERE cohort_month BETWEEN '2017-01-01' AND '2017-12-01'
GROUP BY cohort_month, month_number
ORDER BY cohort_month, month_number;
```

</details>

Results: [results/cohort_retention.csv](results/cohort_retention.csv)

### 7. Query performance

I compared two queries on `order_items` (112,650 rows) with and without an index on `seller_id`, using `EXPLAIN (ANALYZE, BUFFERS)`.

| Test | With index | Without index |
|---|---|---|
| Lookup of one seller (45 rows) | Bitmap Index Scan, 0.066 ms | Seq Scan, 7.715 ms |
| Aggregation across all sellers | Index Scan + Incremental Sort, 130.246 ms | Seq Scan + Sort spilling 9,112 kB to disk, 220.038 ms |

The index made the single seller lookup about 117 times faster. It also sped up the full aggregation by about 1.7 times, by providing a partial sort order that avoided a disk-based sort. Details and caveats: [docs/performance_notes.md](docs/performance_notes.md). Raw output: [docs/performance_raw_output.txt](docs/performance_raw_output.txt).

## Recommendations

These follow from the findings above and are suggestions, not proven causal remedies.

1. **Monitor seller delivery reliability.** Track each seller's late rate and flag those in the worst quartile (13.2% late on average, 25.5% of revenue). *Metric to watch:* percentage of orders late, and average review score by seller.
2. **Recalibrate delivery estimates by state, not only speed.** Northeastern states have the highest late rates (13.8% to 21.4% in AL, MA, SE, PI, CE), while a state like RO is slow but rarely late. *Metric to watch:* late rate by state, and the gap between estimated and actual delivery.
3. **Treat a late delivery as a service-recovery moment.** A 1-3 day delay already triples the bad review rate, and 8+ days brings it to 79.3%. Proactive messaging or compensation for late orders is worth testing. *Metric to watch:* bad-review rate among late orders.
4. **Look beyond delivery for the other two-thirds of bad reviews.** Most bad reviews come from on-time orders. A next step is analysing review comments by category. *Metric to watch:* bad review rate by product category.
5. **Test retention efforts after the first purchase.** With only 3.0% of customers ordering again, even small gains in repeat purchases could matter. *Metric to watch:* share of customers ordering again within 90 days.

## How to reproduce

**Requirements:** PostgreSQL and `psql` (built and tested on 18).

```bash
git clone https://github.com/endahani/olist-sql-analysis.git
cd olist-sql-analysis
```

1. Download the dataset from [Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) and place these 8 CSV files in `data/raw/`: `olist_customers_dataset.csv`, `olist_sellers_dataset.csv`, `olist_products_dataset.csv`, `product_category_name_translation.csv`, `olist_orders_dataset.csv`, `olist_order_items_dataset.csv`, `olist_order_payments_dataset.csv`, `olist_order_reviews_dataset.csv`.
2. Create the database and run the scripts in order, from the repo root:

```bash
createdb -h localhost -U postgres olist
psql -h localhost -U postgres -d olist -f sql/01_schema.sql
psql -h localhost -U postgres -d olist -f sql/02_load.sql
psql -h localhost -U postgres -d olist -f sql/03_data_quality.sql
psql -h localhost -U postgres -d olist -f sql/04_views.sql
psql -h localhost -U postgres -d olist -f sql/05_analysis.sql
psql -h localhost -U postgres -d olist -f sql/06_performance.sql
```

3. Check your row counts against the load verification table above. The row counts print at the end of `02_load.sql`.

## Limitations

- **Association, not causation.** Late delivery is strongly associated with bad reviews, but product quality, price and other factors were not controlled for.
- **Reviews are voluntary,** and unhappy customers are more likely to leave one.
- **Only delivered orders are analysed,** so findings say nothing about cancelled or undelivered orders.
- **"Late" is measured against the platform's own estimate,** not against what the customer expected.
- **Trends cover January 2017 to August 2018.** Earlier and later months have too few orders for reliable trends. The data ends in october 2018, so any decline in late 2018 cannot be followed further.
- **State results cover 23 states** with at least 200 delivered orders; the rest (333 orders in total) are excluded.
- **Seller results cover 627 of 3,095 sellers** (those with at least 30 delivered orders), averaging each seller equally regardless of size.
- **Retention covers customers' behavior on this platform only.** A customer buying elsewhere, or returning under a different account, cannot be seen.
- **Currency is assumed to be BRL** (see Definitions).

## Repository structure
```
├── README.md
├── LICENSE
├── sql/
|   ├── 01_schema.sql       tables, keys and constraints
|   ├── 02_load.sql         CSV loading, row count check, indexes
|   ├── 03_data_quality.sql audit queries
|   ├── 04_views.sql        order_facts view
|   ├── 05_analysis.sql     module A-F
|   └── 06_performance.sql  EXPLAIN ANALYZE comparison
├── results/                CSV exports of every module
├── images/                 charts used in this README
├── docs/
|   ├── data_quality_notes.md
|   ├── performance_notes.md
|   └── performance_raw_output.txt
└── data/raw/               (not committed) place Kaggle CSVs here
```

## Skills demonstrated

Schema design · Bulk loading · Data quality auditing · Views and CTEs · Window functions (`LAG`, `RANK`, `NTILE`, `FIRST_VALUE`, `ROW_NUMBER`) · Cohort analysis · Indexing and `EXPLAIN ANALYZE` · Business storytelling

## Credits

Dataset: Olist, via Kaggle, licensed CC BY-NC-SA 4.0.

## Author

**Emmanuel** · [GitHub](https://github.com/endahani)