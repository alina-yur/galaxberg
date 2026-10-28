-- =============================================================================
-- Q2. Which cantons generate the most revenue?
--
-- Absolute revenue mostly mirrors population (Zurich is big), so the query
-- also normalises per inhabitant, which shows where Galaxberg is relatively
-- strong. SUM(...) OVER () is a window function: the grand total, computed
-- alongside the grouped rows, used for the share column.
-- =============================================================================

SELECT '=== Q2. Revenue by shipping canton (CHF, excl. VAT) ===' AS ` `;
SELECT r.canton_code,
       r.canton_name,
       r.language_region,
       r.orders,
       round(r.revenue, 0)                                    AS net_revenue_chf,
       round(100 * r.revenue / sum(r.revenue) OVER (), 1)     AS share_pct,
       round(r.revenue / k.population, 2)                     AS chf_per_inhabitant
FROM (SELECT canton_code, canton_name, language_region,
             count(DISTINCT order_id) AS orders, sum(net_revenue_chf) AS revenue
      FROM sales_lines
      GROUP BY canton_code, canton_name, language_region) r
JOIN iceberg.galaxberg.cantons k ON k.canton_code = r.canton_code
ORDER BY r.revenue DESC;
