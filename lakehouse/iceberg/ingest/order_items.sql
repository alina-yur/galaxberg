-- =============================================================================
-- Ingestion strategy 2 of 3: CHILD ROWS VIA THEIR PARENT, for order_items.
--
-- order_items has no updated_at, so the watermark pattern can't be applied
-- directly. Two facts about order lines make a different watermark possible:
--   * they never change after the order is placed (a return is recorded in
--     the returns table, a price change doesn't touch past orders), and
--   * they are inserted in the same transaction as their order.
-- So new lines are exactly the lines of orders placed since the last run, and
-- the parent's order_ts can serve as the watermark.
--
--   1. watermark = order_ts of the newest order whose lines are already in
--      Iceberg (joined inside Iceberg), minus a 10-minute overlap
--   2. read from PostgreSQL only the lines of orders placed since then; the
--      join and filter run inside PostgreSQL, so only those lines are sent
--   3. append the lines Iceberg doesn't have yet (insert-only MERGE)
--
-- Why the watermark comes from order_items itself (joined to orders) and not
-- from the orders table alone: if a run committed orders and then failed before
-- order_items, an orders-based watermark would already have moved past the
-- missing lines. Derived from order_items, it only moves once they are in.
--
-- Runs after the orders ingest in the same session (bin/ingest-to-iceberg.sh
-- lists tables in dependency order), so Iceberg's orders contain every order
-- whose lines are already in Iceberg.
--
-- Limit: if an order line were ever changed in PostgreSQL, this would not see
-- it. bin/run-tests.sh compares both tables row by row, so it would show up.
-- =============================================================================

-- 1. Watermark from Iceberg: newest order that already has lines here.
DECLARE OR REPLACE VARIABLE watermark TIMESTAMP;
SET VAR watermark = (
  SELECT coalesce(max(o.order_ts) - INTERVAL 10 MINUTES, TIMESTAMP '1970-01-01 00:00:00 UTC')
  FROM iceberg.galaxberg.order_items i
  JOIN iceberg.galaxberg.orders o ON o.order_id = i.order_id);

-- 2. A JDBC view whose SQL joins and filters inside PostgreSQL. Spark can only
--    push simple filters on one table into a JDBC read, so we pass the whole
--    query instead (the `query` option). Options must be literals, hence
--    EXECUTE IMMEDIATE to build the statement with the watermark in it.
--    The watermark is written with its UTC offset (XXX), so the value is
--    unambiguous even around daylight-saving changes.
DECLARE OR REPLACE VARIABLE create_view STRING;
SET VAR create_view =
  'CREATE OR REPLACE TEMPORARY VIEW pg_order_items
   USING jdbc
   OPTIONS (
     url       ''jdbc:postgresql://postgres:5432/galaxberg'',
     user      ''galaxberg'',
     password  ''galaxberg'',
     fetchsize ''10000'',
     query     ''SELECT i.* FROM marketplace.order_items i
                 JOIN marketplace.orders o USING (order_id)
                 WHERE o.order_ts >= TIMESTAMPTZ ''''' ||
                 date_format(watermark, 'yyyy-MM-dd HH:mm:ss.SSSSSSXXX') || ''''''')';
EXECUTE IMMEDIATE create_view;

-- Keep only lines Iceberg doesn't have (the overlap re-reads a few).
CACHE TABLE order_items_batch AS
SELECT s.*
FROM pg_order_items s
LEFT ANTI JOIN iceberg.galaxberg.order_items t ON t.order_item_id = s.order_item_id;

SELECT 'order_items' AS table_name, 'child-of-orders' AS strategy, count(*) AS changed_rows,
       watermark AS read_orders_placed_since
FROM order_items_batch;

-- 3. Insert-only MERGE: lines are never updated, and MERGE (unlike INSERT INTO)
--    stays safe if a line is somehow read twice. Skipped when empty, as above.
DECLARE OR REPLACE VARIABLE upsert STRING;
SET VAR upsert = (SELECT IF(count(*) = 0,
  'SELECT ''order_items: no changes, nothing to commit'' AS result',
  'MERGE INTO iceberg.galaxberg.order_items t
   USING order_items_batch s
   ON t.order_item_id = s.order_item_id
   WHEN NOT MATCHED THEN INSERT *')
  FROM order_items_batch);
EXECUTE IMMEDIATE upsert;

UNCACHE TABLE order_items_batch;
