-- =============================================================================
-- The query for the partition-pruning test (bin/run-tests.sh pruning): Black
-- Friday 2025. It filters on order_ts only; the table is partitioned by
-- months(order_ts), so Iceberg should read just the November 2025 file and skip
-- all others using manifest metadata, without opening them.
-- The test reads Iceberg's scan metrics ("number of result data files",
-- "number of skipped data files") from Spark's event log, so keep this file to
-- exactly one query: the metrics are matched to it by name.
-- =============================================================================
SELECT count(*) AS black_friday_orders
FROM iceberg.galaxberg.orders
WHERE order_ts >= TIMESTAMP '2025-11-28 00:00:00 Europe/Zurich'
  AND order_ts <  TIMESTAMP '2025-11-29 00:00:00 Europe/Zurich';
