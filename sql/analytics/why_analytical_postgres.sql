-- =============================================================================
-- Why the Step C questions are analytical workloads: the evidence from
-- PostgreSQL's own query plans. Run by bin/run-analytics.sh (read-only).
--
-- EXPLAIN (ANALYZE, BUFFERS) runs a query and reports what the database
-- actually did: which access path, how many rows each step produced, and how
-- many 8 KB pages ("buffers") it touched. Compare:
--   1. a typical shop (OLTP) query: one customer's recent orders
--   2. an analytical question: revenue per canton over two years
-- =============================================================================
\set ON_ERROR_STOP on
SET search_path = marketplace;
\pset pager off

\echo
\echo '=== 1. OLTP: "my last 5 orders" for one customer. Expect an Index Scan touching a handful of rows and pages.'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT order_id, order_ts, status, total_chf
FROM orders WHERE customer_id = 4711
ORDER BY order_ts DESC LIMIT 5;

\echo
\echo '=== 2. Analytics: revenue per canton. Expect Seq Scans reading every order and every order line.'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT o.shipping_canton, sum(i.line_total_chf - i.vat_chf) AS net_revenue_chf
FROM order_items i JOIN orders o USING (order_id)
WHERE o.status <> 'cancelled'
GROUP BY o.shipping_canton;

\echo
\echo '=== Table sizes: the analytical query has to read all of this, because it needs every row'
SELECT relname AS table_name,
       n_live_tup AS rows,
       pg_size_pretty(pg_relation_size(relid)) AS heap_size
FROM pg_stat_user_tables
WHERE schemaname = 'marketplace' AND relname IN ('orders', 'order_items')
ORDER BY relname;
