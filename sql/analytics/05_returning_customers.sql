-- =============================================================================
-- Q5. How much revenue comes from returning customers?
--
-- A customer's first order is "new", every later one "returning". The window
-- function row_number() OVER (PARTITION BY customer_id ORDER BY order_ts)
-- numbers each customer's orders in time order, like sorting each customer's
-- list in a Java groupingBy and taking the index.
-- =============================================================================

CREATE OR REPLACE TEMPORARY VIEW customer_orders AS
SELECT customer_id, order_id, net_revenue_chf,
       row_number() OVER (PARTITION BY customer_id ORDER BY order_ts, order_id) AS nth_order
FROM (SELECT customer_id, order_id, min(order_ts) AS order_ts, sum(net_revenue_chf) AS net_revenue_chf
      FROM sales_lines GROUP BY customer_id, order_id);

SELECT '=== Q5a. Revenue from first orders vs. repeat orders (CHF, excl. VAT) ===' AS ` `;
SELECT IF(nth_order = 1, 'first order', 'repeat order')   AS order_type,
       count(*)                                           AS orders,
       round(sum(net_revenue_chf), 0)                     AS net_revenue_chf,
       round(100 * sum(net_revenue_chf) / sum(sum(net_revenue_chf)) OVER (), 1) AS share_pct
FROM customer_orders
GROUP BY 1
ORDER BY 1;

SELECT '--- Q5b. Customers by number of orders: a long tail and a loyal core ---' AS ` `;
SELECT orders_per_customer,
       count(*)                                                 AS customers,
       round(100 * count(*) / sum(count(*)) OVER (), 1)         AS customers_pct,
       round(sum(revenue), 0)                                   AS net_revenue_chf,
       round(100 * sum(revenue) / sum(sum(revenue)) OVER (), 1) AS revenue_pct
FROM (SELECT CASE WHEN n = 1 THEN '1' WHEN n <= 3 THEN '2-3' WHEN n <= 10 THEN '4-10'
                  WHEN n <= 30 THEN '11-30' ELSE '31+' END AS orders_per_customer,
             CASE WHEN n = 1 THEN 1 WHEN n <= 3 THEN 2 WHEN n <= 10 THEN 3 WHEN n <= 30 THEN 4 ELSE 5 END AS bucket,
             revenue
      FROM (SELECT customer_id, count(*) AS n, sum(net_revenue_chf) AS revenue
            FROM customer_orders GROUP BY customer_id))
GROUP BY bucket, orders_per_customer
ORDER BY bucket;
