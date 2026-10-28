-- =============================================================================
-- Step A: what a transactional (OLTP) database is good at
--
-- Four everyday operations of the Galaxberg web shop, each touching a handful
-- of rows through an index and committing in milliseconds:
--
--   1. "My orders"        - a customer opens their order history
--   2. Place an order     - check stock, reserve it, record order + payment
--   3. Ship the order     - capture payment, take stock off the shelf
--   4. Process a return   - refund a delivered item and put it back in stock
--
-- plus a constraint demo: the database itself refuses to oversell.
--
-- Run with `bin/run-oltp-demo.sh`. The whole script runs inside ONE transaction that
-- is rolled back at the end, so the seeded dataset stays byte-for-byte
-- reproducible for the lakehouse ingestion that follows. Every step would
-- commit exactly the same way in a real application.
-- =============================================================================
\set ON_ERROR_STOP on
\pset footer off
SET search_path = marketplace;
SET TIME ZONE 'Europe/Zurich';

-- The cast of characters: a customer from Lausanne (VD, French-speaking)
-- served by the Romandie hub in Ecublens.
\set customer_id 4205
\set warehouse 'ECU'

BEGIN;

-- -----------------------------------------------------------------------------
\echo
\echo '=== 1. Order history: "Mes commandes" for customer 4205 ==='
\echo 'A point lookup on an index: a few rows out of 100,000, read in well under a millisecond.'
-- -----------------------------------------------------------------------------
SELECT o.order_id,
       o.order_ts::date        AS ordered_on,
       o.status,
       count(i.*)              AS items,
       o.total_chf
FROM orders o
JOIN order_items i USING (order_id)
WHERE o.customer_id = :customer_id
GROUP BY o.order_id
ORDER BY o.order_ts DESC
LIMIT 5;

\echo 'How PostgreSQL finds them (look for "Index Scan using orders_customer_ts_idx"):'
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT order_id, order_ts, status, total_chf
FROM orders
WHERE customer_id = :customer_id
ORDER BY order_ts DESC
LIMIT 5;

-- -----------------------------------------------------------------------------
\echo
\echo '=== 2. Place an order: a coffee machine and a vitamin pack ==='
\echo 'Two VAT rates in one basket: 8.1 % standard, 2.6 % reduced (supplements).'
-- -----------------------------------------------------------------------------

-- Pick the cheapest active coffee machine and supplement that the Romandie
-- hub has in stock. (Deterministic: the dataset is generated from a fixed seed.)
SELECT p.product_id AS coffee_id, p.list_price_chf AS coffee_price, p.vat_rate AS coffee_vat, p.seller_id AS coffee_seller
FROM products p JOIN inventory v USING (product_id)
WHERE p.category_id = 201 AND p.is_active AND v.warehouse_code = :'warehouse'
  AND v.quantity_on_hand - v.quantity_reserved >= 1
ORDER BY p.list_price_chf, p.product_id LIMIT 1 \gset
SELECT p.product_id AS vit_id, p.list_price_chf AS vit_price, p.vat_rate AS vit_vat, p.seller_id AS vit_seller
FROM products p JOIN inventory v USING (product_id)
WHERE p.category_id = 404 AND p.is_active AND v.warehouse_code = :'warehouse'
  AND v.quantity_on_hand - v.quantity_reserved >= 2
ORDER BY p.list_price_chf, p.product_id LIMIT 1 \gset

\echo 'Stock before (on_hand = physically on the shelf, reserved = promised to open orders):'
SELECT product_id, p.name, warehouse_code, quantity_on_hand, quantity_reserved,
       quantity_on_hand - quantity_reserved AS available
FROM inventory JOIN products p USING (product_id)
WHERE warehouse_code = :'warehouse' AND product_id IN (:coffee_id, :vit_id)
ORDER BY product_id;

-- A savepoint marks the start of the "checkout" unit of work. In the app this
-- would be its own BEGIN ... COMMIT; either everything below happens or nothing.
SAVEPOINT checkout;

-- (a) Lock the stock rows. Two shoppers buying the last unit at the same time
--     now queue up behind each other instead of both succeeding.
SELECT product_id, quantity_on_hand - quantity_reserved AS available
FROM inventory
WHERE warehouse_code = :'warehouse' AND product_id IN (:coffee_id, :vit_id)
ORDER BY product_id
FOR UPDATE;

-- (b) Reserve the stock. The CHECK constraint quantity_reserved <= quantity_on_hand
--     is the last line of defence against overselling.
UPDATE inventory
SET quantity_reserved = quantity_reserved + CASE product_id WHEN :coffee_id THEN 1 ELSE 2 END,
    updated_at = now()
WHERE warehouse_code = :'warehouse' AND product_id IN (:coffee_id, :vit_id);

-- (c) The order header. Swiss prices include VAT, so VAT is *extracted*:
--     vat = gross * rate / (1 + rate). Orders of CHF 50+ ship free.
INSERT INTO orders (customer_id, status, channel,
                    shipping_street, shipping_postal_code, shipping_city, shipping_canton,
                    items_subtotal_chf, discount_chf, shipping_fee_chf, vat_chf, total_chf)
SELECT c.customer_id, 'placed', 'web',
       c.street, c.postal_code, c.city, c.canton_code,
       :coffee_price + 2 * :vit_price, 0, 0,
       round(:coffee_price * :coffee_vat / (1 + :coffee_vat), 2)
         + round(2 * :vit_price * :vit_vat / (1 + :vit_vat), 2),
       :coffee_price + 2 * :vit_price
FROM customers c
WHERE c.customer_id = :customer_id
RETURNING order_id AS new_order_id \gset
-- The new ID is not 100001: identity sequences hand out numbers outside
-- transactions and never take them back, so every earlier (rolled-back) run
-- of this demo used one up. Gaps in IDs are normal; never rely on them being dense.

-- (d) The order lines snapshot price, seller and VAT rate *at order time*:
--     a later price change must not rewrite history.
INSERT INTO order_items (order_id, line_number, product_id, seller_id, quantity,
                         unit_price_chf, discount_chf, line_total_chf, vat_rate, vat_chf)
VALUES (:new_order_id, 1, :coffee_id, :coffee_seller, 1, :coffee_price, 0, :coffee_price,
        :coffee_vat, round(:coffee_price * :coffee_vat / (1 + :coffee_vat), 2)),
       (:new_order_id, 2, :vit_id, :vit_seller, 2, :vit_price, 0, 2 * :vit_price,
        :vit_vat, round(2 * :vit_price * :vit_vat / (1 + :vit_vat), 2));

-- (e) TWINT authorises the amount; the money is captured at shipping.
INSERT INTO payments (order_id, method, amount_chf, status)
VALUES (:new_order_id, 'twint', :coffee_price + 2 * :vit_price, 'authorized');

RELEASE SAVEPOINT checkout;   -- = COMMIT in the application

\echo 'New order:'
SELECT o.order_id, o.status, i.line_number, p.name, i.quantity, i.unit_price_chf,
       i.line_total_chf, i.vat_rate, i.vat_chf
FROM orders o JOIN order_items i USING (order_id) JOIN products p USING (product_id)
WHERE o.order_id = :new_order_id
ORDER BY i.line_number;
SELECT order_id, items_subtotal_chf, shipping_fee_chf, vat_chf, total_chf
FROM orders WHERE order_id = :new_order_id;

\echo 'Stock after (reserved went up, on_hand unchanged: nothing has left the shelf yet):'
SELECT product_id, warehouse_code, quantity_on_hand, quantity_reserved,
       quantity_on_hand - quantity_reserved AS available
FROM inventory
WHERE warehouse_code = :'warehouse' AND product_id IN (:coffee_id, :vit_id)
ORDER BY product_id;

-- -----------------------------------------------------------------------------
\echo
\echo '=== 3. Ship and deliver the order ==='
\echo 'Capture the payment, move stock from reserved to gone, stamp the timeline.'
-- -----------------------------------------------------------------------------
SAVEPOINT ship;

UPDATE payments
SET status = 'captured', captured_at = now(), updated_at = now()
WHERE order_id = :new_order_id AND status = 'authorized';

UPDATE inventory
SET quantity_on_hand  = quantity_on_hand  - CASE product_id WHEN :coffee_id THEN 1 ELSE 2 END,
    quantity_reserved = quantity_reserved - CASE product_id WHEN :coffee_id THEN 1 ELSE 2 END,
    updated_at = now()
WHERE warehouse_code = :'warehouse' AND product_id IN (:coffee_id, :vit_id);

-- now() is fixed for the whole transaction, so shipped_at = delivered_at here;
-- in reality these are separate transactions days apart.
UPDATE orders
SET status = 'delivered', shipped_at = now(), delivered_at = now(), updated_at = now()
WHERE order_id = :new_order_id;

RELEASE SAVEPOINT ship;

SELECT o.order_id, o.status, p.method, p.status AS payment_status, p.amount_chf
FROM orders o JOIN payments p USING (order_id)
WHERE o.order_id = :new_order_id;
SELECT product_id, warehouse_code, quantity_on_hand, quantity_reserved
FROM inventory
WHERE warehouse_code = :'warehouse' AND product_id IN (:coffee_id, :vit_id)
ORDER BY product_id;

-- -----------------------------------------------------------------------------
\echo
\echo '=== 4. Process a return: the coffee machine arrived damaged ==='
-- -----------------------------------------------------------------------------
SAVEPOINT process_return;

INSERT INTO returns (order_item_id, order_id, quantity, reason, status, refund_chf, refunded_at)
SELECT order_item_id, order_id, 1, 'damaged_in_transit', 'refunded', unit_price_chf, now()
FROM order_items
WHERE order_id = :new_order_id AND line_number = 1
RETURNING return_id AS new_return_id \gset

-- Partial refund: the payment stays 'captured' for the vitamins. (A real
-- payments ledger would book the refund as its own row; this schema keeps it
-- on the return.)
-- Damaged goods are not sellable, so the coffee machine is NOT restocked.
-- For 'changed_mind' or 'size_or_fit' we would add it back to quantity_on_hand.

RELEASE SAVEPOINT process_return;

SELECT r.return_id, r.order_id, p.name, r.quantity, r.reason, r.status, r.refund_chf,
       o.total_chf - r.refund_chf AS customer_kept_chf
FROM returns r
JOIN order_items i USING (order_item_id)
JOIN products p USING (product_id)
JOIN orders o ON o.order_id = r.order_id
WHERE r.return_id = :new_return_id;

-- -----------------------------------------------------------------------------
\echo
\echo '=== 5. The database refuses bad writes ==='
\echo 'Try to reserve more units than are on the shelf, and to save a total that does not add up.'
-- -----------------------------------------------------------------------------
-- Each attempt runs in its own sub-transaction (BEGIN ... EXCEPTION) so the
-- failure is caught and reported instead of aborting the demo.
CREATE TEMP TABLE rejected (attempt TEXT, error TEXT) ON COMMIT DROP;
DO $$
DECLARE
    v_product BIGINT := (SELECT product_id FROM marketplace.inventory
                         WHERE warehouse_code = 'ECU' ORDER BY product_id LIMIT 1);
BEGIN
    BEGIN
        UPDATE marketplace.inventory
        SET quantity_reserved = quantity_on_hand + 1
        WHERE product_id = v_product AND warehouse_code = 'ECU';
    EXCEPTION WHEN check_violation THEN
        INSERT INTO rejected VALUES ('reserve more than on hand', SQLERRM);
    END;
    BEGIN
        UPDATE marketplace.orders SET total_chf = total_chf + 1 WHERE order_id = 1;
    EXCEPTION WHEN check_violation THEN
        INSERT INTO rejected VALUES ('total <> subtotal + shipping', SQLERRM);
    END;
    BEGIN
        INSERT INTO marketplace.order_items (order_id, line_number, product_id, seller_id, quantity,
                                             unit_price_chf, line_total_chf, vat_rate, vat_chf)
        VALUES (1, 99, 999999999, 1, 1, 10, 10, 0.081, 0.75);
    EXCEPTION WHEN foreign_key_violation THEN
        INSERT INTO rejected VALUES ('order line for unknown product', SQLERRM);
    END;
END $$;
SELECT * FROM rejected;

-- -----------------------------------------------------------------------------
\echo
\echo '=== Why PostgreSQL for this? ==='
\echo '  * Every operation touched a few rows found through an index (B-tree), not a scan.'
\echo '  * ACID: the checkout either fully happened or not at all; row locks (FOR UPDATE)'
\echo '    serialise competing shoppers; constraints reject inconsistent data at write time.'
\echo '  * Row storage: a whole order row sits together on disk, ideal for "read/update this order".'
\echo 'The same design is slow for "revenue per canton over two years", which reads every'
\echo 'order. That analytical workload is what the lakehouse (Step B onward) is built for.'
\echo
-- -----------------------------------------------------------------------------

ROLLBACK;
\echo 'Rolled back: the seeded dataset is unchanged (rerun this demo as often as you like).'
