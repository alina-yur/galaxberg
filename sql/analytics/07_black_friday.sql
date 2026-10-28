-- =============================================================================
-- Q7. How did Black Friday affect sales?
--
-- Black Friday is the Friday after the fourth Thursday of November (2024-11-29,
-- 2025-11-28); Cyber Monday follows three days later. The "uplift" compares a
-- day with the median day of the same year's November excluding Black Week, a
-- robust baseline: the median ignores the spikes that an average would absorb.
-- =============================================================================

CREATE OR REPLACE TEMPORARY VIEW daily AS
SELECT order_date, count(DISTINCT order_id) AS orders, sum(net_revenue_chf) AS revenue
FROM sales_lines
GROUP BY order_date;

CREATE OR REPLACE TEMPORARY VIEW black_fridays AS
SELECT * FROM VALUES (2024, DATE '2024-11-29'), (2025, DATE '2025-11-28') AS t(year, black_friday);

-- Baseline: median November day outside Black Week (Monday before to Cyber Monday).
CREATE OR REPLACE TEMPORARY VIEW baseline AS
SELECT b.year, b.black_friday, median(d.revenue) AS median_revenue, median(d.orders) AS median_orders
FROM black_fridays b
JOIN daily d ON year(d.order_date) = b.year AND month(d.order_date) = 11
           AND d.order_date NOT BETWEEN date_sub(b.black_friday, 4) AND date_add(b.black_friday, 3)
GROUP BY b.year, b.black_friday;

SELECT '=== Q7a. Black Week, day by day, vs. a normal November day (CHF, excl. VAT) ===' AS ` `;
SELECT d.order_date,
       date_format(d.order_date, 'EEE')                AS day,
       CASE datediff(d.order_date, b.black_friday) WHEN 0 THEN 'Black Friday'
                                                   WHEN 3 THEN 'Cyber Monday' ELSE '' END AS event,
       d.orders,
       round(d.revenue, 0)                             AS net_revenue_chf,
       round(d.revenue / b.median_revenue, 1)          AS x_normal_day
FROM daily d
JOIN baseline b ON d.order_date BETWEEN date_sub(b.black_friday, 4) AND date_add(b.black_friday, 3)
ORDER BY d.order_date;

SELECT '--- Q7b. Black Week (Mon-Mon) as a share of the whole year ---' AS ` `;
SELECT b.year,
       round(sum(IF(d.order_date BETWEEN date_sub(b.black_friday, 4) AND date_add(b.black_friday, 3), d.revenue, 0)), 0) AS black_week_chf,
       round(sum(d.revenue), 0)                                                                                       AS year_chf,
       round(100 * sum(IF(d.order_date BETWEEN date_sub(b.black_friday, 4) AND date_add(b.black_friday, 3), d.revenue, 0))
                 / sum(d.revenue), 1)                                                                                 AS black_week_share_pct,
       round(100 * 8 / 365.0, 1)                                                                                      AS share_if_evenly_spread_pct
FROM baseline b
JOIN daily d ON year(d.order_date) = b.year
GROUP BY b.year
ORDER BY b.year;
