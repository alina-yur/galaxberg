# The 11 shop tables and how each is copied into Iceberg. Sourced by
# bin/ingest-to-iceberg.sh and bin/run-tests.sh, so both always cover the same tables.

# How each table is ingested, in dependency order (orders before order_items).
# The three strategies are explained at the top of each SQL file:
#   full-compare     lakehouse/iceberg/ingest/full_compare.sql      small tables, no updated_at; also sees deletes
#   watermark        lakehouse/iceberg/ingest/watermark_upsert.sql  changing rows with updated_at
#   child-of-orders  lakehouse/iceberg/ingest/order_items.sql       immutable order lines, found via their order
#
# table         strategy          primary key                 split column (parallel read)
TABLES="
cantons         full-compare      canton_code                 -
warehouses      full-compare      warehouse_code              -
categories      full-compare      category_id                 -
sellers         full-compare      seller_id                   -
products        full-compare      product_id                  -
customers       full-compare      customer_id                 -
orders          watermark         order_id                    order_id
order_items     child-of-orders   order_item_id               -
payments        watermark         payment_id                  payment_id
returns         watermark         return_id                   return_id
inventory       watermark         product_id,warehouse_code   product_id
"
