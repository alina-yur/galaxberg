-- =============================================================================
-- DDL for iceberg.galaxberg.orders. Created once, never dropped by pipelines.
--
-- The schema is declared, not inferred from a query. The shortcut would be
-- CTAS (CREATE TABLE ... AS SELECT: create the table from a query's result),
-- but then every column becomes nullable and the column comments are lost. Types map from PostgreSQL:
--   BIGINT -> bigint, NUMERIC(12,2) -> decimal(12,2), CHAR(n)/TEXT -> string,
--   TIMESTAMPTZ -> timestamp (Spark) = timestamptz (Iceberg): an instant, stored in UTC.
--
-- Run by `bin/ingest-to-iceberg.sh` before every load; IF NOT EXISTS makes it a no-op once
-- the table exists. Schema changes later go through ALTER TABLE (Milestone 4).
-- =============================================================================

CREATE NAMESPACE IF NOT EXISTS iceberg.galaxberg
COMMENT 'Galaxberg marketplace data, ingested from PostgreSQL';

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.orders (
  order_id             BIGINT        NOT NULL COMMENT 'Primary key in marketplace.orders',
  customer_id          BIGINT        NOT NULL,
  order_ts             TIMESTAMP     NOT NULL COMMENT 'When the order was placed (UTC instant)',
  status               STRING        NOT NULL COMMENT 'placed | paid | shipped | delivered | cancelled',
  channel              STRING        NOT NULL COMMENT 'web | app',
  promo_code           STRING,
  shipping_street      STRING        NOT NULL,
  shipping_postal_code STRING        NOT NULL,
  shipping_city        STRING        NOT NULL,
  shipping_canton      STRING        NOT NULL COMMENT 'Two-letter canton code, e.g. ZH',
  items_subtotal_chf   DECIMAL(12,2) NOT NULL COMMENT 'Sum of line totals after discounts, VAT included',
  discount_chf         DECIMAL(12,2) NOT NULL,
  shipping_fee_chf     DECIMAL(12,2) NOT NULL,
  vat_chf              DECIMAL(12,2) NOT NULL COMMENT 'VAT contained in total_chf',
  total_chf            DECIMAL(12,2) NOT NULL COMMENT 'items_subtotal_chf + shipping_fee_chf',
  currency             STRING        NOT NULL,
  shipped_at           TIMESTAMP,
  delivered_at         TIMESTAMP,
  updated_at           TIMESTAMP     NOT NULL COMMENT 'Last change in PostgreSQL; drives incremental ingestion'
)
USING iceberg
-- Hidden partitioning: one partition per month of order_ts, derived by
-- Iceberg. There is no extra "order_month" column to keep in sync, and
-- queries filtering on order_ts skip non-matching months automatically.
-- Month boundaries are UTC.
PARTITIONED BY (months(order_ts))
COMMENT 'One row per customer order, upserted from marketplace.orders'
TBLPROPERTIES (
  -- v2 is the version every major engine reads and writes today
  -- (Spark, Trino, Flink, Snowflake, Databricks, Athena, BigQuery).
  'format-version'                             = '2',
  'write.parquet.compression-codec'            = 'zstd',
  -- Each commit writes a new metadata.json. Keep the last 20, delete older ones.
  'write.metadata.delete-after-commit.enabled' = 'true',
  'write.metadata.previous-versions-max'       = '20'
);

-- Iceberg's way to declare a primary key: identifier fields. Engines and
-- tools (e.g. Flink upsert writers, change-data-capture sinks) read it from the table metadata.
-- Like in every lakehouse format it is NOT enforced on write; the MERGE in
-- the ingest job is what keeps order_id unique. Re-running is a no-op.
ALTER TABLE iceberg.galaxberg.orders SET IDENTIFIER FIELDS order_id;
