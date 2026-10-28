#!/usr/bin/env bash
# Step C: answers the shop's business questions with SQL on the Iceberg tables
# (top products, cantons, language regions, returns, returning customers,
# sellers, Black Friday). Read-only. Run bin/ingest-to-iceberg.sh first.
#   bin/run-analytics.sh               all questions
#   bin/run-analytics.sh 07            only the files starting with 07
# All files run in one Spark session after 00_sales_lines.sql, which defines
# what counts as a sale (see that file). Without a filter it ends with the
# evidence that these are analytical workloads: query plans from PostgreSQL
# and Spark for the same question (sql/analytics/why_analytical_*.sql).
source "$(dirname "$0")/lib/common.sh"

files=(sql/analytics/00_sales_lines.sql)
for f in sql/analytics/[0-9][0-9]_*.sql; do
  case "$f" in */00_*) continue ;; esac
  if [ $# -eq 0 ] || [[ "$(basename "$f")" == "$1"* ]]; then files+=("$f"); fi
done
[ ${#files[@]} -gt 1 ] || fail "no analytics file matches '$1' in sql/analytics/"

step "Analytical queries on Iceberg: ${files[*]#sql/analytics/}"
cat "${files[@]}" | compose exec -T spark spark-sql -S -f /dev/stdin | sed '/^Response code$/d'

if [ $# -eq 0 ]; then
  step "Why this is an analytical workload: PostgreSQL's plan for an OLTP query vs. an analytical one"
  pg_sql -f /galaxberg/sql/analytics/why_analytical_postgres.sql
  step "The same analytical question in Spark on Iceberg: only the needed columns are read"
  spark_sql -f /galaxberg/sql/analytics/why_analytical_spark.sql
fi
