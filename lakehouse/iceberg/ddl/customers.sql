-- =============================================================================
-- DDL for iceberg.galaxberg.customers. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.customers, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Customers (synthetic people). Ingested by full comparison: no updated_at.
-- 10,000 rows (100,000 large) are still cheap to compare; at millions of rows
-- you would add updated_at in PostgreSQL or use change data capture.
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.customers (
  customer_id         BIGINT    NOT NULL,
  first_name          STRING    NOT NULL,
  last_name           STRING    NOT NULL,
  email               STRING    NOT NULL,
  preferred_language  STRING    NOT NULL COMMENT 'de | fr | it | en',
  street              STRING    NOT NULL,
  postal_code         STRING    NOT NULL,
  city                STRING    NOT NULL,
  canton_code         STRING    NOT NULL,
  birth_year          SMALLINT,
  marketing_opt_in    BOOLEAN   NOT NULL,
  created_at          TIMESTAMP NOT NULL COMMENT 'Sign-up time'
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

ALTER TABLE iceberg.galaxberg.customers SET IDENTIFIER FIELDS customer_id;
