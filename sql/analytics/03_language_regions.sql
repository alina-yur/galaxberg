-- =============================================================================
-- Q3. How do sales differ between German-, French- and Italian-speaking regions?
--
-- A region is the main language of the shipping canton (bilingual cantons such
-- as Bern or Valais count for their majority language). Two views: overall
-- size and basket, then the category mix, where regional tastes show up
-- (the generator builds some in, e.g. fragrances in Romandie, coffee machines
-- in Ticino). PIVOT turns the regions into columns for easy comparison.
-- =============================================================================

SELECT '=== Q3a. Language regions: orders, revenue, average order (CHF, excl. VAT) ===' AS ` `;
SELECT language_region,
       count(DISTINCT order_id)                                  AS orders,
       round(sum(net_revenue_chf), 0)                            AS net_revenue_chf,
       round(sum(net_revenue_chf) / count(DISTINCT order_id), 2) AS avg_order_chf,
       round(100 * sum(net_revenue_chf) / sum(sum(net_revenue_chf)) OVER (), 1) AS share_pct
FROM sales_lines
GROUP BY language_region
ORDER BY net_revenue_chf DESC;

SELECT '--- Q3b. Category share of each region''s revenue (%): where tastes differ ---' AS ` `;
SELECT *
FROM (SELECT category, language_region,
             100 * sum(net_revenue_chf) / sum(sum(net_revenue_chf)) OVER (PARTITION BY language_region) AS pct
      FROM sales_lines
      GROUP BY category, language_region)
PIVOT (round(first(pct), 1) FOR language_region IN ('de' AS de_pct, 'fr' AS fr_pct, 'it' AS it_pct))
ORDER BY greatest(abs(fr_pct - de_pct), abs(it_pct - de_pct)) DESC
LIMIT 8;
