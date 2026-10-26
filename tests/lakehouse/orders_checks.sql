-- =============================================================================
-- Smoke test for `make ingest`: the Iceberg copy of orders must match
-- PostgreSQL exactly. Fails (non-zero exit) via raise_error() on any mismatch.
-- Run with `make test-ingest`.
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

-- Hidden partitioning really happened: one partition per month of data.
SELECT CASE WHEN count(*) BETWEEN 24 AND 25 THEN concat('OK: ', count(*), ' monthly partitions')
            ELSE raise_error(concat('expected 24-25 monthly partitions, found ', count(*)))
       END AS result
FROM iceberg.galaxberg.orders.partitions;
