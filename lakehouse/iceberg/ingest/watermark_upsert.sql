-- =============================================================================
-- Ingestion strategy 1 of 3: WATERMARK UPSERT, for tables whose rows change and
-- that have an updated_at column: orders, payments, returns, inventory.
--
--   PostgreSQL --(Spark JDBC, only changed rows)--> Spark --(MERGE: Parquet files)--> SeaweedFS (S3)
--                                                      \--(commit: swap metadata pointer)--> iceberg_catalog DB
--
-- This is a TEMPLATE. bin/ingest-to-iceberg.sh fills in the ${...} placeholders
-- per table (see the table list there), for example for orders:
--   ${table}        orders
--   ${key_match}    t.order_id = s.order_id     (the primary key, as a join condition)
--   ${split_column} order_id                    (column for parallel reads)
--   ${split_upper}  100000                      (its current maximum in PostgreSQL)
--
-- Pattern: high-water mark + idempotent upsert. The high-water mark (or
-- watermark) is how far the last run got, like a resume token; an upsert
-- updates a row if its key exists and inserts it otherwise.
--   1. watermark = newest updated_at already in Iceberg (1970 on the first run)
--   2. read from PostgreSQL only rows with updated_at >= watermark
--   3. MERGE them into Iceberg by primary key: new rows are inserted, changed
--      rows (e.g. an order going from 'paid' to 'shipped') are updated
--
-- Each run is ONE atomic Iceberg commit per table: readers see the table before
-- or after, never in between. Re-running with no changes commits nothing.
-- The first run is simply a MERGE into an empty table, i.e. a full load.
--
-- Known limits of watermark ingestion. Production would use CDC (change data
-- capture: a tool such as Debezium reads PostgreSQL's write-ahead log, its
-- internal journal of every change), which needs Kafka: out of scope here.
--   * Hard DELETEs in PostgreSQL are not seen. Galaxberg never deletes these
--     rows (cancelling or refunding is a status change), so this is acceptable.
--   * A transaction that commits late with an older updated_at could be missed.
--     The >= comparison plus a safety overlap (below) narrows that window.
--   * It relies on every writer setting updated_at. In production a trigger in
--     PostgreSQL would guarantee that; here the application (generator, demos)
--     sets it.
-- =============================================================================

-- 1. The high-water mark, minus a 10-minute overlap. Rows in the overlap are
--    read again but filtered out in step 2 if Iceberg already has them.
DECLARE OR REPLACE VARIABLE watermark TIMESTAMP;
SET VAR watermark = (
  SELECT coalesce(max(updated_at) - INTERVAL 10 MINUTES, TIMESTAMP '1970-01-01 00:00:00 UTC')
  FROM iceberg.galaxberg.${table});

-- 2. A temporary view over the PostgreSQL table. Nothing is read yet; Spark
--    only learns the schema. The read is split into 4 range queries on
--    ${split_column} that run in parallel, like splitting a list for a parallel
--    stream. The bounds only decide where the ranges split; rows outside
--    them are not lost, they land in the first or last range. fetchsize makes
--    the PostgreSQL driver stream rows instead of buffering the whole result.
CREATE OR REPLACE TEMPORARY VIEW pg_${table}
USING jdbc
OPTIONS (
  url             'jdbc:postgresql://postgres:5432/galaxberg',
  user            'galaxberg',
  password        'galaxberg',
  dbtable         'marketplace.${table}',
  partitionColumn '${split_column}',
  lowerBound      '1',
  upperBound      '${split_upper}',
  numPartitions   '4',
  fetchsize       '10000'
);

-- The variable is a constant by the time the query is planned, so Spark pushes
-- "updated_at >= <watermark>" into the SQL it sends to PostgreSQL (visible as
-- PushedFilters in EXPLAIN). Only changed rows cross the network.
-- LEFT ANTI JOIN keeps only the source rows that have NO match on the right:
-- here, rows Iceberg doesn't have yet in this version (re-read because of the
-- 10-minute overlap). So an unchanged source yields an empty batch and
-- nothing is committed.
CACHE TABLE ${table}_batch AS
SELECT s.*
FROM pg_${table} s
LEFT ANTI JOIN iceberg.galaxberg.${table} t
  ON ${key_match} AND t.updated_at >= s.updated_at
WHERE s.updated_at >= watermark;

SELECT '${table}' AS table_name, 'watermark' AS strategy, count(*) AS changed_rows,
       watermark AS read_changes_since
FROM ${table}_batch;

-- 3. Upsert by primary key. The key is unique in the source (PostgreSQL
--    primary key), and MERGE fails loudly if one target row matches several
--    source rows, so duplicates cannot sneak in.
--    Iceberg's default for MERGE is copy-on-write: each data file that holds an
--    updated row is rewritten. Milestone 4 compares this with merge-on-read.
--
--    An empty MERGE would still commit an empty snapshot, which clutters the
--    table history. So the statement is chosen first and then executed:
--    EXECUTE IMMEDIATE runs a SQL string. (Spark's BEGIN ... IF ... END
--    scripting would read better, but the spark-sql CLI splits scripts on ';'.)
DECLARE OR REPLACE VARIABLE upsert STRING;
SET VAR upsert = (SELECT IF(count(*) = 0,
  'SELECT ''${table}: no changes, nothing to commit'' AS result',
  'MERGE INTO iceberg.galaxberg.${table} t
   USING ${table}_batch s
   ON ${key_match}
   WHEN MATCHED THEN UPDATE SET *
   WHEN NOT MATCHED THEN INSERT *')
  FROM ${table}_batch);
EXECUTE IMMEDIATE upsert;

UNCACHE TABLE ${table}_batch;
