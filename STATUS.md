# Status

_Last updated: 2026-10-28_

Milestones 1, 2 and 3 are done. All 11 shop tables flow incrementally from PostgreSQL into Iceberg (three
strategies), the brief's seven business questions are answered in Spark SQL, and the tests compare every table row
by row and check the analytics for consistency. Next is Milestone 4: Iceberg's features.

The full explanation is in [README.md](README.md) (walkthrough, results, decision log),
[docs/architecture.md](docs/architecture.md) and [docs/concepts.md](docs/concepts.md) (glossary). This file tracks
progress, what was verified and how, and what is still open.

## Milestone 1: done ✅

Compose infrastructure (PostgreSQL 17.6, SeaweedFS 4.48, bucket setup), 11-table shop schema with constraints,
deterministic Java 21 generator (small/medium/large), bulk load with foreign keys and indexes after the load.

## Milestone 2: done ✅

Spark 4.1.3 / Java 21 image with checksummed Iceberg 1.12.0 jars; JDBC catalog; `S3FileIO` on SeaweedFS;
`orders` with declared DDL and monthly hidden partitioning; incremental watermark + `MERGE`; OLTP demo; inspection
queries; bash scripts in `bin/` (Make removed after it hid a failing test); partition-pruning test.
Details of that work are in git history (commit a7daf8b).

## Milestone 3: done ✅

Committed as c1c0fb5 and pushed to GitHub (`alina-yur/galaxberg`, private) on 2026-10-28.

| Piece | File(s) | What it does |
|---|---|---|
| DDL for 10 more tables | `lakehouse/iceberg/ddl/*.sql` | Explicit schemas in PostgreSQL's column order, comments, identifier fields (composite for inventory). Only `orders` is partitioned. |
| Three ingestion strategies | `lakehouse/iceberg/ingest/{watermark_upsert,order_items,full_compare}.sql` | Watermark on `updated_at` (orders, payments, returns, inventory); order lines via their order's `order_ts`; full comparison with deletes for small tables without `updated_at`. |
| Table list | `bin/lib/tables.sh` | One place that says which table uses which strategy; read by ingest, tests and reset. |
| One-session ingest | `bin/ingest-to-iceberg.sh`, `render_sql` in `bin/lib/common.sh` | Fills in the templates per table and streams one SQL script to `spark-sql`; fails on an unfilled placeholder. |
| Analytics | `sql/analytics/00..07_*.sql`, `bin/run-analytics.sh` | Shared `sales_lines` view (net revenue excl. VAT, cancelled excluded) and one file per question. |
| "Why analytical" | `sql/analytics/why_analytical_{postgres,spark}.sql` | `EXPLAIN ANALYZE` in PostgreSQL for an OLTP query vs. an analytical one; Spark's plan showing column pruning. |
| Tests | `tests/lakehouse/table_matches_postgres.sql`, `orders_partitions.sql`, `analytics_checks.sql`, `incremental_changes.sql` | All 11 tables row by row; analytics invariants; incremental test across 7 tables including a delete. |

### Verified (actually run, M4 MacBook, Podman VM 6 CPUs / 10 GB, 2026-10-28)

- **First load of the 10 new tables** (orders already present): 34 s, one Spark session. Row counts equal PostgreSQL:
  cantons 26, warehouses 3, categories 28, sellers 80, products 2,000, customers 10,000, orders 100,000,
  order_items 176,712, payments 103,049, returns 12,382, inventory 3,269.
- **Rerun without changes:** all 11 tables report 0 changed rows and commit nothing; the metadata history doesn't grow
  either (re-running `SET IDENTIFIER FIELDS` with the same fields writes no new metadata.json).
- **Incremental test across 7 tables:** exactly orders 4, order_items 1, payments 2, returns 1, inventory 1, products 1,
  customers 2 (of which 1 delete), all others 0. Afterwards all 11 tables match PostgreSQL row for row (customers
  9,999), and a rerun is a no-op for all 11.
- **`iceberg` test group:** all 11 tables equal PostgreSQL row by row (`EXCEPT ALL` both ways).
- **`analytics` test group:** 172,459 sales lines (one per line of a non-cancelled order); net revenue
  69,082,045.96 CHF identical in Iceberg and in PostgreSQL; all breakdowns add up; Black Friday ≥ 4.4× a median
  November day in both years.
- **Negative tests:** letting cancelled orders into `sales_lines` fails `analytics` (176,712 vs. 172,459 rows).
  (Earlier ones still apply: deleting an Iceberg row fails `iceberg`, a non-partition filter fails `pruning`,
  removing pipefail fails `harness`.)
- **Query plans** (medium dataset, data in PostgreSQL's cache): "my last 5 orders" = Index Scan, 7 pages;
  "revenue per canton" = Seq Scans over all orders and order lines, 4,398 pages (~34 MB). Spark reads 3 of 19
  columns of orders and 3 of 11 of order_items.
- All analytics run in 18 s. Results are in the README (section 7).
- Building blocks tested before use: `EXECUTE IMMEDIATE` can create a JDBC view with a computed query; MERGE with an
  extra `_deleted` source column and `UPDATE SET *` works; `spark-sql -f /dev/stdin` works and stops at the first
  failing statement (exit 1).
- **Final clean-slate run** (`/bin/bash` 3.2): reset-everything, start-services, seed-postgres, run-oltp-demo,
  ingest-to-iceberg, run-analytics, run-tests (all 6 groups), test-incremental-ingest: all green, 198 s in total.

### Bugs found and fixed while building

- `podman compose exec -T` inside a `while read` loop swallowed the loop's input (the remaining table list). Fixed
  with `</dev/null`.
- A `[ … ] && echo` as the last command of a loop inside `$(…)` returned 1 and made `set -e` exit silently. Replaced
  with `if`.
- Q5b: Spark can't resolve an aggregate in `ORDER BY` when the `SELECT` has a window function; added an explicit
  sort column.

### Not verified or known issues

1. `SIZE=large` and Docker (instead of Podman) are untested. With the large dataset the full-compare tables are
   100,000 customers and 10,000 products, which should still be fine, but it has not been run.
2. The Mermaid diagrams were written for GitHub's renderer and not yet looked at rendered.
3. Parquet file sizes vary slightly between runs (43.5 vs. ~41 bytes/order); not investigated.
4. A harmless warning remains in `run-analytics.sh` output (`Can't translate true to source filter`, from the
   `VALUES` table in Q7).
5. Cross-table consistency: tables commit one after another, so a reader during an ingest can see a new order before
   its lines. Documented, not solved (no multi-table commits in the JDBC catalog).

## Next session: Milestone 4 (Iceberg features)

Each as a reproducible scenario with commands, expected results and explanations (brief, Step D):
1. Snapshots and time travel: change orders, inspect history, query earlier snapshots.
2. Schema evolution: add `loyalty_tier` to customers without rewriting data.
   **Decision needed first:** the full-compare ingest compares `SELECT *` on both sides, so an Iceberg-only column
   breaks it (and the row-by-row test). Options: (a) compare an explicit column list taken from PostgreSQL, so Iceberg
   may have extra columns; (b) add `loyalty_tier` in PostgreSQL too, as an application change that then flows
   through; (c) run the scenario on a copy of the table. Leaning towards (b) + (a): realistic, and it makes the
   pipeline tolerant of schema drift.
3. Partition evolution: e.g. months → days for recent orders.
4. Updates and deletes: copy-on-write vs. merge-on-read, with the delete files visible.
5. Metadata inspection (extend `bin/inspect-iceberg.sh`), compaction and snapshot expiry.

## Local environment notes

- Host Java: SDKMAN GraalVM CE 25. It isn't used by the project (everything runs in containers). Homebrew's OpenJDK 27
  is what `mvn` picks up by default.
- Podman machine: 6 CPUs, 10 GB RAM. After a reboot run `podman machine start`, then `bin/start-services.sh`.
- Docker Desktop is installed but not running. Keep it that way to avoid socket conflicts.
- In this shell, `grep` is aliased to `ugrep`; scripts use plain `grep` inside bash and are unaffected.
