-- =============================================================================
-- Q1. What are the top-selling products in Switzerland?
--
-- Ranked by net revenue (excluding VAT), with units sold for comparison: a
-- cheap product can sell many units and still earn less than one laptop line.
-- Analytical because it reads every sale over two years and aggregates it;
-- no index helps, the work is scanning and summing.
-- =============================================================================

SELECT '=== Q1. Top 10 products by net revenue (CHF, excl. VAT, cancelled orders excluded) ===' AS ` `;
SELECT product_name,
       brand,
       category,
       sum(quantity)                      AS units,
       count(DISTINCT order_id)           AS orders,
       round(sum(net_revenue_chf), 0)     AS net_revenue_chf
FROM sales_lines
GROUP BY product_id, product_name, brand, category
ORDER BY net_revenue_chf DESC
LIMIT 10;

SELECT '--- Revenue by top-level category ---' AS ` `;
SELECT top_category,
       sum(quantity)                                   AS units,
       round(sum(net_revenue_chf), 0)                  AS net_revenue_chf,
       round(100 * sum(net_revenue_chf) / sum(sum(net_revenue_chf)) OVER (), 1) AS share_pct
FROM sales_lines
GROUP BY top_category
ORDER BY net_revenue_chf DESC;
