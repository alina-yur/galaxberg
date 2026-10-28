-- =============================================================================
-- Ingestion strategy 3 of 3: FULL COMPARISON, for small tables without an
-- updated_at column: cantons, warehouses, categories, sellers, products,
-- customers.
--
-- Without updated_at there is no cheap way to ask PostgreSQL "what changed?".
-- These tables are small (at most 100,000 rows in the large dataset), so we
-- read all of them and let Spark compare them with Iceberg:
--   * rows in PostgreSQL that differ from Iceberg (new or changed) -> upsert
--   * keys in Iceberg that PostgreSQL no longer has (deleted)      -> delete
-- Unlike the watermark, this also sees deletes. The cost is a full read of the
-- table on every run, which grows with the table: at millions of rows you would
-- add updated_at (and a soft-delete flag) in PostgreSQL, or use change data
-- capture.
--
-- This is a TEMPLATE. bin/ingest-to-iceberg.sh fills in ${table} and
-- ${key_match} (the primary key as a join condition, e.g.
-- t.customer_id = s.customer_id) per table.
--
-- One atomic commit per table, and no commit at all when nothing changed.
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

-- The difference between the two sides, with a flag for deleted keys.
-- EXCEPT returns the PostgreSQL rows that have no identical row in Iceberg,
-- i.e. new rows and new versions of changed rows. It compares whole rows,
-- column by column, which is why the Iceberg DDL keeps PostgreSQL's column order.
CACHE TABLE ${table}_batch AS
SELECT d.*, false AS _deleted
FROM (SELECT * FROM pg_${table} EXCEPT SELECT * FROM iceberg.galaxberg.${table}) d
UNION ALL
SELECT t.*, true AS _deleted
FROM iceberg.galaxberg.${table} t
LEFT ANTI JOIN pg_${table} s ON ${key_match};

SELECT '${table}' AS table_name, 'full-compare' AS strategy, count(*) AS changed_rows,
       count_if(_deleted) AS of_which_deleted
FROM ${table}_batch;

-- One MERGE applies all three kinds of change. UPDATE SET * and INSERT * take
-- the columns the target has, so the extra _deleted column is not written.
DECLARE OR REPLACE VARIABLE upsert STRING;
SET VAR upsert = (SELECT IF(count(*) = 0,
  'SELECT ''${table}: no changes, nothing to commit'' AS result',
  'MERGE INTO iceberg.galaxberg.${table} t
   USING ${table}_batch s
   ON ${key_match}
   WHEN MATCHED AND s._deleted THEN DELETE
   WHEN MATCHED THEN UPDATE SET *
   WHEN NOT MATCHED AND NOT s._deleted THEN INSERT *')
  FROM ${table}_batch);
EXECUTE IMMEDIATE upsert;

UNCACHE TABLE ${table}_batch;
