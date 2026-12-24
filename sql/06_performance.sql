-- Query performance with and without index
CREATE INDEX IF NOT EXISTS idx_items_seller ON order_items(seller_id);
ANALYZE order_items;

-- Pick a mid-sized seller for the lookup
SELECT seller_id AS sid
FROM order_items
GROUP BY seller_id
ORDER BY COUNT(*) DESC, seller_id
OFFSET 500 LIMIT 1
\gset

SELECT COUNT(*) AS rows_for_this_seller
FROM order_items
WHERE seller_id = :'sid';

-- TEST 1: lookup of one seller
\echo '=== TEST 1 WITH INDEX: run 1 (warm-up) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    COUNT(*) AS items,
    SUM(price) AS revenue
FROM order_items
WHERE seller_id = :'sid';

\echo '=== TEST 1 WITH INDEX: run 2 (record) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    COUNT(*) AS items,
    SUM(price) AS revenue
FROM order_items
WHERE seller_id = :'sid';

BEGIN;
DROP INDEX idx_items_seller;

\echo '=== TEST 1 WITHOUT INDEX: run 1 (warm-up) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    COUNT(*) AS items,
    SUM(price) AS revenue
FROM order_items
WHERE seller_id = :'sid';

\echo '=== TEST 1 WITHOUT INDEX: run 2 (record) ==='
EXPLAIN(ANALYZE, BUFFERS)
SELECT
    COUNT(*) AS items,
    SUM(price) AS revenue
FROM order_items
WHERE seller_id = :'sid';

ROLLBACK;

-- TEST 2: aggregation across all sellers
\echo '=== TEST 2 WITH INDEX: run 1 (warm-up) ==='
EXPLAIN(ANALYZE, BUFFERS)
SELECT
    seller_id,
    COUNT(DISTINCT order_id) AS orders,
    SUM(price) AS revenue
FROM order_items
GROUP BY seller_id;

\echo '=== TEST 2 WITH INDEX: run 2 (record) ==='
EXPLAIN(ANALYZE, BUFFERS)
SELECT
    seller_id,
    COUNT(DISTINCT order_id) AS orders,
    SUM(price) AS revenue
FROM order_items
GROUP BY seller_id;

BEGIN;
DROP INDEX idx_items_seller;

\echo '=== TEST 2 WITHOUT INDEX: run 1 (warm-up) ==='
EXPLAIN(ANALYZE, BUFFERS)
SELECT
    seller_id,
    COUNT(DISTINCT order_id) AS orders,
    SUM(price) AS revenue
FROM order_items
GROUP BY seller_id;

\echo '=== TEST 2 WITHOUT INDEX: run 2 (record) ==='
EXPLAIN(ANALYZE, BUFFERS)
SELECT
    seller_id,
    COUNT(DISTINCT order_id) AS orders,
    SUM(price) AS revenue
FROM order_items
GROUP BY seller_id;

ROLLBACK;

-- Confirm the index is restored
SELECT indexname
FROM pg_indexes
WHERE tablename = 'order_items' AND indexname ='idx_items_seller';