-- =============================================================================
-- Post-seed integrity checks. Each check raises an exception on failure, so
-- `psql -v ON_ERROR_STOP=1` exits non-zero and `bin/run-tests.sh postgres` fails.
-- =============================================================================
\set ON_ERROR_STOP on
SET search_path = marketplace;

DO $$
DECLARE
    n BIGINT;
    v NUMERIC;
BEGIN
    -- Every table has data.
    PERFORM 1 FROM customers LIMIT 1;  IF NOT FOUND THEN RAISE EXCEPTION 'customers is empty'; END IF;
    PERFORM 1 FROM products LIMIT 1;   IF NOT FOUND THEN RAISE EXCEPTION 'products is empty'; END IF;
    PERFORM 1 FROM orders LIMIT 1;     IF NOT FOUND THEN RAISE EXCEPTION 'orders is empty'; END IF;
    PERFORM 1 FROM order_items LIMIT 1; IF NOT FOUND THEN RAISE EXCEPTION 'order_items is empty'; END IF;
    PERFORM 1 FROM payments LIMIT 1;   IF NOT FOUND THEN RAISE EXCEPTION 'payments is empty'; END IF;
    PERFORM 1 FROM returns LIMIT 1;    IF NOT FOUND THEN RAISE EXCEPTION 'returns is empty'; END IF;
    PERFORM 1 FROM inventory LIMIT 1;  IF NOT FOUND THEN RAISE EXCEPTION 'inventory is empty'; END IF;
    SELECT count(*) INTO n FROM cantons; IF n <> 26 THEN RAISE EXCEPTION 'expected 26 cantons, got %', n; END IF;

    -- Every order has at least one item, and its subtotal equals the sum of its lines.
    SELECT count(*) INTO n FROM orders o
    WHERE NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id);
    IF n > 0 THEN RAISE EXCEPTION '% orders without items', n; END IF;

    SELECT count(*) INTO n FROM orders o
    JOIN (SELECT order_id, sum(line_total_chf) s FROM order_items GROUP BY order_id) i USING (order_id)
    WHERE o.items_subtotal_chf <> i.s;
    IF n > 0 THEN RAISE EXCEPTION '% orders whose subtotal <> sum of line totals', n; END IF;

    -- Payments cover the order total.
    SELECT count(*) INTO n FROM orders o
    JOIN (SELECT order_id, sum(amount_chf) s FROM payments GROUP BY order_id) p USING (order_id)
    WHERE o.total_chf <> p.s;
    IF n > 0 THEN RAISE EXCEPTION '% orders whose payments do not add up', n; END IF;

    -- Customers cannot order before signing up.
    SELECT count(*) INTO n FROM orders o JOIN customers c USING (customer_id) WHERE o.order_ts < c.created_at;
    IF n > 0 THEN RAISE EXCEPTION '% orders placed before customer sign-up', n; END IF;

    -- Returns only for delivered orders, never more than was bought, never before delivery.
    SELECT count(*) INTO n FROM returns r
    JOIN order_items i USING (order_item_id) JOIN orders o ON o.order_id = i.order_id
    WHERE o.status <> 'delivered' OR r.quantity > i.quantity OR r.requested_at < o.delivered_at OR r.order_id <> i.order_id;
    IF n > 0 THEN RAISE EXCEPTION '% inconsistent returns', n; END IF;

    -- Black Friday must stand out: busier than 3x the median day.
    SELECT (SELECT count(*) FROM orders WHERE (order_ts AT TIME ZONE 'Europe/Zurich')::date = DATE '2024-11-29')
           / percentile_cont(0.5) WITHIN GROUP (ORDER BY c)
    INTO v
    FROM (SELECT count(*) c FROM orders GROUP BY (order_ts AT TIME ZONE 'Europe/Zurich')::date) d;
    IF v IS NULL OR v < 3 THEN RAISE EXCEPTION 'Black Friday 2024 is only %x the median day', round(v, 1); END IF;

    -- Identity sequences were advanced past the loaded IDs.
    IF nextval(pg_get_serial_sequence('marketplace.orders', 'order_id')) <= (SELECT max(order_id) FROM orders) THEN
        RAISE EXCEPTION 'orders identity sequence not advanced';
    END IF;

    RAISE NOTICE 'All seed checks passed.';
END $$;
