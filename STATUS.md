# Status

_Last updated: 2026-10-26_

Milestone 1 is done. Milestone 2 is mostly done: the `orders` table flows from PostgreSQL into Iceberg and is tested.
The README rewrite and two open issues are listed under "Next session".

## The big picture in one paragraph

PostgreSQL runs the shop. It is fast at small operations ("show this customer's orders") but slow at big questions
("revenue per canton over two years"), because those read every row. So we copy the data into a **lakehouse**:
**Parquet** files (data stored column by column, ideal for big scans) on **S3-style storage** (SeaweedFS), organised
into proper tables by **Apache Iceberg**, and written and queried by **Apache Spark** (a parallel SQL engine). A small
**catalog** database remembers, for each table, which Iceberg metadata file is the current version.

```
PostgreSQL (shop data) --Spark reads--> Spark --writes Parquet--> SeaweedFS (S3)
                                          \--updates pointer--> iceberg_catalog (PostgreSQL)
```

## Milestone 1: done ✅

- `docker-compose.yml`: PostgreSQL 17.6, SeaweedFS 4.48 (S3 API on :8333, file browser on :8888), bucket setup job,
  Java 21 generator.
- Schema: 11 tables in `marketplace`, with CHECK constraints. Foreign keys and indexes are added after the bulk load.
- Deterministic Java 21 generator (same seed → byte-identical CSVs) with small, medium and large sizes.
- `make seed` loads ~100k orders in about 9 s, and integrity checks pass.

## Milestone 2: what was built this session

| Piece | File(s) | What it does, in plain words |
|---|---|---|
| Shop demo (Step A) | `sql/transactional/oltp_demo.sql`, `make oltp-demo` | Order history via an index, place an order (lock stock, reserve, VAT maths), ship, return, and three writes the DB refuses. Runs in one transaction and rolls back, so the data never changes. |
| Spark image | `lakehouse/spark/Dockerfile` | Spark 4.1.3 on Java 21, plus the Iceberg and PostgreSQL JDBC jars, downloaded at build time and checked against pinned SHA-256 sums. |
| Spark config | `lakehouse/spark/conf/spark-defaults.conf` | Defines a catalog named `iceberg`: a JDBC catalog in the `iceberg_catalog` DB, files in `s3://iceberg-warehouse/` via Iceberg's own S3 client. |
| Table definition | `lakehouse/iceberg/ddl/orders.sql` | Creates `iceberg.galaxberg.orders` once, with an explicit schema (`NOT NULL`, comments), monthly partitions on `order_ts`, and `order_id` declared as the key (Iceberg "identifier field"). |
| Ingestion (Step B) | `lakehouse/iceberg/ingest/orders.sql`, `make ingest` | **Incremental upsert**: reads only orders changed since the newest `updated_at` already in Iceberg (the "watermark"), then `MERGE` inserts new ones and updates changed ones. One atomic commit per run; a run with no changes commits nothing. |
| Inspection | `lakehouse/iceberg/inspect/orders.sql`, `make inspect` | Raw file tree in S3, the catalog's pointer row, and Iceberg's metadata tables (snapshots, manifests, partitions, files with min/max stats). |
| Tests | `tests/lakehouse/*.sql`, `make test-ingest`, `make test-incremental` | Iceberg must match PostgreSQL row for row. The incremental test changes 4 orders in PostgreSQL and checks that exactly 4 flow through and that a rerun is a no-op. |
| Rules for contributors | `AGENTS.md` (+ `CLAUDE.md` importing it) | Must be defensible in interviews and in front of Snowflake/Databricks; plain-language, educational writing. |

### Verified (actually run, M4 MacBook, Podman VM 6 CPUs / 10 GB)

- From a clean slate, `make reset up seed oltp-demo ingest test` succeeded in about 51 s.
  (That run used the earlier drop-and-recreate ingest. The MERGE version was then verified separately, as below.)
- First `make ingest`: 100,000 orders in 25 Parquet files (one per month, ~160 KB each, ~41 bytes/row with zstd).
  Total ~4 MB versus ~23 MB of CSV.
- Second `make ingest` without changes: "no changes: nothing to commit", and no new snapshot.
- `make test-incremental`: 3 updated + 1 inserted order were picked up (4 rows), the row-level comparison matched,
  and a rerun was a no-op. It then restores the seeded state.
- `make test-ingest` fails as it should when the copy is wrong (checked by deleting one row in Iceberg).
- Spark pushes the watermark filter into the SQL sent to PostgreSQL (`PushedFilters: updated_at >= ...` in EXPLAIN),
  so only changed rows are transferred.
- Black Friday 2025 query on Iceberg: 989 orders, the same as in PostgreSQL.
- The catalog DB holds exactly one row per table: a pointer to the current `metadata.json`.

### Not verified or known issues

1. **A failing check may go unnoticed.** During `make test-incremental` the third check in `orders_checks.sql`
   (24–25 monthly partitions) should have failed, because the new test order is dated 2026-10, making 26 partitions.
   It printed nothing and the test continued. In the normal state the same check passes. Suspicion: `spark-sql -f`
   does not return a non-zero exit code when the *last* statement fails. This must be fixed before trusting the tests.
   The partition-count check is also too tied to the seed date range and should be rewritten.
2. **Partition pruning is not proven.** The claim that the Black Friday query reads only the November 2025 file is
   plausible from the metadata, but I could not get Iceberg's scan report to log. Verify it with Spark UI metrics or
   a scan-metrics reporter.
3. The README has not been rewritten yet. A blog-style explanation for Java developers new to the domain was
   requested and is planned for the next session.
4. The comments in the new SQL files are still too technical in places and need a plain-language pass (see AGENTS.md).
5. `make seed SIZE=large`, Docker (instead of Podman) and the full clean-slate run with the MERGE ingest are untested.

## Decisions made (and why)

| Decision | Why |
|---|---|
| SeaweedFS instead of MinIO | MinIO no longer publishes pullable images. SeaweedFS is Apache-2.0, maintained and versioned. |
| Generator runs in a container | Reproducible Java 21 builds whatever JDK the host has. |
| CSV + `COPY` for seeding; FKs and indexes after load | The standard fast bulk-load technique. |
| Separate `iceberg_catalog` database | Makes visible that the catalog stores only pointers, not data. |
| **Spark 4.1.3 + Iceberg 1.12.0** | The newest Spark line Iceberg ships a runtime for (there is no Iceberg runtime for Spark 4.2 yet). Delta 4.4.1 has a Spark 4.1 build (`delta-spark_4.1_2.13`, compiled against Spark 4.1.0), so Milestone 5 can use the same Spark. |
| **Java 21, not 25** | Tested: Spark 4.1.3 on Java 25 fails at startup (`UnsupportedOperationException: getSubject is not supported`). Its Hadoop 3.4.2 uses an API that Java 23+ disabled. Apache publishes Spark images only for Java 17 and 21. |
| No app framework (no Spring) | The generator is a run-once CLI and transformations are SQL. A framework would add weight without benefit. A Spring Boot order service that keeps writing orders could later make incremental ingestion more vivid (optional). |
| Jars baked into the image, with pinned SHA-256 | No downloads at query time, works offline, and the supply chain is verifiable. |
| Iceberg's own `S3FileIO`, not Hadoop S3A | It's what Iceberg recommends, and S3A isn't needed. |
| **Declared DDL + incremental `MERGE`, never `DROP` + recreate** | Dropping a table makes it vanish for readers mid-load and destroys history, time travel and its identity for other engines. MERGE is atomic, idempotent and only moves changed rows. A clean demo slate comes from `make reset` or `make lakehouse-reset`, never from the pipeline. |
| Watermark on `updated_at` (10-minute overlap) instead of CDC | CDC (Debezium reading PostgreSQL's change log) is the production gold standard but needs Kafka, which the brief excludes. Limits are documented: hard deletes aren't seen (orders are never deleted here), and late commits are mitigated by the overlap. |
| Format version 2 | Read and written by every major engine today. v3 features (e.g. deletion vectors) can be discussed in Milestone 4/5. |
| Monthly partitions on `order_ts` (hidden partitioning) | Matches typical "by month" analytics. 25 small files is fine at this size; compaction comes in Milestone 4. |
| Skip empty MERGEs via `EXECUTE IMMEDIATE` | An empty MERGE still commits an empty snapshot. The `spark-sql` CLI can't run `BEGIN…IF…END` scripts because it splits on `;`. |
| Makefile uses bash with `pipefail` | A failing command inside a pipeline must fail the target. |

## Next session

1. Fix known issue 1 (spark-sql exit codes / silent failing check) and make the partition check robust.
2. Rewrite README.md as a blog-style walkthrough: every concept defined, every decision explained, with diagrams.
3. Plain-language pass over the SQL comments.
4. Run the full clean slate again with the MERGE ingest: `make reset up seed ingest test test-incremental`.
5. Verify partition pruning (known issue 2).
6. Then Milestone 3: ingest the remaining 10 tables (generalise the DDL + MERGE pattern) and write the analytical queries.

## Local environment notes

- Host Java: SDKMAN GraalVM CE 25. It isn't used by the project (everything runs in containers). Homebrew's OpenJDK 27
  is what `mvn` picks up by default.
- Podman machine: 6 CPUs, 10 GB RAM. After a reboot run `podman machine start`, then `make up`.
- Docker Desktop is installed but not running. Keep it that way to avoid socket conflicts.
