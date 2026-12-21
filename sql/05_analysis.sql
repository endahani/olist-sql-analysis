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