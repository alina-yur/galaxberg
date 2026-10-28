-- =============================================================================
-- Simulates a day of shop activity (OLTP: small transactional writes) for
-- bin/test-incremental-ingest.sh. It touches all three ingestion strategies,
-- including a DELETE, which only the full-comparison strategy can see.
--
-- The following ingest must pick up exactly these changes:
--   orders       4   3 paid orders shipped (UPDATE) + 1 new order (INSERT)
--   order_items  1   the new order's line
--   payments     2   the new order's payment (INSERT) + 1 payment captured (UPDATE)
--   returns      1   a customer asks to return a delivered item (INSERT)
--   inventory    1   stock reserved for the new order (UPDATE)
--   products     1   a price change (UPDATE)
--   customers    2   one opts in to marketing (UPDATE), one closes the account (DELETE)
--   all others   0
-- Every watermark table also gets updated_at = now(), as the application would set it.
-- bin/test-incremental-ingest.sh re-seeds afterwards, so the seeded data is restored.
-- =============================================================================
\set ON_ERROR_STOP on
SET search_path = marketplace;
BEGIN;

UPDATE orders
SET status = 'shipped', shipped_at = now(), updated_at = now()
WHERE order_id IN (SELECT order_id FROM orders WHERE status = 'paid' ORDER BY order_id LIMIT 3);

-- A new order, copied from order 1, with one line and one payment.
WITH new_order AS (
  INSERT INTO orders (customer_id, status, channel, shipping_street, shipping_postal_code, shipping_city,
                      shipping_canton, items_subtotal_chf, discount_chf, shipping_fee_chf, vat_chf, total_chf)
  SELECT customer_id, 'placed', 'app', shipping_street, shipping_postal_code, shipping_city,
         shipping_canton, items_subtotal_chf, discount_chf, shipping_fee_chf, vat_chf, total_chf
  FROM orders WHERE order_id = 1
  RETURNING order_id, total_chf
), new_line AS (
  INSERT INTO order_items (order_id, line_number, product_id, seller_id, quantity, unit_price_chf,
                           discount_chf, line_total_chf, vat_rate, vat_chf)
  SELECT n.order_id, 1, i.product_id, i.seller_id, i.quantity, i.unit_price_chf,
         i.discount_chf, i.line_total_chf, i.vat_rate, i.vat_chf
  FROM new_order n, order_items i WHERE i.order_id = 1 AND i.line_number = 1
  RETURNING product_id
), new_payment AS (
  INSERT INTO payments (order_id, method, amount_chf, status)
  SELECT order_id, 'twint', total_chf, 'authorized' FROM new_order
)
UPDATE inventory SET quantity_reserved = quantity_reserved + 1, updated_at = now()
WHERE (product_id, warehouse_code) = (
  SELECT inv.product_id, inv.warehouse_code FROM inventory inv JOIN new_line l USING (product_id)
  WHERE inv.quantity_reserved < inv.quantity_on_hand ORDER BY inv.warehouse_code LIMIT 1);

UPDATE payments SET status = 'captured', captured_at = now(), updated_at = now()
WHERE payment_id = (SELECT min(payment_id) FROM payments WHERE status = 'authorized');

INSERT INTO returns (order_item_id, order_id, quantity, reason, status)
SELECT i.order_item_id, i.order_id, 1, 'changed_mind', 'requested'
FROM order_items i JOIN orders o USING (order_id)
WHERE o.status = 'delivered' AND NOT EXISTS (SELECT 1 FROM returns r WHERE r.order_item_id = i.order_item_id)
ORDER BY i.order_item_id LIMIT 1;

UPDATE products SET list_price_chf = list_price_chf - 10
WHERE product_id = (SELECT min(product_id) FROM products WHERE list_price_chf > 100);

UPDATE customers SET marketing_opt_in = NOT marketing_opt_in WHERE customer_id = 1;
DELETE FROM customers
WHERE customer_id = (SELECT min(customer_id) FROM customers c
                     WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = c.customer_id));

COMMIT;
