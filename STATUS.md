# Status

_Last updated: 2026-10-26_

## Milestone 1: done ✅

### What was built

- **`docker-compose.yml`**: PostgreSQL 17.6 and SeaweedFS 4.48 (S3 gateway on :8333, filer UI on :8888), both with
  healthchecks. Also a one-shot `s3-init` job that creates `iceberg-warehouse` and `delta-warehouse`, and a
  `generator` tool service (profile `tools`).
- **PostgreSQL init**: creates a separate `iceberg_catalog` database and `iceberg` role for the Milestone 2 JDBC catalog.
- **Schema** (`postgres/schema/`): 11 tables in the `marketplace` schema, with CHECK constraints for money,
  totals, timelines, VAT rates and statuses. Foreign keys and indexes are added after the bulk load.
- **Java 21 generator** (`app/java-data-generator/`): deterministic, with no runtime dependencies. Money is
  handled in integer Rappen and floating-point maths uses `StrictMath`. Generates small, medium and large presets.
- **Seeding**: `make seed` builds the generator image, writes CSVs to `data/seed/`, recreates the schema, COPY-loads
  the data, adds FKs and indexes, runs ANALYZE, and runs the integrity checks.
- **Makefile**: `up`, `down`, `reset`, `ps`, `logs`, `generate`, `schema`, `load`, `seed`, `psql`, `test`,
  `test-generator`, `test-seed`. Uses Podman by default; pass `CONTAINER=docker` to use Docker.

### Verified (actually run on an M4 MacBook, macOS 26.2, Podman VM with 6 CPUs and ~10 GB)

- `make up`: both services healthy. Bucket creation is idempotent (rerunning reports "bucket exists").
- `make seed` (medium): 100,000 orders, 176,712 items, 103,049 payments, 12,382 returns and 3,269 inventory rows.
  Generation takes about 1 s and the full re-seed about 9 s. Re-running gives the same counts.
- `make test-seed`: all integrity checks pass. They cover subtotals, payment totals, sign-up before first order,
  return consistency, Black Friday above 3× the median day, and identity sequences being advanced.
- `make test-generator`: JUnit tests pass in the Java 21 container. They cover determinism, seed sensitivity,
  order and item consistency, VAT maths and Black Friday dates.
- Determinism across JVMs: the JDK 25 host build and the JDK 21 container produce byte-identical CSVs.
- Sanity-checked patterns in SQL:
  - Busiest days: Black Friday 2025 (989 orders) and Black Friday 2024 (874), then Cyber Monday.
  - Revenue by language region: de 53.1M, fr 19.0M, it 3.0M CHF.
  - Return rates: running shoes 20.7 %, sofas 17 %, supplements 1.8 %.
  - Ski share: 5.0 % in alpine cantons vs 2.4 % elsewhere.
  - Customers: 2,831 never ordered, 1,277 ordered once, 1,523 ordered more than 20 times.

### Not yet verified or known gaps

- `make seed SIZE=large` (2M orders) has **not been run yet**. Expect several hundred MB of CSV and a load of a few minutes.
- `make oltp-demo` (Step A transactional examples: create order, reserve stock, process return, order history
  with EXPLAIN) is **not written yet**. The target is a stub. It should be done at the start of Milestone 2 or
  as a short follow-up.
- Docker (`CONTAINER=docker`) is untested. Only Podman 5 with the `docker-compose` provider has been run.
- The S3 endpoint has only been checked for liveness, not with a signed request. Milestone 2 (Spark S3FileIO) will exercise it.
- No `docs/` yet (architecture, concepts, glossary, data model, demo script). Those are planned for Milestone 6,
  with per-demo docs written alongside each milestone.

## Decisions made

| Decision | Why |
|---|---|
| SeaweedFS instead of MinIO | MinIO no longer publishes pullable images (even `latest` is denied). SeaweedFS is maintained, Apache-2.0 and has versioned images. |
| Generator runs in a container | Reproducible Java 21 builds regardless of the host JDK. The local machine has GraalVM 25 (SDKMAN) and Homebrew OpenJDK 27. |
| CSV + `COPY` for seeding | Fast and transparent, and the same CSVs can be reused for the Phase 2 comparison. |
| FKs and indexes after the bulk load | The standard bulk-load technique, and the indexes show what OLTP is optimised for. |
| Separate `iceberg_catalog` database | Makes the catalog's role visible: it stores only pointers to metadata files, not data. |
| `updated_at` on mutable tables | Enables incremental (watermark-based) ingestion demos later. |

## Next steps (Milestone 2)

1. Write `sql/transactional/oltp_demo.sql` and re-enable `make oltp-demo` (Step A).
2. Choose and verify Spark, Iceberg and Delta versions. The candidate is Spark 3.5.x with Iceberg 1.10.x and
   Delta 3.3.x (the well-trodden combination), or Spark 4.0 with Iceberg 1.10 and Delta 4.0. Check that the
   versions are compatible and that the images can be pulled before pinning them.
3. Add a `spark` service: the Iceberg runtime and AWS bundle jars, the PostgreSQL JDBC driver, a JDBC catalog
   pointing at `iceberg_catalog`, and S3FileIO pointing at `http://seaweedfs:8333` with path-style access.
4. Ingest `marketplace.orders` into `galaxberg.orders`, query it, and inspect the Parquet and metadata files in SeaweedFS.
5. `make ingest` (one table) plus a smoke test.

## Local environment notes

- Host Java: SDKMAN GraalVM CE 25 (`~/.sdkman/candidates/java/current`). Homebrew's OpenJDK 27 is what `mvn`
  picks up by default, so set `JAVA_HOME` when building on the host.
- Podman machine: 6 CPUs, 10 GB RAM. Docker Desktop is installed but not running. Keep it that way to avoid
  socket conflicts.
