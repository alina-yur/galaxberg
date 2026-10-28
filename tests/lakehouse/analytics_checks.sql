-- =============================================================================
-- Tests for the analytical SQL (bin/run-tests.sh analytics). Runs after
-- sql/analytics/00_sales_lines.sql in the same session. Each check fails with
-- raise_error, so spark-sql exits 1.
-- =============================================================================

-- 1. The shared sales view neither loses nor duplicates order lines. Its inner
--    joins (product, category, canton) would silently drop lines whose
--    reference is missing, and a bad join key could multiply them.
SELECT CASE WHEN view_lines = expected_lines
            THEN concat('OK: sales_lines has exactly one row per order line of a non-cancelled order (', view_lines, ')')
            ELSE raise_error(concat('sales_lines has ', view_lines, ' rows, expected ', expected_lines))
       END AS result
FROM (SELECT (SELECT count(*) FROM sales_lines) AS view_lines,
             (SELECT count(*) FROM iceberg.galaxberg.order_items i
              JOIN iceberg.galaxberg.orders o ON o.order_id = i.order_id
              WHERE o.status <> 'cancelled') AS expected_lines);

-- 2. The revenue definition gives the same total when computed independently
--    in PostgreSQL (the query runs inside PostgreSQL via the JDBC query option).
CREATE OR REPLACE TEMPORARY VIEW pg_net_revenue
USING jdbc
OPTIONS (
  url      'jdbc:postgresql://postgres:5432/galaxberg',
  user     'galaxberg',
  password 'galaxberg',
  query    'SELECT sum(i.line_total_chf - i.vat_chf) AS total FROM marketplace.order_items i
            JOIN marketplace.orders o USING (order_id) WHERE o.status <> ''cancelled'''
);
SELECT CASE WHEN iceberg_total = postgres_total
            THEN concat('OK: net revenue ', iceberg_total, ' CHF is identical in Iceberg and PostgreSQL')
            ELSE raise_error(concat('net revenue differs: Iceberg ', iceberg_total, ', PostgreSQL ', postgres_total))
       END AS result
FROM (SELECT (SELECT sum(net_revenue_chf) FROM sales_lines) AS iceberg_total,
             (SELECT total FROM pg_net_revenue) AS postgres_total);

-- 3. Every breakdown adds up to the same total: canton, language region,
--    category and seller views slice the same revenue differently.
SELECT CASE WHEN count(DISTINCT total) = 1
            THEN 'OK: revenue by canton, region, category and seller all add up to the same total'
            ELSE raise_error('the revenue breakdowns do not add up to the same total')
       END AS result
FROM (SELECT sum(r) AS total FROM (SELECT sum(net_revenue_chf) AS r FROM sales_lines GROUP BY canton_code)
      UNION ALL SELECT sum(r) FROM (SELECT sum(net_revenue_chf) AS r FROM sales_lines GROUP BY language_region)
      UNION ALL SELECT sum(r) FROM (SELECT sum(net_revenue_chf) AS r FROM sales_lines GROUP BY top_category)
      UNION ALL SELECT sum(r) FROM (SELECT sum(net_revenue_chf) AS r FROM sales_lines GROUP BY seller_id));

-- 4. The Black Friday query finds the effect built into the data: for both
--    years, Black Friday revenue is at least 3x the median November day.
--    (Uses the views from 07_black_friday.sql, which runs before this file.)
SELECT CASE WHEN count(*) = 2 AND min(uplift) >= 3
            THEN concat('OK: Black Friday is ', round(min(uplift), 1), 'x or more a normal November day in both years')
            ELSE raise_error(concat('expected a Black Friday uplift >= 3 in 2 years, got ', count(*), ' years, min ', min(uplift)))
       END AS result
FROM (SELECT d.revenue / b.median_revenue AS uplift
      FROM baseline b JOIN daily d ON d.order_date = b.black_friday);
