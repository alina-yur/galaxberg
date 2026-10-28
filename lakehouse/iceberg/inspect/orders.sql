-- =============================================================================
-- Look inside iceberg.galaxberg.orders through Iceberg's metadata tables.
--
-- Every Iceberg table has companion tables (<table>.snapshots, .files, ...)
-- that expose its metadata as rows, so you can explore the storage layer with
-- plain SQL. Run with `bin/inspect-iceberg.sh` (which also lists the raw S3 objects).
--
-- The layers, top to bottom:
--   catalog row -> metadata.json -> manifest list (snap-*.avro)
--               -> manifests (*-m0.avro) -> data files (*.parquet)
-- =============================================================================

SELECT '--- A query: Black Friday 2025. The filter is on order_ts, so Iceberg skips the 24 other monthly files from metadata alone (checked by bin/run-tests.sh pruning)' AS ` `;
SELECT count(*)                AS orders,
       sum(total_chf)          AS revenue_chf,
       round(avg(total_chf), 2) AS avg_basket_chf
FROM iceberg.galaxberg.orders
WHERE order_ts >= TIMESTAMP '2025-11-28 00:00:00 Europe/Zurich'
  AND order_ts <  TIMESTAMP '2025-11-29 00:00:00 Europe/Zurich';

SELECT '--- Snapshots: one per commit that changes data (INSERT, MERGE, DELETE...). A MERGE into an empty table shows up as append' AS ` `;
SELECT committed_at, snapshot_id, parent_id, operation,
       summary['added-data-files']  AS added_files,
       summary['added-records']     AS added_rows,
       summary['total-records']     AS total_rows
FROM iceberg.galaxberg.orders.snapshots
ORDER BY committed_at;

SELECT '--- Manifests: index files listing data files, with per-partition summaries' AS ` `;
SELECT path, length, added_data_files_count, existing_data_files_count, deleted_data_files_count
FROM iceberg.galaxberg.orders.manifests;

SELECT '--- Partitions: one per month of order_ts (UTC). Note 2023-12: orders placed just after midnight on 1 Jan in Zurich' AS ` `;
SELECT partition.order_ts_month AS month_ordinal,
       date_format(add_months(DATE '1970-01-01', partition.order_ts_month), 'yyyy-MM') AS month,
       record_count, file_count,
       total_data_file_size_in_bytes AS bytes
FROM iceberg.galaxberg.orders.partitions
ORDER BY month_ordinal;

SELECT '--- Data files: Parquet, with row counts and per-column min/max that let Iceberg skip files' AS ` `;
SELECT regexp_extract(file_path, 'data/(.*)$', 1) AS file,
       file_format, record_count, file_size_in_bytes AS bytes,
       readable_metrics.order_ts.lower_bound AS min_order_ts,
       readable_metrics.order_ts.upper_bound AS max_order_ts,
       readable_metrics.total_chf.upper_bound AS max_total_chf
FROM iceberg.galaxberg.orders.files
ORDER BY file
LIMIT 5;

SELECT '--- Totals' AS ` `;
SELECT count(*) AS data_files, sum(record_count) AS rows,
       sum(file_size_in_bytes) AS parquet_bytes,
       round(sum(file_size_in_bytes) / sum(record_count), 1) AS bytes_per_row
FROM iceberg.galaxberg.orders.files;

SELECT '--- metadata.json history: every change writes a new one, also changes without data (CREATE TABLE, SET IDENTIFIER FIELDS). The catalog points at the newest' AS ` `;
SELECT timestamp, file FROM iceberg.galaxberg.orders.metadata_log_entries ORDER BY timestamp;
