#!/usr/bin/env bash
# Step B: copies new and changed rows of all 11 shop tables from PostgreSQL into
# Iceberg tables iceberg.galaxberg.<table>. One atomic commit per changed table;
# a table without changes gets no commit. Idempotent: rerun it as often as you like.
#
# Everything runs in ONE Spark session (one JVM start instead of 22): the SQL
# templates are filled in per table here and streamed to spark-sql, which stops
# at the first failing statement.
source "$(dirname "$0")/lib/common.sh"

source "$BIN/lib/tables.sh"   # TABLES: which table is ingested how
ICEBERG=lakehouse/iceberg

# "a,b" -> "t.a = s.a AND t.b = s.b": the key as a MERGE/join condition.
key_match() {
  local cond="" col
  for col in ${1//,/ }; do cond="${cond:+$cond AND }t.$col = s.$col"; done
  echo "$cond"
}

pg_sql -tAc "SELECT 1 FROM marketplace.orders LIMIT 1" >/dev/null ||
  fail "cannot read marketplace.orders. Run bin/start-services.sh and bin/seed-postgres.sh first."

# Build the whole job as one SQL script.
sql="CREATE NAMESPACE IF NOT EXISTS iceberg.galaxberg COMMENT 'Galaxberg marketplace data, ingested from PostgreSQL';"$'\n'
while read -r table strategy key split; do
  [ -n "$table" ] || continue
  sql+="$(cat "$ICEBERG/ddl/$table.sql")"$'\n'
  case "$strategy" in
    full-compare)
      sql+="$(render_sql "$ICEBERG/ingest/full_compare.sql" table="$table" key_match="$(key_match "$key")")" ;;
    watermark)
      # Spark splits the JDBC read into parallel ranges of the split column; it needs the upper end.
      # (</dev/null: otherwise psql would read the rest of this loop's table list from stdin.)
      upper=$(pg_sql -tAc "SELECT coalesce(max($split), 1) FROM marketplace.$table" </dev/null)
      sql+="$(render_sql "$ICEBERG/ingest/watermark_upsert.sql" table="$table" key_match="$(key_match "$key")" \
                         split_column="$split" split_upper="$upper")" ;;
    child-of-orders)
      sql+="$(cat "$ICEBERG/ingest/order_items.sql")" ;;
    *) fail "unknown strategy '$strategy' for table $table" ;;
  esac
  sql+=$'\n'
done <<<"$TABLES"

sql+="
SELECT table_name, row_count FROM (
$(while read -r table _; do
    if [ -n "$table" ]; then echo "  SELECT '$table' AS table_name, count(*) AS row_count FROM iceberg.galaxberg.$table UNION ALL"; fi
  done <<<"$TABLES")
  SELECT NULL, NULL) WHERE table_name IS NOT NULL;"

step "Ingest $(echo "$TABLES" | grep -c .) tables in one Spark session"
compose exec -T spark spark-sql -S -f /dev/stdin <<<"$sql" | sed '/^Response code$/d'
