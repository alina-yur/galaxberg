#!/usr/bin/env bash
# Generates the deterministic shop dataset (Java 21 generator, in a container)
# and bulk-loads it into PostgreSQL, then runs the integrity checks.
# Idempotent: recreates the marketplace schema, so reruns give the same data.
#   SIZE=small|medium|large (default medium), SEED=<number> (default 20241129)
source "$(dirname "$0")/lib/common.sh"

check_runtime
step "Generate CSV files into data/seed (size $SIZE, seed $SEED)"
compose --profile tools build generator
mkdir -p data/seed
compose --profile tools run --rm generator --size "$SIZE" --seed "$SEED" --out /out

step "Recreate the schema and bulk-load with COPY; foreign keys and indexes after the load"
[ -f data/seed/manifest.json ] || fail "the generator did not write a complete dataset to data/seed"
pg_sql -f /galaxberg/postgres/schema/01_tables.sql
pg_sql -f /galaxberg/postgres/seed/load.sql
pg_sql -f /galaxberg/postgres/schema/02_constraints_indexes.sql
pg_sql -c "ANALYZE"

step "Integrity checks"
pg_sql -f /galaxberg/tests/postgres/seed_checks.sql
pg_sql -f /galaxberg/postgres/seed/summary.sql
