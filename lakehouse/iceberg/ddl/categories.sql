-- =============================================================================
-- DDL for iceberg.galaxberg.categories. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.categories, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Reference data: the product category tree. Ingested by full comparison.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.categories (
  category_id         INT          NOT NULL,
  parent_category_id  INT                   COMMENT 'NULL for top-level categories',
  name                STRING       NOT NULL,
  slug                STRING       NOT NULL,
  default_vat_rate    DECIMAL(4,3)          COMMENT 'Swiss VAT: 0.081 standard, 0.026 reduced, 0.038 accommodation',
  is_bulky            BOOLEAN      NOT NULL COMMENT 'Ships by freight (furniture, large appliances)'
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

ALTER TABLE iceberg.galaxberg.categories SET IDENTIFIER FIELDS category_id;
