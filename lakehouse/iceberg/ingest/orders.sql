-- =============================================================================
-- Step B: incremental ingestion of marketplace.orders (PostgreSQL) into
-- iceberg.galaxberg.orders.
--
--   PostgreSQL --(Spark JDBC, only changed rows)--> Spark --(MERGE: Parquet files)--> SeaweedFS (S3)
--                                                      \--(commit: swap metadata pointer)--> iceberg_catalog DB
--
-- Pattern: high-water mark + idempotent upsert. The high-water mark (or
-- watermark) is how far the last run got, like a resume token; an upsert
-- updates a row if its key exists and inserts it otherwise.
--   1. watermark = newest updated_at already in Iceberg (1970 on the first run)
--   2. read from PostgreSQL only rows with updated_at >= watermark
--   3. MERGE them into Iceberg by primary key: new orders are inserted,
--      changed orders (e.g. 'paid' -> 'shipped') are updated
--
-- Each run is ONE atomic Iceberg commit: readers see the table before or after,
-- never in between. Re-running with no changes in PostgreSQL commits nothing.
-- The first run is simply a MERGE into an empty table, i.e. a full load.
--
-- Run with `bin/ingest-to-iceberg.sh` (after lakehouse/iceberg/ddl/orders.sql).
-- ${max_order_id} is passed in by bin/ingest-to-iceberg.sh (SELECT max(order_id) in PostgreSQL).
--
-- Known limits of watermark ingestion. Production would use CDC (change data
-- capture: a tool such as Debezium reads PostgreSQL's write-ahead log, its
-- internal journal of every change), which needs Kafka: out of scope here.
--   * Hard DELETEs in PostgreSQL are not seen. Galaxberg never deletes orders
--     (cancellation is a status), so this is acceptable here.
--   * A transaction that commits late with an older updated_at could be missed.
--     The >= comparison plus a safety overlap (below) narrows that window.
-- =============================================================================

-- 1. The high-water mark, minus a 10-minute overlap. Rows in the overlap are
--    read again but filtered out in step 2 if Iceberg already has them.
DECLARE OR REPLACE VARIABLE watermark TIMESTAMP;
SET VAR watermark = (
  SELECT coalesce(max(updated_at) - INTERVAL 10 MINUTES, TIMESTAMP '1970-01-01 00:00:00 UTC')
  FROM iceberg.galaxberg.orders);

-- 2. A temporary view over the PostgreSQL table. Nothing is read yet; Spark
--    only learns the schema. The read is split into 4 range queries on
--    order_id that run in parallel, like splitting a list for a parallel
--    stream. The bounds only decide where the ranges split; rows outside
--    them are not lost, they land in the first or last range. fetchsize makes the
--    PostgreSQL driver stream rows instead of buffering the whole result.
CREATE OR REPLACE TEMPORARY VIEW pg_orders
USING jdbc
OPTIONS (
  url             'jdbc:postgresql://postgres:5432/galaxberg',
  user            'galaxberg',
  password        'galaxberg',
  dbtable         'marketplace.orders',
  partitionColumn 'order_id',
  lowerBound      '1',
  upperBound      '${max_order_id}',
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
CACHE TABLE orders_batch AS
SELECT s.*
FROM pg_orders s
LEFT ANTI JOIN iceberg.galaxberg.orders t
  ON t.order_id = s.order_id AND t.updated_at >= s.updated_at
WHERE s.updated_at >= watermark;

SELECT watermark AS read_changes_since, count(*) AS changed_rows FROM orders_batch;

-- 3. Upsert by primary key. order_id is unique in the source (PostgreSQL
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
  'SELECT ''no changes: nothing to commit'' AS result',
  'MERGE INTO iceberg.galaxberg.orders t
   USING orders_batch s
   ON t.order_id = s.order_id
   WHEN MATCHED THEN UPDATE SET *
   WHEN NOT MATCHED THEN INSERT *')
  FROM orders_batch);
EXECUTE IMMEDIATE upsert;

UNCACHE TABLE orders_batch;

SELECT count(*) AS rows_in_iceberg, max(updated_at) AS new_watermark FROM iceberg.galaxberg.orders;
