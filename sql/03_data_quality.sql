-- ====================================================
-- Data quality audit. Eah check returns what
-- docs/data_quality_note.md needs for that check.
-- ====================================================

-- Check 1a: Date range
SELECT MIN(order_purchase_timestamp) AS first_purchase,
    MAX(order_purchase_timestamp) AS last_purchase
FROM orders;

-- Check 1b: Orders per month (use this to spot sparse or partial month)
SELECT
    DATE_TRUNC('month', order_purchase_timestamp)::DATE AS purchase_month,
    COUNT(*) AS orders
FROM orders
GROUP BY 1
ORDER BY 1;

-- Check 2: Order status mix (counts and share)
SELECT order_status,
    COUNT(*) AS orders,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER() , 1) AS pct_of_orders
FROM orders
GROUP BY 1
ORDER BY 2 DESC;

-- Check 3: Delivery orders with no delivery date
SELECT COUNT(*) AS delivered_without_date
FROM orders
WHERE order_status = 'delivered'
    AND order_delivered_customer_date IS NULL;

-- Check 4: Impossible dates (delivered before purchase)
SELECT COUNT(*) AS delivered_before_purchase
FROM orders
WHERE order_purchase_timestamp > order_delivered_customer_date;

-- Check 5: Orders with no items (total, and how many are delivered)
SELECT
    COUNT(*) orders_without_items,
    COUNT(*) FILTER (WHERE o.order_status = 'delivered') AS of_which_delivered
FROM orders o
WHERE NOT EXISTS (
        SELECT 1
        FROM order_items oi
        WHERE oi.order_id = o.order_id
    );

-- Check 6: Duplicate reviews_ids
SELECT COUNT(*) AS duplicated_review_ids
FROM (
        SELECT review_id
        FROM order_reviews
        GROUP BY 1
        HAVING COUNT(*) > 1
    );

-- Chek 7: Orders with more than one review
SELECT COUNT(*) AS orders_with_multiple_reviews
FROM (
        SELECT order_id
        FROM order_reviews
        GROUP BY 1
        HAVING COUNT(*) > 1
    );

-- Check 8: customer_id vs real customers
SELECT COUNT(*) AS customer_ids,
    COUNT(DISTINCT customer_unique_id) AS real_customers
FROM customers;

-- Check 9a: Products with no categories
SELECT COUNT(*) products_without_ategory
FROM products
WHERE product_category_name IS NULL;

-- Check 9b: Categories with no English translation
SELECT DISTINCT p.product_category_name AS category_without_translation
FROM products p
LEFT JOIN product_category_name_translation t
    ON p.product_category_name = t.product_category_name
WHERE t.product_category_name IS NULL AND p.product_category_name IS NOT NULL;