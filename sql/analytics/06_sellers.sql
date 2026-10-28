-- =============================================================================
-- Q6. Which sellers perform best?
--
-- "Best" depends on whom you ask, so several measures side by side: revenue,
-- the commission Galaxberg earns, and the return rate (a quality signal).
-- Galaxberg's own first-party shop is shown separately from marketplace sellers.
-- =============================================================================

SELECT '=== Q6. Top 10 marketplace sellers by net revenue, with commission and return rate ===' AS ` `;
WITH seller_sales AS (
  SELECT seller_id, count(DISTINCT order_id) AS orders, sum(quantity) AS units, sum(net_revenue_chf) AS revenue
  FROM sales_lines GROUP BY seller_id
), seller_returns AS (
  SELECT i.seller_id, sum(r.quantity) AS units_returned
  FROM iceberg.galaxberg.returns r
  JOIN iceberg.galaxberg.order_items i ON i.order_item_id = r.order_item_id
  WHERE r.status <> 'rejected'
  GROUP BY i.seller_id
)
SELECT s.name                                                    AS seller,
       s.canton_code,
       ss.orders,
       round(ss.revenue, 0)                                      AS net_revenue_chf,
       round(ss.revenue * s.commission_rate, 0)                  AS commission_chf,
       round(100 * coalesce(sr.units_returned, 0) / ss.units, 1) AS return_rate_pct
FROM seller_sales ss
JOIN iceberg.galaxberg.sellers s USING (seller_id)
LEFT JOIN seller_returns sr USING (seller_id)
WHERE NOT s.is_first_party
ORDER BY ss.revenue DESC
LIMIT 10;

SELECT '--- First-party (Galaxberg) vs. marketplace sellers ---' AS ` `;
SELECT IF(s.is_first_party, 'Galaxberg (first party)', 'marketplace sellers') AS seller_type,
       count(DISTINCT s.seller_id)                                            AS sellers,
       round(sum(l.net_revenue_chf), 0)                                       AS net_revenue_chf,
       round(100 * sum(l.net_revenue_chf) / sum(sum(l.net_revenue_chf)) OVER (), 1) AS share_pct
FROM sales_lines l
JOIN iceberg.galaxberg.sellers s USING (seller_id)
GROUP BY 1;
