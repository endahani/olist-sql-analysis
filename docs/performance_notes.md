# Performance Notes

**Table tested:** `order_items` (112, 650 rows, 3,095 distinct sellers)
**Index tested:** `idx_items_seller` on `order_items(seller_id)`
**Method:** `EXPLAIN (ANALYZE, BUFFERS)`. Each query was run twice and the second run recorded. The index was dropped inside a transaction and restored with `ROLLBACK`.
**Script:** [sql/06_performance.sql](../sql/06_performance.sql) | **Raw output:** [performance_raw_output.txt](performance_raw_output.txt)

## Test 1: lookup of a single seller

Query: item count and revenue for one seller with 45 rows.

| Scenario | Scan type | Buffers touched | Execution time |
|---|---|---:|---:|
| With the index | Bitmap Index Scan + Bitmap Heap Scan | 40 | 0.066 ms |
| Without index | Seq Scan | 2,320 | 7.715 ms |

**What changed:** Without the index, PostgreSQL scanned all 112,650 rows and discarded 112,605 of them to find 45. With the index it jumped straight to the matching rows. Execution time fell from 7.715 ms to 0.066 ms, about 117 times faster, and the buffers touched dropped from 2,320 to 40.

## Test 2: aggregation across all sellers

Query: distinct orders and revenue per seller, for every seller.

| Scenario | Plan | Buffers touched | Execution time |
|---|---|---:|---:|
| With the index | Index Scan + Incremental Sort | 93,361 | 130.246 ms |
| Without index | Seq Scan + full sort (spilled 9,112 kB to disk) | 2,320 | 220.038 ms |

**What changed:** the query needs rows ordered by `seller_id`, `order_id` for `COUNT(DISTINCT order_id)`. Without the index, PostgreSQL scanned the whole table and sorted all 112,650 rows, and the sort did not fit in memory, so it spilled to disk. With the index, rows come out already ordered by `seller_id`, so only a small sort inside each seller was needed, which avoided the disk spill. Execution time fell from 220.038 ms to 130.246 ms, about 1.7 times faster.

**Trade-offs:** the indexed plan touched many more buffers (93,361 vs 2,320) because it follows the index through the table instead of reading it in order. Here every buffer was already in memory, so it was still faster, but the advantage could shrink or reverse if the data had to be read from disk.

## Takeaways

- An index pays off most when a query picks a few rows out of many (Test 1: 45 of 112,650).
- An index can also help a full-table aggregation, here by providing a partial sort order. In this case it avoided a disk-based sort, although the gain was much smaller (Test 2: about 1.7 times).
- Foreign key columns are not indexed automatically in PostgreSQL, so `02_load.sql` creates these indexes after the bulk load.

## Limitations

- Single session on one machine; timings vary from run to run. The warm-up and recorded runs differ by up to about 15% (with the index in Test 2: 113.969 ms and 130.246 ms), which is smaller than the gap between the two scenarios.
- The table is small (about 112k rows), so absolute times are small. The patterns matter more than the milliseconds.
- All data was served from cache, so results with a cold cache could differ.