-- =============================================================================
-- DDL for iceberg.galaxberg.payments. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.payments, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Payments per order (an order can be split, e.g. gift card + TWINT).
-- Ingested incrementally by updated_at, like orders.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.payments (
  payment_id   BIGINT        NOT NULL,
  order_id     BIGINT        NOT NULL,
  method       STRING        NOT NULL COMMENT 'twint | credit_card | postfinance | invoice | gift_card',
  amount_chf   DECIMAL(12,2) NOT NULL,
  status       STRING        NOT NULL COMMENT 'authorized | captured | voided | refunded | failed',
  created_at   TIMESTAMP     NOT NULL,
  captured_at  TIMESTAMP,
  updated_at   TIMESTAMP     NOT NULL COMMENT 'Last change in PostgreSQL; drives incremental ingestion'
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

ALTER TABLE iceberg.galaxberg.payments SET IDENTIFIER FIELDS payment_id;
