#!/usr/bin/env bash
# Tests incremental ingestion end to end: simulates a day of shop activity in
# PostgreSQL (inserts, updates and a delete across 7 tables, see
# tests/lakehouse/incremental_changes.sql), checks that the next ingest moves
# exactly those rows per table, that Iceberg then matches PostgreSQL row for row,
# and that a rerun commits nothing.
# CHANGES DATA, then restores the seeded state (re-seed + Iceberg full reload).
source "$(dirname "$0")/lib/common.sh"
source "$BIN/lib/tables.sh"

# Changed rows each table must report; tables not listed must report 0.
EXPECTED="orders=4 order_items=1 payments=2 returns=1 inventory=1 products=1 customers=2"

# The ingest prints one line per table: <table> <strategy> <changed_rows> ...
changed_rows() { awk -v t="$1" '$1 == t && NF >= 3 && $3 ~ /^[0-9]+$/ { print $3 }' <<<"$2"; }

step "Bring Iceberg up to date"
"$BIN/ingest-to-iceberg.sh" >/dev/null

step "Simulate a day of shop activity in PostgreSQL"
pg_sql -f /galaxberg/tests/lakehouse/incremental_changes.sql

step "Ingest again: each table must pick up exactly its changes"
out=$("$BIN/ingest-to-iceberg.sh")
echo "$out"
while read -r table _; do
  [ -n "$table" ] || continue
  want=0
  for pair in $EXPECTED; do [ "${pair%%=*}" = "$table" ] && want="${pair#*=}"; done
  got=$(changed_rows "$table" "$out")
  [ "$got" = "$want" ] || fail "$table: expected $want changed rows, ingest reported '${got:-nothing}'"
done <<<"$TABLES"
echo "OK: every table picked up exactly its changes ($EXPECTED, others 0)"

"$BIN/run-tests.sh" iceberg

step "Ingest once more: nothing changed, so nothing may be committed"
out=$("$BIN/ingest-to-iceberg.sh")
commits=$(grep -c 'no changes, nothing to commit' <<<"$out" || true)
tables=$(grep -c . <<<"$TABLES")
[ "$commits" = "$tables" ] || fail "a rerun without changes should commit nothing, but only $commits of $tables tables were skipped"
echo "OK: rerun was a no-op for all $tables tables"

step "Restore the seeded state (PostgreSQL re-seed + Iceberg rebuild)"
{ "$BIN/seed-postgres.sh"; "$BIN/reset-iceberg.sh"; "$BIN/ingest-to-iceberg.sh"; } >/dev/null
echo "OK: seeded state restored"
