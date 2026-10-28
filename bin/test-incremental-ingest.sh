#!/usr/bin/env bash
# Tests incremental ingestion end to end: changes 4 orders in PostgreSQL (3
# shipped, 1 new), checks that the next ingest moves exactly those 4 rows, that
# Iceberg then matches PostgreSQL, and that a rerun commits nothing.
# CHANGES DATA, then restores the seeded state (re-seed + Iceberg full reload).
source "$(dirname "$0")/lib/common.sh"

step "Bring Iceberg up to date"
"$BIN/ingest-to-iceberg.sh" >/dev/null

step "Simulate a day of shop activity in PostgreSQL"
pg_sql -f /galaxberg/tests/lakehouse/incremental_changes.sql

step "Ingest again: expect exactly 4 changed rows"
out=$("$BIN/ingest-to-iceberg.sh")
echo "$out"
# The ingest job prints "<watermark>  <changed_rows>".
grep -qE '^[0-9: -]+[[:space:]]4$' <<<"$out" || fail "expected ingest to pick up exactly 4 changed rows"

"$BIN/run-tests.sh" iceberg

step "Ingest once more: nothing changed, so nothing may be committed"
out=$("$BIN/ingest-to-iceberg.sh")
grep -q 'no changes: nothing to commit' <<<"$out" || fail "a second ingest without changes should commit nothing"
echo "OK: incremental ingest picked up 4 changes; rerun was a no-op"

step "Restore the seeded state (PostgreSQL re-seed + Iceberg rebuild)"
{ "$BIN/seed-postgres.sh"; "$BIN/reset-iceberg.sh"; "$BIN/ingest-to-iceberg.sh"; } >/dev/null
echo "OK: seeded state restored"
