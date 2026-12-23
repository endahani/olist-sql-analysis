-- Module A: Monthly revenue trend
-- Months with fewer than 500 delivered orders are excluded (see docs/data_quality_notes.md, Check 1)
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

-- Module F1: Repeate purchase rate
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