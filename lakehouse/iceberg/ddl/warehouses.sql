-- =============================================================================
-- DDL for iceberg.galaxberg.warehouses. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.warehouses, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Reference data: Galaxberg's fulfilment centres. Ingested by full comparison.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.warehouses (
  warehouse_code  STRING NOT NULL COMMENT 'Short code, e.g. ECU',
  name            STRING NOT NULL,
  city            STRING NOT NULL,
  postal_code     STRING NOT NULL,
  canton_code     STRING NOT NULL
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

ALTER TABLE iceberg.galaxberg.warehouses SET IDENTIFIER FIELDS warehouse_code;
