-- =============================================================================
-- Q4. Which products have the highest return rates?
--
-- Return rate = returned units / sold units. Rejected return requests don't
-- count. Products with few sales are left out (minimum 50 units): one return
-- out of two sales is a 50 % rate but says nothing. Ignoring small samples like
-- this is a standard precaution against noisy rates.
-- =============================================================================

CREATE OR REPLACE TEMPORARY VIEW returned_units AS
SELECT i.product_id, sum(r.quantity) AS units_returned, sum(coalesce(r.refund_chf, 0)) AS refunded_chf
FROM iceberg.galaxberg.returns r
JOIN iceberg.galaxberg.order_items i ON i.order_item_id = r.order_item_id
WHERE r.status <> 'rejected'
GROUP BY i.product_id;

SELECT '=== Q4a. Highest return rates (products with at least 50 units sold) ===' AS ` `;
SELECT s.product_name,
       s.category,
       s.units_sold,
       coalesce(r.units_returned, 0)                                   AS units_returned,
       round(100 * coalesce(r.units_returned, 0) / s.units_sold, 1)    AS return_rate_pct,
       round(coalesce(r.refunded_chf, 0), 0)                           AS refunded_chf
FROM (SELECT product_id, product_name, category, sum(quantity) AS units_sold
      FROM sales_lines GROUP BY product_id, product_name, category) s
LEFT JOIN returned_units r USING (product_id)
WHERE s.units_sold >= 50
ORDER BY return_rate_pct DESC
LIMIT 10;

SELECT '--- Q4b. Return rate by category ---' AS ` `;
SELECT s.category,
       sum(s.quantity)                                                AS units_sold,
       sum(coalesce(r.units_returned, 0))                             AS units_returned,
       round(100 * sum(coalesce(r.units_returned, 0)) / sum(s.quantity), 1) AS return_rate_pct
FROM (SELECT product_id, category, sum(quantity) AS quantity FROM sales_lines GROUP BY product_id, category) s
LEFT JOIN returned_units r USING (product_id)
GROUP BY s.category
ORDER BY return_rate_pct DESC;
