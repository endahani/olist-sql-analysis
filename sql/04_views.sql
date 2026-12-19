CREATE OR REPLACE VIEW order_facts AS
WITH items AS (
    SELECT
        order_id,
        SUM(price) AS items_revenue,
        SUM(freight_value) AS freight,
        COUNT(*) AS item_count
    FROM order_items
    GROUP BY order_id
),

latest_review AS (
    SELECT
        order_id,
        review_score
    FROM (
        SELECT
            order_id,
            review_score,
            ROW_NUMBER() OVER (
                PARTITION BY order_id
                ORDER BY review_answer_timestamp DESC NULLS LAST, review_pk DESC
            ) AS rn
        FROM order_reviews
    ) x
    WHERE rn = 1
),

base AS (
    SELECT
        o.order_id,
        c.customer_unique_id,
        c.customer_state,
        o.order_status,
        DATE_TRUNC('month', o.order_purchase_timestamp)::DATE as purchase_month,
        i.items_revenue,
        i.freight,
        i.item_count,
        r.review_score,
        ROUND(EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400.0, 1) AS delivery_days,
        (o.order_delivered_customer_date::DATE - o.order_estimated_delivery_date::DATE) AS days_vs_estimate
    FROM orders o
    JOIN customers c
        ON c.customer_id = o.customer_id
    LEFT JOIN items i
        ON i.order_id = o.order_id
    LEFT JOIN latest_review r ON r.order_id = o.order_id
)

SELECT
    *,
    CASE
        WHEN days_vs_estimate IS NULL THEN NULL
        WHEN days_vs_estimate <= 0 THEN '1 On time or early'
        WHEN days_vs_estimate <= 3 THEN '2 Late 1-3 days'
        WHEN days_vs_estimate <= 7 THEN '3 Late 4-7 days'
        ELSE '4 Late 8+ days'
    END AS lateness_bucket
FROM base;