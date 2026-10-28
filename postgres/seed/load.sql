-- =============================================================================
-- Bulk-loads the generator's CSV files with COPY (much faster than INSERTs).
-- Runs inside the postgres container, which mounts ./data/seed at
-- /galaxberg/seed-data. Invoked by `bin/seed-postgres.sh` after 01_tables.sql.
-- =============================================================================
\set ON_ERROR_STOP on
SET search_path = marketplace;
\timing on

BEGIN;
COPY cantons     FROM '/galaxberg/seed-data/cantons.csv'     WITH (FORMAT csv, HEADER true);
COPY warehouses  FROM '/galaxberg/seed-data/warehouses.csv'  WITH (FORMAT csv, HEADER true);
COPY categories  FROM '/galaxberg/seed-data/categories.csv'  WITH (FORMAT csv, HEADER true);
COPY sellers     FROM '/galaxberg/seed-data/sellers.csv'     WITH (FORMAT csv, HEADER true);
COPY products    FROM '/galaxberg/seed-data/products.csv'    WITH (FORMAT csv, HEADER true);
COPY customers   FROM '/galaxberg/seed-data/customers.csv'   WITH (FORMAT csv, HEADER true);
COPY orders      FROM '/galaxberg/seed-data/orders.csv'      WITH (FORMAT csv, HEADER true);
COPY order_items FROM '/galaxberg/seed-data/order_items.csv' WITH (FORMAT csv, HEADER true);
COPY payments    FROM '/galaxberg/seed-data/payments.csv'    WITH (FORMAT csv, HEADER true);
COPY returns     FROM '/galaxberg/seed-data/returns.csv'     WITH (FORMAT csv, HEADER true);
COPY inventory   FROM '/galaxberg/seed-data/inventory.csv'   WITH (FORMAT csv, HEADER true);

-- COPY with explicit IDs does not advance identity sequences; do it now so
-- that application INSERTs (sql/transactional) get fresh IDs.
\o /dev/null
SELECT setval(pg_get_serial_sequence('marketplace.sellers',     'seller_id'),     (SELECT max(seller_id)     FROM sellers));
SELECT setval(pg_get_serial_sequence('marketplace.products',    'product_id'),    (SELECT max(product_id)    FROM products));
SELECT setval(pg_get_serial_sequence('marketplace.customers',   'customer_id'),   (SELECT max(customer_id)   FROM customers));
SELECT setval(pg_get_serial_sequence('marketplace.orders',      'order_id'),      (SELECT max(order_id)      FROM orders));
SELECT setval(pg_get_serial_sequence('marketplace.order_items', 'order_item_id'), (SELECT max(order_item_id) FROM order_items));
SELECT setval(pg_get_serial_sequence('marketplace.payments',    'payment_id'),    (SELECT max(payment_id)    FROM payments));
SELECT setval(pg_get_serial_sequence('marketplace.returns',     'return_id'),     (SELECT coalesce(max(return_id), 1) FROM returns));
\o
COMMIT;
