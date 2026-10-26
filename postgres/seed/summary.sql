-- Row counts after seeding.
SELECT t.table_name, to_char(t.row_count, 'FM999G999G999') AS row_count
FROM (VALUES
        (1, 'customers',   (SELECT count(*) FROM marketplace.customers)),
        (2, 'sellers',     (SELECT count(*) FROM marketplace.sellers)),
        (3, 'products',    (SELECT count(*) FROM marketplace.products)),
        (4, 'orders',      (SELECT count(*) FROM marketplace.orders)),
        (5, 'order_items', (SELECT count(*) FROM marketplace.order_items)),
        (6, 'payments',    (SELECT count(*) FROM marketplace.payments)),
        (7, 'returns',     (SELECT count(*) FROM marketplace.returns)),
        (8, 'inventory',   (SELECT count(*) FROM marketplace.inventory))
     ) AS t(pos, table_name, row_count)
ORDER BY t.pos;
