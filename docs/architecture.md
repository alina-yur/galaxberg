# Architecture in detail

The [README](../README.md#2-the-architecture) gives the big picture. This page goes one level deeper: which container
does what, where every byte lives, and what exactly happens during an ingest and a commit. Everything shown here was
observed on a real run (2026-10-28, medium dataset); file names will differ on your machine because they contain
random ids. Terms are defined in the [glossary](concepts.md).

## 1. Containers, ports and storage

```mermaid
flowchart TB
    subgraph host["Your machine"]
        bin["bin/*.sh<br/>(bash)"]
        seed["data/seed/*.csv<br/>(generated, git-ignored)"]
        browser["browser"]
    end

    subgraph compose["Podman / Docker Compose project 'galaxberg'"]
        gen["generator<br/><i>Java 21, run once</i>"]
        pg["postgres<br/>PostgreSQL 17.6<br/>:5432"]
        sw["seaweedfs<br/>SeaweedFS 4.48<br/>S3 API :8333 · filer UI :8888"]
        init["s3-init<br/><i>run once: create buckets</i>"]
        spark["spark<br/>Spark 4.1.3 + Iceberg 1.12.0<br/>Java 21 · UI :4040"]
    end

    pgvol[("volume pg-data<br/>databases galaxberg + iceberg_catalog")]
    s3vol[("volume s3-data<br/>buckets iceberg-warehouse, delta-warehouse")]

    bin -- "compose exec / run" --> pg
    bin -- "compose exec spark-sql" --> spark
    bin -- "compose run" --> gen
    gen -- writes --> seed
    seed -- "mounted read-only, COPY" --> pg
    init -- "weed shell" --> sw
    spark -- "JDBC :5432" --> pg
    spark -- "S3 :8333" --> sw
    pg --- pgvol
    sw --- s3vol
    browser -. ":8888 browse files" .-> sw
```

| Container | Lifetime | What runs in it | Defined in |
|---|---|---|---|
| `postgres` | long-running | The shop database `galaxberg` (schema `marketplace`) **and** the Iceberg catalog database `iceberg_catalog`, created on first start by [postgres/init/01-create-catalog-db.sh](../postgres/init/01-create-catalog-db.sh) with its own user. | [docker-compose.yml](../docker-compose.yml) |
| `seaweedfs` | long-running | One process with SeaweedFS's master, volume server, filer and S3 gateway. Plenty for a laptop. | same |
| `s3-init` | runs once per start | Creates the buckets `iceberg-warehouse` and `delta-warehouse` if they don't exist (idempotent). | [infra/seaweedfs/create-buckets.sh](../infra/seaweedfs/create-buckets.sh) |
| `generator` | runs once per seed | The Java data generator, writing CSVs to `data/seed/` on the host. | [app/java-data-generator](../app/java-data-generator) |
| `spark` | long-running, idle | Just `sleep infinity`. Every script call starts a fresh `spark-sql` process inside it: its own Spark application, with the UI on :4040 while it runs. | [lakehouse/spark](../lakehouse/spark) |

The repository's SQL folders are mounted read-only into the containers (`/galaxberg/...`), so editing a SQL file
takes effect on the next script run without rebuilding anything.

**Why the Spark container idles instead of running a server.** Each `spark-sql -f file.sql` is a complete,
self-contained job: start, run, exit, with exit code 0 or 1. That's the simplest model to reason about and to test.
A long-running Spark server (Spark Connect, Thrift server) would save the JVM start of each call (3.6 s measured for a trivial `SELECT 1`), at the cost of
one more moving part.

## 2. How Spark is configured to find Iceberg

All of it is in [lakehouse/spark/conf/spark-defaults.conf](../lakehouse/spark/conf/spark-defaults.conf). The key lines:

```properties
spark.sql.catalog.iceberg              org.apache.iceberg.spark.SparkCatalog   # a Spark catalog named "iceberg"
spark.sql.catalog.iceberg.type         jdbc                                    # ... backed by Iceberg's JDBC catalog
spark.sql.catalog.iceberg.uri          jdbc:postgresql://postgres:5432/iceberg_catalog
spark.sql.catalog.iceberg.warehouse    s3://iceberg-warehouse/                 # where new tables put their files
spark.sql.catalog.iceberg.io-impl      org.apache.iceberg.aws.s3.S3FileIO      # Iceberg's own S3 client
spark.sql.catalog.iceberg.s3.endpoint  http://seaweedfs:8333                   # SeaweedFS instead of AWS
```

So in `iceberg.galaxberg.orders`, Spark resolves `iceberg` to this catalog, which looks up `galaxberg.orders` in the
`iceberg_catalog` database and gets back the location of a metadata.json in S3. From there, everything is files.

The jars (Iceberg's Spark runtime, Iceberg's AWS bundle, the PostgreSQL JDBC driver) are downloaded once at image
build time and checked against pinned SHA-256 sums ([Dockerfile](../lakehouse/spark/Dockerfile)).

## 3. Where every byte lives

### The catalog: one row per table

```text
iceberg_catalog=# SELECT table_namespace, table_name, metadata_location FROM iceberg_tables;
 galaxberg | orders | s3://iceberg-warehouse/galaxberg/orders/metadata/00002-ecf854f8-….metadata.json
```

That's all the catalog knows. It holds no schema, no statistics and no data, only "which file is the current version".
(The `iceberg_tables` table also has `previous_metadata_location` and `iceberg_type`, TABLE or VIEW; a second
table, `iceberg_namespace_properties`, stores namespaces.)

### Object storage: the table's files

The real tree from `bin/inspect-iceberg.sh` (abbreviated):

```text
s3://iceberg-warehouse/galaxberg/orders/
├── data/                                          ← Parquet data files, grouped by partition
│   ├── order_ts_month=2023-12/00001-38-81f8…-00004.parquet     2 orders,     6 KB
│   ├── order_ts_month=2024-01/00003-40-81f8…-00002.parquet  3,558 orders,  160 KB
│   ├── …                                                     (one folder per month)
│   ├── order_ts_month=2025-11/00006-43-81f8…-00002.parquet  8,204 orders,  347 KB  ← Black Friday month
│   └── order_ts_month=2025-12/00001-38-81f8…-00002.parquet  7,126 orders,  291 KB
└── metadata/
    ├── 00000-7a11….metadata.json     ← version 0: CREATE TABLE (schema, partition spec, no snapshot)
    ├── 00001-4206….metadata.json     ← version 1: SET IDENTIFIER FIELDS order_id (still no data)
    ├── 00002-ecf8….metadata.json     ← version 2: the first MERGE → snapshot 3250339352243276107
    ├── snap-3250339352243276107-1-6c66….avro    ← manifest list of that snapshot
    └── 6c66…-m0.avro                            ← manifest: lists the 25 data files (15 KB)
```

Things worth noticing:

- **Every change writes a new metadata.json, but only data changes create a snapshot.** CREATE TABLE and SET
  IDENTIFIER FIELDS changed the table's definition (versions 0 and 1); the MERGE added data (version 2, the first
  snapshot). The snapshot's operation is recorded as `append`, because a MERGE into an empty table only adds files.
- **The folder names are for humans.** `order_ts_month=2024-01` looks like Hive-style partitioning, but Iceberg never
  lists folders to find data. The manifest records each file's partition value, and that is what queries use. You
  could rename the folder scheme (Iceberg supports custom layouts) and nothing would break.
- **2023-12 exists** because partitioning is in UTC: two orders placed just after midnight on 1 January 2024 in
  Zurich (UTC+1) are still in December in UTC.
- **Old metadata.json files are cleaned up** after 20 versions (`write.metadata.previous-versions-max`), and data
  files of old snapshots stay until snapshots are expired (Milestone 4).

### The layers, as a chain of references

```mermaid
flowchart LR
    row["catalog row<br/><i>mutable pointer</i>"] --> m2["00002….metadata.json<br/>current-snapshot-id = 3250…"]
    m2 --> sl["snap-3250….avro<br/><i>manifest list</i>"]
    sl --> mf["6c66…-m0.avro<br/><i>manifest: 25 entries,<br/>each with partition,<br/>row count, min/max per column</i>"]
    mf --> f1["2023-12/….parquet"]
    mf --> f2["2024-01/….parquet"]
    mf --> f3["… 2025-12/….parquet"]
    m2 -. "older versions, still readable" .-> m1["00001….metadata.json"]
    m1 -.-> m0["00000….metadata.json"]
```

Only the leftmost box is ever modified. Everything to its right is written once and never changed, much like an
immutable persistent data structure in Java: a new version shares the unchanged parts with the old one and adds
new nodes for what changed.

## 4. One ingest run, step by step

First the overall shape: the script turns the table list ([bin/lib/tables.sh](../bin/lib/tables.sh)) into one SQL
script and runs it in a single Spark session, table by table in dependency order:

```mermaid
flowchart LR
    list["bin/lib/tables.sh<br/>table · strategy · key · split column"] --> render["bin/ingest-to-iceberg.sh<br/>fills in the ${…} placeholders<br/>(render_sql)"]
    ddl["ddl/TABLE.sql"] --> render
    tpl["ingest/watermark_upsert.sql<br/>ingest/order_items.sql<br/>ingest/full_compare.sql"] --> render
    render -- "one SQL stream on stdin" --> spark["spark-sql -f /dev/stdin<br/><i>one JVM, stops at the first error</i>"]
    spark --> t1["cantons … customers<br/>full-compare"] --> t2["orders<br/>watermark"] --> t3["order_items<br/>child-of-orders"] --> t4["payments · returns · inventory<br/>watermark"]
```

Then, zoomed in on one table with the watermark strategy, process by process (SQL in
[lakehouse/iceberg/ingest/watermark_upsert.sql](../lakehouse/iceberg/ingest/watermark_upsert.sql), shown for orders):

```mermaid
sequenceDiagram
    autonumber
    participant B as bin/ingest-to-iceberg.sh
    participant PG as postgres
    participant SP as spark-sql (in spark container)
    participant CAT as iceberg_catalog
    participant S3 as seaweedfs (S3)

    B->>PG: psql: SELECT max(order_id) (upper bound for parallel reads)
    B->>SP: one SQL stream: DDL + filled-in template for each table
    SP->>CAT: table exists? (CREATE TABLE IF NOT EXISTS → no-op after the first run)
    SP->>CAT: current metadata.json of galaxberg.orders
    SP->>S3: read metadata, manifests; compute watermark = max(updated_at) − 10 min
    par 4 parallel JDBC range reads on order_id
        SP->>PG: SELECT … WHERE updated_at >= watermark AND order_id < …
    end
    SP->>SP: drop rows Iceberg already has (anti-join), cache the batch
    alt batch is empty
        SP-->>B: "orders: no changes, nothing to commit"
    else batch has rows
        SP->>S3: MERGE: write new Parquet files (copy-on-write) + manifest + manifest list + metadata.json
        SP->>CAT: UPDATE … SET metadata_location = new WHERE metadata_location = old
        SP-->>B: orders  watermark  <changed_rows>
    end
```

- **Parallel reads.** Spark splits the PostgreSQL read into 4 range queries on `order_id`, one per task, which run at
  the same time. The bounds only decide the stride; rows outside them still land in the first or last range.
- **Filter pushdown.** The watermark filter is part of the SQL that PostgreSQL receives (Spark's plan shows
  `PushedFilters: updated_at >= …`), so unchanged rows never leave the database.
- **Anti-join.** "Keep the rows from the batch that have *no* matching row in Iceberg with the same or newer
  `updated_at`." It removes the rows re-read because of the 10-minute overlap, so a run without real changes ends
  with an empty batch and commits nothing.
- **Copy-on-write.** When a MERGE updates an order, Iceberg rewrites the whole data file containing it (for an
  incremental run that's typically only the latest month's file) and the new snapshot references the new file
  instead of the old one. The old file stays for older snapshots until they're expired.

## 5. The commit, precisely

The JDBC catalog's commit is this statement (copied from `JdbcUtil` in the Iceberg 1.12.0 jar):

```sql
UPDATE iceberg_tables
SET metadata_location = ?, previous_metadata_location = ?
WHERE catalog_name = ? AND table_namespace = ? AND table_name = ?
  AND metadata_location = ?      -- the version this writer started from
```

If it updates one row, the commit succeeded. If it updates zero rows, another writer committed first: Iceberg
re-reads the new current version, checks whether the two changes conflict (for example, both rewrote the same data
file), and either retries on top of it or fails. This is optimistic concurrency, the same pattern as
`AtomicReference.compareAndSet` in a retry loop, and it needs nothing from S3 except "write a file" and "read a file".

The **catalog is therefore the one component that guarantees atomicity**. That's why lakehouse catalogs matter so
much in practice (REST catalogs like Apache Polaris, Snowflake Open Catalog, Databricks Unity Catalog, AWS Glue):
they are where commits are serialised, and increasingly where access control lives.

## 6. Scripts and the files they use

```mermaid
flowchart LR
    subgraph scripts["bin/"]
        s1[start-services.sh]
        s2[seed-postgres.sh]
        s3[run-oltp-demo.sh]
        s4[ingest-to-iceberg.sh]
        s5[inspect-iceberg.sh]
        s6[run-tests.sh]
        s7[test-incremental-ingest.sh]
        s8[run-analytics.sh]
    end
    s1 --> dc[docker-compose.yml]
    s2 --> gen[app/java-data-generator]
    s2 --> sch[postgres/schema/*.sql<br/>postgres/seed/*.sql]
    s3 --> oltp[sql/transactional/oltp_demo.sql]
    s4 --> tl[bin/lib/tables.sh]
    s4 --> ddl[lakehouse/iceberg/ddl/*.sql]
    s4 --> ing[lakehouse/iceberg/ingest/*.sql]
    s8 --> an[sql/analytics/*.sql]
    s5 --> insp[lakehouse/iceberg/inspect/orders.sql]
    s6 --> t1[tests/postgres/seed_checks.sql]
    s6 --> t2[tests/lakehouse/table_matches_postgres.sql<br/>orders_partitions.sql<br/>analytics_checks.sql]
    s6 --> t3[tests/lakehouse/pruning_query.sql]
    s7 --> t4[tests/lakehouse/incremental_changes.sql]
    s7 --> s4
    s7 --> s6
```

All scripts source [bin/lib/common.sh](../bin/lib/common.sh): settings (`CONTAINER`, `SIZE`, `SEED`), `set -euo
pipefail`, and helpers that print each command before running it.

## 7. What changes in later milestones

- **Milestone 4:** time travel, schema and partition evolution, merge-on-read with delete files, compaction and
  snapshot expiry, all observable with the same inspection queries.
- **Milestone 5:** Delta Lake tables in the `delta-warehouse` bucket, written by the same Spark, for a side-by-side
  comparison. Delta keeps its commit log as files in the table folder (`_delta_log/`), so the "where is the atomic
  pointer?" question gets a different answer there, which is one of the most instructive differences between the two
  formats.
