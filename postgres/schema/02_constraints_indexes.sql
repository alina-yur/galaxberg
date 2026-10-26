-- =============================================================================
-- Foreign keys and secondary indexes, applied after the bulk load.
--
-- The indexes are chosen for *transactional* access paths: "this customer's
-- orders", "the items of this order", "stock of this product". Analytical
-- queries ("revenue per canton over two years") read most rows anyway and
-- barely benefit from them; that is the gap the lakehouse fills.
-- =============================================================================
SET search_path = marketplace;

ALTER TABLE warehouses  ADD CONSTRAINT warehouses_canton_fk  FOREIGN KEY (canton_code) REFERENCES cantons;
ALTER TABLE categories  ADD CONSTRAINT categories_parent_fk  FOREIGN KEY (parent_category_id) REFERENCES categories;
ALTER TABLE sellers     ADD CONSTRAINT sellers_canton_fk     FOREIGN KEY (canton_code) REFERENCES cantons;
ALTER TABLE products    ADD CONSTRAINT products_category_fk  FOREIGN KEY (category_id) REFERENCES categories;
ALTER TABLE products    ADD CONSTRAINT products_seller_fk    FOREIGN KEY (seller_id) REFERENCES sellers;
ALTER TABLE customers   ADD CONSTRAINT customers_canton_fk   FOREIGN KEY (canton_code) REFERENCES cantons;
ALTER TABLE orders      ADD CONSTRAINT orders_customer_fk    FOREIGN KEY (customer_id) REFERENCES customers;
ALTER TABLE orders      ADD CONSTRAINT orders_canton_fk      FOREIGN KEY (shipping_canton) REFERENCES cantons;
ALTER TABLE order_items ADD CONSTRAINT order_items_order_fk  FOREIGN KEY (order_id) REFERENCES orders ON DELETE CASCADE;
ALTER TABLE order_items ADD CONSTRAINT order_items_product_fk FOREIGN KEY (product_id) REFERENCES products;
ALTER TABLE order_items ADD CONSTRAINT order_items_seller_fk FOREIGN KEY (seller_id) REFERENCES sellers;
ALTER TABLE payments    ADD CONSTRAINT payments_order_fk     FOREIGN KEY (order_id) REFERENCES orders ON DELETE CASCADE;
ALTER TABLE returns     ADD CONSTRAINT returns_item_fk       FOREIGN KEY (order_item_id) REFERENCES order_items;
ALTER TABLE returns     ADD CONSTRAINT returns_order_fk      FOREIGN KEY (order_id) REFERENCES orders;
ALTER TABLE inventory   ADD CONSTRAINT inventory_product_fk  FOREIGN KEY (product_id) REFERENCES products;
ALTER TABLE inventory   ADD CONSTRAINT inventory_warehouse_fk FOREIGN KEY (warehouse_code) REFERENCES warehouses;

CREATE INDEX orders_customer_ts_idx   ON orders (customer_id, order_ts DESC);  -- "my orders"
CREATE INDEX orders_updated_at_idx    ON orders (updated_at);                  -- incremental extraction (later milestones)
CREATE INDEX order_items_product_idx  ON order_items (product_id);
CREATE INDEX payments_order_idx       ON payments (order_id);
CREATE INDEX returns_order_item_idx   ON returns (order_item_id);
CREATE INDEX products_category_idx    ON products (category_id);
