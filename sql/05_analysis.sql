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