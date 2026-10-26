-- =============================================================================
-- Simulates a day of OLTP activity for `make test-incremental`:
-- 3 paid orders get shipped (UPDATE) and 1 new order is placed (INSERT).
-- The following `make ingest` must pick up exactly these 4 rows.
-- =============================================================================
\set ON_ERROR_STOP on
SET search_path = marketplace;

UPDATE orders
SET status = 'shipped', shipped_at = now(), updated_at = now()
WHERE order_id IN (SELECT order_id FROM orders WHERE status = 'paid' ORDER BY order_id LIMIT 3);

INSERT INTO orders (customer_id, status, channel, shipping_street, shipping_postal_code, shipping_city,
                    shipping_canton, items_subtotal_chf, discount_chf, shipping_fee_chf, vat_chf, total_chf)
SELECT customer_id, 'placed', 'app', shipping_street, shipping_postal_code, shipping_city,
       shipping_canton, items_subtotal_chf, discount_chf, shipping_fee_chf, vat_chf, total_chf
FROM orders WHERE order_id = 1;

SELECT order_id, status, updated_at FROM orders WHERE updated_at > now() - INTERVAL '1 minute' ORDER BY order_id;
