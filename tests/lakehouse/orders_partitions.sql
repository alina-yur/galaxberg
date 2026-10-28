-- =============================================================================
-- Test: orders' hidden partitioning put every order into the right month.
-- (Row-by-row equality of all tables is tests/lakehouse/table_matches_postgres.sql.)
-- Fails (non-zero exit) via raise_error() on any mismatch.
-- Run with `bin/run-tests.sh iceberg`.
-- =============================================================================

CREATE OR REPLACE TEMPORARY VIEW pg_orders
USING jdbc
OPTIONS (
  url      'jdbc:postgresql://postgres:5432/galaxberg',
  user     'galaxberg',
  password 'galaxberg',
  dbtable  'marketplace.orders',
  fetchsize '10000'
);

-- Hidden partitioning put every order into the right month: for each month, the
-- number of orders Iceberg stores in that partition equals PostgreSQL's count.
-- This does not depend on the seed's date range, so new orders (e.g. from
-- `bin/test-incremental-ingest.sh`, dated today) simply add a partition.
--
-- Two details an expert might ask about:
-- * Iceberg's month() transform works in UTC (the spec defines timestamptz
--   transforms on UTC), so an order placed at 00:23 on 1 Jan in Zurich belongs
--   to December. The PostgreSQL side converts the session time zone to UTC first,
--   then numbers months since 1970-01 the way Iceberg stores them (647 = 2023-12).
-- * `_partition` is a metadata column Iceberg adds to every row in Spark. Counting
--   real rows (not the `.partitions` metadata table's record_count) stays correct
--   once delete files exist (merge-on-read), where record_count overcounts.
CREATE OR REPLACE TEMPORARY VIEW month_counts AS
SELECT coalesce(pg.month, ice.month) AS month, pg.n AS postgres_n, ice.n AS iceberg_n
FROM (SELECT (year(utc) - 1970) * 12 + month(utc) - 1 AS month, count(*) AS n
      FROM (SELECT to_utc_timestamp(order_ts, current_timezone()) AS utc FROM pg_orders)
      GROUP BY 1) pg
FULL OUTER JOIN
     (SELECT _partition.order_ts_month AS month, count(*) AS n
      FROM iceberg.galaxberg.orders GROUP BY 1) ice
  ON pg.month = ice.month;

SELECT CASE WHEN count_if(postgres_n IS DISTINCT FROM iceberg_n) = 0
            THEN concat('OK: ', count(*), ' monthly partitions, each with the same orders as PostgreSQL')
            ELSE raise_error(concat(count_if(postgres_n IS DISTINCT FROM iceberg_n),
                 ' months differ (query month_counts to see them)'))
       END AS result
FROM month_counts;
