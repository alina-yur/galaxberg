-- =============================================================================
-- DDL for iceberg.galaxberg.products. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.products, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- The product catalogue. Ingested by full comparison: there is no updated_at,
-- and 2,000 rows (10,000 in the large dataset) are cheap to compare.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.products (
  product_id      BIGINT        NOT NULL,
  sku             STRING        NOT NULL,
  name            STRING        NOT NULL,
  brand           STRING        NOT NULL,
  category_id     INT           NOT NULL,
  seller_id       BIGINT        NOT NULL,
  list_price_chf  DECIMAL(10,2) NOT NULL COMMENT 'Current price, VAT included',
  vat_rate        DECIMAL(4,3)  NOT NULL,
  weight_kg       DECIMAL(7,2)  NOT NULL,
  is_active       BOOLEAN       NOT NULL,
  created_at      TIMESTAMP     NOT NULL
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

ALTER TABLE iceberg.galaxberg.products SET IDENTIFIER FIELDS product_id;
