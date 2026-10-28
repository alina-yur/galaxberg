-- =============================================================================
-- Smoke test for `bin/ingest-to-iceberg.sh`: the Iceberg copy of orders must match
-- PostgreSQL exactly. Fails (non-zero exit) via raise_error() on any mismatch.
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

-- Row counts, money totals, time range and status mix, computed on both sides.
CREATE OR REPLACE TEMPORARY VIEW fingerprint AS
SELECT 'postgres' AS side, count(*) AS n, sum(total_chf) AS total, sum(vat_chf) AS vat,
       min(order_ts) AS first_ts, max(order_ts) AS last_ts,
       count_if(status = 'delivered') AS delivered, count_if(promo_code IS NOT NULL) AS promo,
       count(DISTINCT customer_id) AS customers
FROM pg_orders
UNION ALL
SELECT 'iceberg', count(*), sum(total_chf), sum(vat_chf), min(order_ts), max(order_ts),
       count_if(status = 'delivered'), count_if(promo_code IS NOT NULL), count(DISTINCT customer_id)
FROM iceberg.galaxberg.orders;

SELECT * FROM fingerprint;

SELECT CASE WHEN count(DISTINCT n, total, vat, first_ts, last_ts, delivered, promo, customers) = 1
            THEN 'OK: Iceberg orders match PostgreSQL'
            ELSE raise_error('Iceberg orders do not match PostgreSQL (see fingerprint above)')
       END AS result
FROM fingerprint;

-- Row-level check: no order differs in any column (EXCEPT ALL in both directions).
SELECT CASE WHEN count(*) = 0 THEN 'OK: no row-level differences'
            ELSE raise_error(concat(count(*), ' rows differ between PostgreSQL and Iceberg'))
       END AS result
FROM ((SELECT * FROM pg_orders EXCEPT ALL SELECT * FROM iceberg.galaxberg.orders)
      UNION ALL
      (SELECT * FROM iceberg.galaxberg.orders EXCEPT ALL SELECT * FROM pg_orders));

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
