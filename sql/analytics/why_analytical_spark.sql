-- =============================================================================
-- The same revenue-per-canton question in Spark on Iceberg, as a plan. Look at
-- the "Output" of the two BatchScan steps: Spark asks Parquet for only the
-- columns the query uses (3 of 19 in orders, 3 of 11 in order_items). Row storage in
-- PostgreSQL has to read whole rows; columnar Parquet skips the other columns
-- entirely. This is column pruning, the main reason scans are cheap here.
-- =============================================================================
SELECT '=== Spark plan for revenue per canton: see Output of each BatchScan (columns actually read) ===' AS ` `;
EXPLAIN FORMATTED
SELECT o.shipping_canton, sum(i.line_total_chf - i.vat_chf) AS net_revenue_chf
FROM iceberg.galaxberg.order_items i JOIN iceberg.galaxberg.orders o ON o.order_id = i.order_id
WHERE o.status <> 'cancelled'
GROUP BY o.shipping_canton;
