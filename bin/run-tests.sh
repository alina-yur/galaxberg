#!/usr/bin/env bash
# Runs the tests. Read-only: changes no data.
#   bin/run-tests.sh            all of them, in this order
#   bin/run-tests.sh iceberg    just one group: harness | generator | postgres | iceberg | pruning | analytics
# Expects a seeded and ingested stack. The slower test that changes data is
# bin/test-incremental-ingest.sh.
source "$(dirname "$0")/lib/common.sh"

# The test runner itself: if a failing check's exit code got lost (e.g. in a
# pipe), every other test would be worthless. This is the bug that once hid a
# failing test. `if` deliberately suspends `set -e` to inspect the exit code.
test_harness() {
  step "Harness: a failing SQL check must fail the script"
  if pg_sql -c "SELECT 1/0" >/dev/null 2>&1; then
    fail "a failing psql statement did not fail the script"
  fi
  if spark_sql -e "SELECT raise_error('expected failure')" >/dev/null 2>&1; then
    fail "a failing spark-sql statement did not fail the script"
  fi
  echo "OK: failing psql and spark-sql checks fail the script"
}

test_generator() {
  step "Generator: Java unit tests (Maven in a Java 21 container)"
  check_runtime
  run "$CONTAINER" run --rm -v "$PWD/app/java-data-generator:/src" -v galaxberg-m2:/root/.m2 -w /src \
    "$MAVEN_IMAGE" mvn -q -B test
  echo "OK: generator unit tests passed"
}

test_postgres() {
  step "PostgreSQL: integrity checks on the seeded data"
  pg_sql -f /galaxberg/tests/postgres/seed_checks.sql
}

test_iceberg() {
  step "Iceberg: every table matches PostgreSQL row for row; orders are in the right monthly partitions"
  local sql="" table
  source "$BIN/lib/tables.sh"
  while read -r table _; do
    if [ -n "$table" ]; then
      sql+="$(render_sql tests/lakehouse/table_matches_postgres.sql table="$table")"$'\n'
    fi
  done <<<"$TABLES"
  sql+="$(cat tests/lakehouse/orders_partitions.sql)"
  # One Spark session for all checks; it stops at the first failing one.
  compose exec -T spark spark-sql -S -f /dev/stdin <<<"$sql" | sed '/^Response code$/d'
}

# Partition pruning: a filter on order_ts must read only the matching month's
# data file. "It should skip files" is easy to claim and hard to see, so this
# test reads Iceberg's own scan metrics, which Iceberg reports to Spark as SQL
# metrics (the numbers on the scan node in the Spark UI). Spark writes them to
# its event log, a JSON-lines file of everything the job did; we read it after
# the query: metric definitions give a name -> accumulator id, and
# "DriverAccumUpdates" events give id -> value.
# Honest scope: with one file per month, a file's min/max of order_ts excludes
# it as well, so this proves that files are skipped from manifest metadata, not
# which of the two (partition value or column statistics) did it.
test_pruning() {
  step "Iceberg: a filter on order_ts reads only the matching month's file (partition pruning)"
  local events files_in_month files_total result skipped
  events=$(compose exec -T spark bash -c '
    rm -rf /tmp/pruning-events && mkdir /tmp/pruning-events &&
    spark-sql -S --conf spark.eventLog.enabled=true --conf spark.eventLog.dir=/tmp/pruning-events \
              --conf spark.eventLog.compress=false --conf spark.eventLog.rolling.enabled=false \
              -f /galaxberg/tests/lakehouse/pruning_query.sql >/dev/null &&
    cat /tmp/pruning-events/*')
  metric() {
    local id
    id=$(grep -o "\"name\":\"$1\",\"accumulatorId\":[0-9]*" <<<"$events" | head -1 | grep -o '[0-9]*$') ||
      fail "metric '$1' not found in the Spark event log"
    grep 'DriverAccumUpdates' <<<"$events" | grep -o "\[$id,[0-9]*\]" | head -1 | tr -d '[]' | cut -d, -f2
  }
  result=$(metric "number of result data files")
  skipped=$(metric "number of skipped data files")

  # Expected: every file of November 2025 (UTC; month ordinal (2025-1970)*12+10 = 670),
  # and every other file skipped.
  read -r files_in_month files_total < <(spark_sql -e "
    SELECT count_if(partition.order_ts_month = 670), count(*) FROM iceberg.galaxberg.orders.files" | tail -1)
  echo "read $result data file(s), skipped $skipped; the table has $files_total, of which $files_in_month in 2025-11"
  [ "$result" = "$files_in_month" ] && [ "$skipped" = "$((files_total - files_in_month))" ] ||
    fail "Iceberg did not skip the data files of other months"
  echo "OK: only the November 2025 file(s) were read; the others were skipped from metadata"
}

# The analytical SQL runs without errors and its results are consistent:
# all 7 question files run (their output is discarded), then invariants are
# checked in the same session (tests/lakehouse/analytics_checks.sql).
test_analytics() {
  step "Analytics: every question runs; totals agree with PostgreSQL and across breakdowns"
  cat sql/analytics/[0-9][0-9]_*.sql tests/lakehouse/analytics_checks.sql |
    compose exec -T spark spark-sql -S -f /dev/stdin | grep -E '^(OK|result)' | grep -v '^result$'
}

groups="${*:-harness generator postgres iceberg pruning analytics}"
for g in $groups; do
  case "$g" in
    harness|generator|postgres|iceberg|pruning|analytics) ;;
    *) fail "unknown test group '$g' (expected: harness generator postgres iceberg pruning analytics)" ;;
  esac
done
for g in $groups; do "test_$g"; done
echo
echo "All tests passed: $groups"
