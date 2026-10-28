#!/usr/bin/env bash
# Step B: copies new and changed orders from PostgreSQL into the Iceberg table
# iceberg.galaxberg.orders (incremental upsert, one atomic commit per run).
# Idempotent: a rerun without changes in PostgreSQL commits nothing.
source "$(dirname "$0")/lib/common.sh"

# Spark splits the JDBC read into parallel ranges of order_id; it needs the upper end.
max=$(pg_sql -tAc "SELECT coalesce(max(order_id), 1) FROM marketplace.orders") ||
  fail "cannot read marketplace.orders. Run bin/start-services.sh and bin/seed-postgres.sh first."
spark_sql -f /galaxberg/lakehouse/iceberg/ddl/orders.sql
spark_sql --hivevar max_order_id="$max" -f /galaxberg/lakehouse/iceberg/ingest/orders.sql
