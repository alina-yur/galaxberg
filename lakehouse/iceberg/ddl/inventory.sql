-- =============================================================================
-- DDL for iceberg.galaxberg.inventory. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.inventory, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Stock per product and warehouse. Ingested incrementally by updated_at.
-- The key has two columns, so the identifier fields do too.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.inventory (
  product_id         BIGINT    NOT NULL,
  warehouse_code     STRING    NOT NULL,
  quantity_on_hand   INT       NOT NULL,
  quantity_reserved  INT       NOT NULL COMMENT 'Promised to placed orders, not yet shipped',
  reorder_level      INT       NOT NULL,
  updated_at         TIMESTAMP NOT NULL COMMENT 'Last change in PostgreSQL; drives incremental ingestion'
)
-- Not partitioned: the whole table is one small file. Partitioning only pays
-- off when there is enough data per partition (Iceberg's default target file
-- size is 512 MB); splitting a small table just creates many tiny files.
USING iceberg
TBLPROPERTIES (
  'format-version'                             = '2',
  'write.parquet.compression-codec'            = 'zstd',
  'write.metadata.delete-after-commit.enabled' = 'true',
  'write.metadata.previous-versions-max'       = '20'
);

ALTER TABLE iceberg.galaxberg.inventory SET IDENTIFIER FIELDS product_id, warehouse_code;
