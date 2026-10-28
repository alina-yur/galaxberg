-- =============================================================================
-- DDL for iceberg.galaxberg.cantons. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.cantons, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Reference data: the 26 Swiss cantons. Ingested by full comparison (no
-- updated_at column; the table is tiny).
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.cantons (
  canton_code      STRING  NOT NULL COMMENT 'Two-letter code, e.g. ZH (ISO 3166-2:CH suffix)',
  name             STRING  NOT NULL,
  language_region  STRING  NOT NULL COMMENT 'Main language: de | fr | it',
  is_multilingual  BOOLEAN NOT NULL COMMENT 'Officially bilingual or trilingual (e.g. BE, VS, GR)',
  population       INT     NOT NULL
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

ALTER TABLE iceberg.galaxberg.cantons SET IDENTIFIER FIELDS canton_code;
