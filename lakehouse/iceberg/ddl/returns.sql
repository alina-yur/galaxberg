-- =============================================================================
-- DDL for iceberg.galaxberg.returns. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.returns, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Returned order lines. Ingested incrementally by updated_at.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.returns (
  return_id      BIGINT        NOT NULL,
  order_item_id  BIGINT        NOT NULL,
  order_id       BIGINT        NOT NULL,
  requested_at   TIMESTAMP     NOT NULL,
  quantity       INT           NOT NULL,
  reason         STRING        NOT NULL COMMENT 'size_or_fit | changed_mind | defective | not_as_described | damaged_in_transit | better_price_found',
  status         STRING        NOT NULL COMMENT 'requested | received | refunded | rejected',
  refund_chf     DECIMAL(12,2),
  refunded_at    TIMESTAMP,
  updated_at     TIMESTAMP     NOT NULL COMMENT 'Last change in PostgreSQL; drives incremental ingestion'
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

ALTER TABLE iceberg.galaxberg.returns SET IDENTIFIER FIELDS return_id;
