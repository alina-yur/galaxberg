-- =============================================================================
-- Test template: the Iceberg copy of one table must equal PostgreSQL exactly.
-- bin/run-tests.sh fills in ${table} for each of the 11 tables.
--
-- EXCEPT ALL in both directions compares whole rows, column by column, and
-- also counts duplicates: "rows in PostgreSQL that Iceberg lacks" plus "rows in
-- Iceberg that PostgreSQL lacks" must both be empty. That is stronger than
-- comparing counts or sums, where two errors could cancel each other out.
-- Fails (raise_error -> spark-sql exits 1) on any difference.
-- =============================================================================

CREATE OR REPLACE TEMPORARY VIEW pg_${table}
USING jdbc
OPTIONS (
  url       'jdbc:postgresql://postgres:5432/galaxberg',
  user      'galaxberg',
  password  'galaxberg',
  dbtable   'marketplace.${table}',
  fetchsize '10000'
);

SELECT CASE WHEN missing + extra = 0
            THEN concat('OK: ${table} matches PostgreSQL (', n, ' rows)')
            ELSE raise_error(concat('${table}: ', missing, ' rows missing in Iceberg, ', extra,
                                    ' rows in Iceberg that PostgreSQL does not have'))
       END AS result
FROM (SELECT (SELECT count(*) FROM (SELECT * FROM pg_${table} EXCEPT ALL SELECT * FROM iceberg.galaxberg.${table})) AS missing,
             (SELECT count(*) FROM (SELECT * FROM iceberg.galaxberg.${table} EXCEPT ALL SELECT * FROM pg_${table})) AS extra,
             (SELECT count(*) FROM iceberg.galaxberg.${table}) AS n);
