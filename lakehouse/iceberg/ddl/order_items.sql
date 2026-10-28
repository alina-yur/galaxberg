-- =============================================================================
-- DDL for iceberg.galaxberg.order_items. Created once (IF NOT EXISTS), never dropped by
-- pipelines. Columns in the same order as marketplace.order_items, so the tests can
-- compare rows with SELECT * ... EXCEPT ALL. Type mapping: see orders.sql.
--
-- Order lines. They never change after the order is placed, and are inserted
-- in the same transaction as their order, so new lines are found through their
-- order's order_ts (see ingest/order_items.sql).
-- =============================================================================

CREATE TABLE IF NOT EXISTS iceberg.galaxberg.order_items (
  order_item_id   BIGINT        NOT NULL,
  order_id        BIGINT        NOT NULL,
  line_number     SMALLINT      NOT NULL,
  product_id      BIGINT        NOT NULL,
  seller_id       BIGINT        NOT NULL COMMENT 'Who sold it at order time',
  quantity        INT           NOT NULL,
  unit_price_chf  DECIMAL(10,2) NOT NULL COMMENT 'Price at order time, VAT included',
  discount_chf    DECIMAL(12,2) NOT NULL,
  line_total_chf  DECIMAL(12,2) NOT NULL COMMENT 'unit_price_chf * quantity - discount_chf, VAT included',
  vat_rate        DECIMAL(4,3)  NOT NULL,
  vat_chf         DECIMAL(12,2) NOT NULL COMMENT 'VAT contained in line_total_chf'
)
-- Not partitioned at this size (177k rows, a few MB). At hundreds of millions of
-- rows you would partition it like its orders, e.g. by bucket(order_id) or by a
-- copied order month, so that joins and filters by time can skip files.
USING iceberg
TBLPROPERTIES (
  'format-version'                             = '2',
  'write.parquet.compression-codec'            = 'zstd',
  'write.metadata.delete-after-commit.enabled' = 'true',
  'write.metadata.previous-versions-max'       = '20'
);

ALTER TABLE iceberg.galaxberg.order_items SET IDENTIFIER FIELDS order_item_id;
