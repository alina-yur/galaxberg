-- =============================================================================
-- DDL for iceberg.galaxberg.sellers. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.sellers, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Marketplace sellers, including Galaxberg itself (is_first_party). Ingested
-- by full comparison.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.sellers (
  seller_id        BIGINT       NOT NULL,
  name             STRING       NOT NULL,
  canton_code      STRING       NOT NULL,
  is_first_party   BOOLEAN      NOT NULL COMMENT 'true = Galaxberg sells the product itself',
  commission_rate  DECIMAL(4,3) NOT NULL COMMENT 'Share of the sale Galaxberg keeps',
  joined_on        DATE         NOT NULL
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

ALTER TABLE iceberg.galaxberg.sellers SET IDENTIFIER FIELDS seller_id;
