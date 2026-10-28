-- =============================================================================
-- Step C, shared definition: what counts as a sale.
--
-- Every analytical query below builds on this one view, so "revenue" means the
-- same thing everywhere. (BI tools call such shared definitions a semantic
-- layer; without one, two dashboards soon show two different revenues.)
--
--   * One row per order line, with its order, product, category, seller and
--     the shipping canton's language region joined in. Analysts call this a
--     wide, denormalised table: all the context in one place, so each question
--     is a simple GROUP BY.
--   * Cancelled orders are excluded.
--   * net_revenue_chf = line total MINUS the VAT it contains. Swiss prices
--     include VAT, but VAT belongs to the tax authority, not to Galaxberg.
--   * Revenue is before returns; refunds are analysed separately (04_returns).
--   * Days are in Swiss time: the Spark session time zone is Europe/Zurich.
--
-- A temporary view stores nothing: Spark folds it into each query that uses
-- it and reads only the columns that query needs.
-- =============================================================================

CREATE OR REPLACE TEMPORARY VIEW sales_lines AS
SELECT o.order_id,
       o.order_ts,
       to_date(o.order_ts)        AS order_date,
       o.customer_id,
       o.channel,
       o.shipping_canton          AS canton_code,
       k.name                     AS canton_name,
       k.language_region,
       i.order_item_id,
       i.product_id,
       p.name                     AS product_name,
       p.brand,
       c.name                     AS category,
       coalesce(top.name, c.name) AS top_category,
       i.seller_id,
       i.quantity,
       i.line_total_chf,
       i.vat_chf,
       i.line_total_chf - i.vat_chf AS net_revenue_chf
FROM iceberg.galaxberg.order_items i
JOIN iceberg.galaxberg.orders      o   ON o.order_id = i.order_id
JOIN iceberg.galaxberg.products    p   ON p.product_id = i.product_id
JOIN iceberg.galaxberg.categories  c   ON c.category_id = p.category_id
LEFT JOIN iceberg.galaxberg.categories top ON top.category_id = c.parent_category_id
JOIN iceberg.galaxberg.cantons     k   ON k.canton_code = o.shipping_canton
WHERE o.status <> 'cancelled';
