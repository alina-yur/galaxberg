# Status

_Last updated: 2026-10-28_

Milestones 1 and 2 are done. The `orders` table flows incrementally from PostgreSQL into Iceberg, and the tests
compare the two row by row and measure partition pruning. Next is Milestone 3: the other 10 tables and analytical SQL.

The full explanation of what was built and why is in [README.md](README.md) (walkthrough + decision log),
[docs/architecture.md](docs/architecture.md) and [docs/concepts.md](docs/concepts.md) (glossary). This file tracks
progress, what was verified and how, and what is still open.

## Milestone 1: done ✅

Compose infrastructure (PostgreSQL 17.6, SeaweedFS 4.48, bucket setup), 11-table shop schema with constraints,
deterministic Java 21 generator (small/medium/large), bulk load with foreign keys and indexes after the load.

## Milestone 2: done ✅

Spark 4.1.3 / Java 21 image with checksummed Iceberg 1.12.0 jars; JDBC catalog in `iceberg_catalog`; `S3FileIO` on
SeaweedFS; `iceberg.galaxberg.orders` with declared DDL and monthly hidden partitioning; incremental watermark +
`MERGE` ingestion; OLTP demo; inspection queries; tests.

### Changes on 2026-10-28

1. **Fixed: failing tests could pass silently.** The earlier theory (`spark-sql -f` ignores a failing last statement)
   was tested and is wrong: `spark-sql -f` exits 1 wherever the failing statement is. The real cause was the
   Makefile. macOS ships GNU Make 3.81, which silently ignores `.SHELLFLAGS` (added in Make 3.82), so `pipefail` was
   never on and `spark-sql … | sed` returned sed's exit code 0. **Consequence: all test results from before
   2026-10-28 that went through a piped target were untrustworthy**, including the claim that `make test-ingest`
   failed on a bad copy (re-verified below).
2. **Make replaced by bash scripts in `bin/`**, each named for what it does (`bin/seed-postgres.sh`,
   `bin/ingest-to-iceberg.sh`, …), with `set -euo pipefail` in `bin/lib/common.sh`. Written for bash 3.2 (macOS
   `/bin/bash`). Reason: the audience are Java developers who rarely use Make, and Make's quirks caused bug 1. A
   new test group `harness` checks that a failing psql and spark-sql statement fail the script.
3. **Partition test rewritten.** The hard-coded "24–25 partitions" broke as soon as data outside the seed range
   arrived (`test-incremental` adds an order dated today). It now checks that every month's partition holds exactly
   PostgreSQL's orders for that month, computed in UTC like Iceberg's `month()` transform.
4. **Partition pruning verified and tested** (was open issue 2). New test group `pruning` reads Iceberg's scan
   metrics from Spark's event log. Iceberg's `LoggingMetricsReporter` was tried again and still logged nothing; the
   event-log route works and is more robust anyway.
5. **README rewritten** as a walkthrough for Java developers new to data engineering, with Mermaid diagrams and a
   full decision log. New `docs/architecture.md` (containers, storage layout, ingest and commit sequences) and
   `docs/concepts.md` (glossary).
6. **Plain-language pass** over the SQL comments: abbreviations spelled out (CTAS, CDC, OLTP), jargon explained
   (anti-join, watermark, upsert), outdated comments in the inspect queries corrected.

### Verified (actually run, M4 MacBook, Podman VM 6 CPUs / 10 GB, 2026-10-28)

- From a clean slate, with `/bin/bash` 3.2: `reset-everything`, `start-services`, `seed-postgres`, `run-oltp-demo`,
  `ingest-to-iceberg`, `run-tests`, `test-incremental-ingest` all succeeded, in 129 s total (before the `pruning`
  group was added; see the final run below).
- Final run after all changes, same clean-slate sequence including the `pruning` group: all green, 131 s.
- **Negative tests (each check seen failing on purpose):**
  - `harness` fails when `pipefail` is removed from `common.sh` ("a failing spark-sql statement did not fail the script").
  - `iceberg` fails (exit 1) after deleting one order in Iceberg.
  - `pruning` fails when the query filters on `total_chf > 0` instead of `order_ts` (25 files read, 0 skipped).
  - `run-tests.sh` rejects an unknown group name before running anything.
- The partition check reports 25 months on the seed data and 26 after `test-incremental-ingest` adds today's order.
- **Partition pruning:** the Black Friday 2025 query reads 1 data file and skips 24 (Iceberg scan metrics
  `number of result data files` / `number of skipped data files`), 1 manifest scanned, 98 ms planning. Caveat:
  with one file per month, the files' min/max of `order_ts` would also exclude them, so this proves skipping from
  metadata, not which mechanism did it.
- **Storage, measured:** 25 Parquet files, 4,350,294 bytes, 43.5 bytes per order (zstd); `orders.csv` is 19,636,896
  bytes. The earlier figure of "~23 MB of CSV" was wrong; ~41 bytes/order was an earlier run's value.
- The catalog's commit statement, read from `JdbcUtil` in the Iceberg 1.12.0 jar, is a conditional `UPDATE … WHERE
  metadata_location = <old>`: a compare-and-set.
- After the first ingest: 3 metadata.json versions (CREATE TABLE, SET IDENTIFIER FIELDS, MERGE), 1 snapshot
  (operation `append`), 1 manifest listing 25 files.
- `spark-sql` start-up overhead: 3.6 s for `SELECT 1`.
- Carried over from 2026-10-26 (not affected by the pipefail bug, since observed directly): Spark pushes the watermark
  filter into the PostgreSQL query (`PushedFilters` in EXPLAIN); a rerun without changes creates no snapshot; Black
  Friday 2025 has 989 orders in both PostgreSQL and Iceberg.

### Not verified or known issues

1. `SIZE=large` and Docker (instead of Podman) are untested.
2. The Mermaid diagrams were written for GitHub's renderer and not yet looked at rendered.
3. Parquet file sizes vary slightly between runs (43.5 vs. ~41 bytes/order). Probably the row order within files
   (parallel JDBC reads), which affects compression; not investigated.

## Next session

1. Milestone 3: ingest the remaining 10 tables. Generalise the DDL + MERGE pattern; decide per table whether a
   watermark exists (`updated_at`) or a full-refresh MERGE is right (small reference tables such as `cantons`).
2. Analytical SQL: top products, cantons and language regions, Black Friday, returns by category and seller.
3. Extend the tests: per-table equality checks, generated from one template.

## Local environment notes

- Host Java: SDKMAN GraalVM CE 25. It isn't used by the project (everything runs in containers). Homebrew's OpenJDK 27
  is what `mvn` picks up by default.
- Podman machine: 6 CPUs, 10 GB RAM. After a reboot run `podman machine start`, then `bin/start-services.sh`.
- Docker Desktop is installed but not running. Keep it that way to avoid socket conflicts.
