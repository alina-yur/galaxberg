# Galaxberg: build a lakehouse, understand every layer

Galaxberg is a fictional Swiss online shop (think Galaxus or Amazon, but in CHF and four languages). This repository
uses it to show, step by step, how a modern **data lakehouse** works, written for **Java developers who have never
done data engineering**.

You start with a normal application database, PostgreSQL, and end with the same data in **Apache Iceberg** tables:
open-format files in S3-style storage that Spark (and Snowflake, Databricks, AWS Athena, Trino, ...) can query.
Along the way every layer is opened up and inspected, every term is defined, and every design decision has a written
reason. Everything runs on a laptop in containers. No cloud account is needed.

> **Status:** Milestones 1–3 are done: the shop database, all 11 tables flowing incrementally into Iceberg, and the
> business questions answered in SQL, all with tests. Next: Iceberg's features (time travel, schema and partition
> evolution, compaction). Details in [STATUS.md](STATUS.md).
> New words are explained where they first appear, and all of them are collected in the [glossary](docs/concepts.md).

**Contents:**
[Quick start](#quick-start) ·
[Why a lakehouse?](#1-the-problem-why-not-just-query-postgresql) ·
[Architecture](#2-the-architecture) ·
[Step A: the shop database](#3-step-a-the-shop-database) ·
[Step B: into Iceberg](#4-step-b-copying-the-shop-into-iceberg) ·
[Inside an Iceberg table](#5-inside-an-iceberg-table) ·
[How a commit works](#6-how-a-commit-works) ·
[Step C: analytics](#7-step-c-asking-the-business-questions) ·
[How we know it's correct](#8-how-we-know-its-correct) ·
[Scripts](#scripts) ·
[Dataset](#the-dataset) ·
[Versions](#pinned-versions) ·
[Decision log](#decision-log) ·
[Roadmap](#roadmap)

---

## Quick start

**You need:** [Podman](https://podman.io) with a Compose provider (or Docker Desktop), and bash, which macOS and Linux
already have. You do **not** need Java, Spark or PostgreSQL on your machine: everything runs in containers.
Resources: the Podman VM below uses 6 CPUs and 10 GB RAM; about 5 GB of disk for images and data.

```bash
# one-time Podman setup on macOS
brew install podman docker-compose
podman machine init --cpus 6 --memory 10240 --disk-size 60
podman machine start

bin/start-services.sh          # PostgreSQL, S3 storage and Spark, healthchecked (first run builds images)
bin/seed-postgres.sh           # generate the shop's data and load it into PostgreSQL (~10 s)
bin/run-oltp-demo.sh           # Step A: everyday shop operations in PostgreSQL (rolled back)
bin/ingest-to-iceberg.sh       # Step B: copy all 11 tables into Iceberg (rerun it: nothing changes)
bin/run-analytics.sh           # Step C: the business questions, answered on Iceberg
bin/inspect-iceberg.sh         # look inside the Iceberg table, layer by layer
bin/run-tests.sh               # all tests: PostgreSQL integrity, Iceberg equals PostgreSQL, ...
bin/stop-services.sh           # stop (data kept)   |   bin/reset-everything.sh  deletes everything
```

Docker instead of Podman: prefix any script with `CONTAINER=docker`. Other dataset sizes:
`SIZE=small bin/seed-postgres.sh` (10k orders) or `SIZE=large` (2M orders). All scripts are listed under
[Scripts](#scripts).

---

## 1. The problem: why not just query PostgreSQL?

PostgreSQL runs the shop. It is excellent at **OLTP** (*online transaction processing*): many small operations, each
touching a few rows. "Show customer 4711's orders" uses an **index** (a sorted lookup structure, like a
`TreeMap<customerId, rowLocation>`) and finishes in milliseconds.

The business also asks **OLAP** (*online analytical processing*) questions: "revenue per canton per month over two
years", "which products are returned most in Romandie?". These read *most rows* but only *a few columns*. For them,
PostgreSQL's strengths turn into weaknesses:

| | OLTP database (PostgreSQL) | Analytical storage (Parquet + Iceberg) |
|---|---|---|
| Storage layout | **Row by row**: all 19 fields of an order together | **Column by column**: all `total_chf` values together |
| Good at | "Give me order 42", "place an order" | "Sum `total_chf` per month over 2 years" |
| Java picture | `Order[]`, an array of objects | one `BigDecimal[]` per field, compressed |
| Scaling | one server, sized for the shop's traffic | storage and compute scale separately |
| Cost of a big query | competes with customers checking out | runs elsewhere, on cheap object storage |

The standard answer is to **copy the data** into storage built for analytics, and run the big questions there.
That copy is what this project builds.

**Why not a classic data warehouse?** A warehouse (Snowflake, Redshift, BigQuery, ...) solves the same problem,
but stores data in its own internal format: only that engine can read it. A **data lake** (plain files in object
storage) is open and cheap but has no transactions: a reader can see a half-written load, and nobody knows exactly
which files form "the table". A **lakehouse** combines both: open files in cheap storage, plus a **table format**
(Iceberg) that adds transactions, versions and schemas on top. Any engine that speaks Iceberg can read the same
table, and Snowflake, Databricks and AWS all can today.

---

## 2. The architecture

```mermaid
flowchart LR
    subgraph app["Application side (OLTP)"]
        gen["Java 21 data generator<br/><i>deterministic CSVs</i>"]
        pg[("PostgreSQL 17<br/>database <b>galaxberg</b><br/>schema marketplace")]
        gen -- "CSV + COPY (bulk load)" --> pg
    end

    subgraph lake["Lakehouse side (analytics)"]
        spark["Apache Spark 4.1<br/>+ Iceberg 1.12<br/><i>runs the SQL</i>"]
        s3[("SeaweedFS (S3 API)<br/>bucket iceberg-warehouse<br/><i>Parquet data + Iceberg metadata files</i>")]
        cat[("PostgreSQL<br/>database <b>iceberg_catalog</b><br/><i>one pointer row per table</i>")]
    end

    pg -- "1 · JDBC read:<br/>only changed rows" --> spark
    spark -- "2 · write new files" --> s3
    spark -- "3 · commit:<br/>swap the pointer" --> cat
    you(["you: bin/*.sh,<br/>spark-sql, psql"]) -.-> spark
    you -.-> pg
```

Each box is a container started by `bin/start-services.sh` (defined in [docker-compose.yml](docker-compose.yml)):

| Component | What it is | Java analogy | Why this one |
|---|---|---|---|
| **PostgreSQL** (`galaxberg` DB) | The shop's transactional database: 11 tables, constraints, indexes. | Your application's database. | The most common open-source OLTP database. |
| **Java data generator** | Generates a realistic, *deterministic* shop history (same seed, byte-identical data). | A run-once CLI (`main` method). | Reproducible demos; Java is the audience's language. |
| **SeaweedFS** | Local **object storage** with the Amazon **S3** API: files ("objects") addressed by key, e.g. `s3://bucket/path/file`. | A remote `Map<String, byte[]>`; no in-place edits, no renames. | Apache-2.0, maintained, versioned images ([why not MinIO](#decision-log)). |
| **Apache Spark** | A distributed SQL engine. Here one JVM (`local[*]`); the same SQL runs unchanged on a cluster. | A parallel `Stream` pipeline that can span many machines. | The reference engine for Iceberg and Delta. |
| **Apache Iceberg** | A *table format*: a spec plus a library (a jar inside Spark) that turns files in S3 into a table with transactions and versions. | The JPA of files: a spec with an implementation, many engines implement it. | Open, multi-vendor, the format Snowflake, AWS and Databricks all read. |
| **Iceberg catalog** (`iceberg_catalog` DB) | Maps a table name to the location of its current metadata file. Iceberg's *JDBC catalog* keeps one row per table. | A JNDI registry: look up a name, get a reference. | Simplest catalog that needs nothing new; it is a separate database to make visible that it holds only pointers, never data. |

A more detailed view, with containers, ports, volumes and the exact file layout in S3, is in
[docs/architecture.md](docs/architecture.md).

---

## 3. Step A: the shop database

`bin/seed-postgres.sh` generates two years of shop history (2024–2025, 100,000 orders by default) and bulk-loads it.
`bin/run-oltp-demo.sh` then shows what PostgreSQL is good at, with commented SQL in
[sql/transactional/oltp_demo.sql](sql/transactional/oltp_demo.sql):

- a customer's order history, answered through an index;
- **placing an order** inside a **transaction** (changes that succeed or fail together): check and lock the stock,
  reserve it, record the order, its lines with Swiss VAT, and the payment;
- shipping it (capture the payment, take the stock off the shelf) and processing a return with a refund;
- three writes the database **refuses** because of its **constraints**: reserving more units than are on the shelf,
  an order total that doesn't add up, and an order line for a product that doesn't exist. Constraints are like
  validation in a constructor that nobody can bypass.

All of it runs in one transaction that is rolled back at the end, so the seeded data never changes.

How the load itself is done is a small lesson in bulk loading: PostgreSQL's `COPY` streams the CSVs in, and the
foreign keys and indexes are created *after* the load, because checking and indexing 100,000 rows once is much
faster than doing it row by row. ([postgres/](postgres/))

---

## 4. Step B: copying the shop into Iceberg

`bin/ingest-to-iceberg.sh` copies all 11 shop tables from PostgreSQL (`marketplace.<table>`) into Iceberg tables
`iceberg.galaxberg.<table>`. Read the name as *catalog* `iceberg` . *namespace* `galaxberg` (a folder for tables,
like a Java package) . *table*.

For each table, two kinds of SQL file run in Spark:

1. A **DDL** file in [lakehouse/iceberg/ddl/](lakehouse/iceberg/ddl/) creates the table **once**, with an explicit
   schema: `NOT NULL` columns, comments, partitioning, and the primary key declared as Iceberg *identifier fields*.
   *DDL* (data definition language) is SQL that defines structure, like `CREATE TABLE`.
2. An **ingest** file in [lakehouse/iceberg/ingest/](lakehouse/iceberg/ingest/) copies **only what changed** since
   the last run and merges it in, using one of three strategies (below).

All of this runs in **one Spark session**: the script fills in the SQL templates per table and streams them to
`spark-sql`, which stops at the first error. Starting Spark once per file instead would add 22 JVM start-ups of
about 3.6 s each (measured).

### Three ways to find "what changed"

Copying every table in full on every run would work, but it wastes time and grows with the data. How to copy only
the changes depends on what the source table offers, so each table gets the cheapest strategy that is still correct.
The list lives in one place, [bin/lib/tables.sh](bin/lib/tables.sh):

| Strategy | Tables | How it finds changes | Sees deletes? |
|---|---|---|---|
| **watermark** | orders, payments, returns, inventory | Rows whose `updated_at` is newer than the newest one already in Iceberg | No |
| **child-of-orders** | order_items | Lines of orders placed since the newest order whose lines are in Iceberg (lines never change and are written with their order) | No |
| **full-compare** | cantons, warehouses, categories, sellers, products, customers | Reads the whole (small) table and compares it with Iceberg | **Yes** |

**1. Watermark** ([watermark_upsert.sql](lakehouse/iceberg/ingest/watermark_upsert.sql)) remembers how far it got:

```mermaid
sequenceDiagram
    autonumber
    participant J as ingest-to-iceberg.sh (Spark)
    participant I as Iceberg table, e.g. orders
    participant P as PostgreSQL orders

    J->>I: SELECT max(updated_at): the watermark (minus 10 min overlap)
    J->>P: SELECT ... WHERE updated_at >= watermark
    Note over J,P: Spark puts the WHERE into the SQL it sends ("pushdown"),<br/>so only changed rows cross the network
    P-->>J: changed rows only (all rows on the first run)
    J->>J: drop rows Iceberg already has in this version
    alt nothing changed
        J-->>J: print "orders: no changes, nothing to commit"
    else some rows changed
        J->>I: MERGE INTO orders USING batch ON order_id<br/>update matched rows, insert new ones
        Note over I: ONE atomic commit = one new snapshot
    end
```

- The **watermark** (or high-water mark) is the newest `updated_at` already in Iceberg, like a resume token. The
  application sets `updated_at` on every change, so "rows newer than the watermark" are exactly the new and changed
  rows. The 10-minute overlap re-reads a few recent rows to cover transactions that committed late.
- **`MERGE`** is an **upsert** (update if the key exists, insert if not) in one statement, and in Iceberg one
  atomic commit: a reader sees the table before or after the merge, never half of it.

**2. Child of orders** ([order_items.sql](lakehouse/iceberg/ingest/order_items.sql)). `order_items` has no
`updated_at`, but order lines never change after the order is placed and are inserted in the same transaction as
their order. So the new lines are the lines of new orders. The job takes the `order_ts` of the newest order whose
lines are already in Iceberg as its watermark, and lets PostgreSQL do the join (`... JOIN orders ... WHERE order_ts >=
...`), so only new lines are sent. The watermark is derived from `order_items` itself rather than from `orders`, so a
run that fails between the two tables can't skip lines.

**3. Full comparison** ([full_compare.sql](lakehouse/iceberg/ingest/full_compare.sql)). Reference tables and
customers have no `updated_at` at all. They are small, so the job reads them completely and compares with Iceberg:
`SELECT * FROM postgres EXCEPT SELECT * FROM iceberg` gives the new and changed rows, and keys that Iceberg has but
PostgreSQL doesn't are deletes. One `MERGE` applies all three:

```sql
MERGE INTO iceberg.galaxberg.customers t USING customers_batch s ON t.customer_id = s.customer_id
WHEN MATCHED AND s._deleted THEN DELETE
WHEN MATCHED THEN UPDATE SET *
WHEN NOT MATCHED AND NOT s._deleted THEN INSERT *
```

This is the only strategy that sees deletes; its cost is a full read on every run, which is fine for 10,000
customers and would not be for 10 million.

**Common to all three:** the first run is simply a `MERGE` into an empty table, i.e. a full load, with no separate
code path. Each changed table gets **one atomic commit**; a table without changes gets **no commit** at all (an empty
`MERGE` would still create an empty snapshot, so it is skipped). So the job is **idempotent** (running it twice has
the same effect as once), which a test checks for all 11 tables.

Note that each table commits separately. A reader could, for a moment, see a new order whose lines haven't arrived
yet. Iceberg commits are per table; the JDBC catalog has no multi-table transactions. (The Iceberg REST catalog
protocol defines a multi-table commit, which some catalogs implement.) For analytics on data that is minutes old,
this is the usual trade-off.

**The honest limits, and what production would do.** The watermark strategies can't see rows that are *deleted* in
PostgreSQL (Galaxberg never deletes orders, payments or returns: cancelling or refunding is a status change), and
they rely on `updated_at` being maintained. The production-grade approach is **CDC** (*change data capture*): a tool
like Debezium reads PostgreSQL's own change log (the *write-ahead log*) and sees every insert, update and delete,
for every table, with no full reads. It needs Kafka, which this project deliberately leaves out. See the
[decision log](#decision-log).

**Why not just `DROP TABLE` and recreate it each time?** It's a common shortcut in demos, and it's wrong: while the
table is dropped, readers get errors; the table's history (and time travel, Milestone 4) is destroyed; and other
engines that registered the table lose it. A clean slate for demos comes from `bin/reset-iceberg.sh`, which is never
part of the pipeline.

### Partitioning, and why it's "hidden"

The table is **partitioned** by month of `order_ts`: data files are grouped by month, so a query about November 2025
can skip the files of all other months (*partition pruning*). In older systems (Hive) you had to add an extra
`order_month` column, fill it correctly on every write, and remember to filter on it in every query. Iceberg's
**hidden partitioning** derives the month itself from `order_ts` (`PARTITIONED BY (months(order_ts))`), so you just
filter on `order_ts` as usual.

One subtlety we hit and test for: Iceberg's month transform works in **UTC**. An order placed at 00:23 on 1 January
in Zurich (UTC+1) is still 31 December in UTC. That's why two years of data make **25** monthly partitions, not 24.

**Only `orders` is partitioned.** Partitioning pays off when each partition holds a decent amount of data (Iceberg's
default target file size is 512 MB). The other tables are a few MB each; splitting them would only create many tiny
files. `orders` is partitioned anyway, slightly over-partitioned at this size, because it is the table that
demonstrates partitioning, pruning and (in Milestone 4) partition evolution.

---

## 5. Inside an Iceberg table

An Iceberg table is nothing but files in S3, plus one row in the catalog. `bin/inspect-iceberg.sh` shows every layer.

```mermaid
flowchart TB
    cat["<b>Catalog row</b> (iceberg_catalog DB)<br/>galaxberg.orders → s3://…/metadata/00002-….metadata.json"]
    meta["<b>metadata.json</b><br/>schema · partitioning · properties<br/>list of snapshots · current-snapshot-id"]
    ml["<b>Manifest list</b> (snap-….avro)<br/>one per snapshot: which manifests,<br/>and the partition range each covers"]
    m1["<b>Manifest</b> (….avro)<br/>a list of data files, each with<br/>partition, row count, min/max per column"]
    d1["<b>data file</b><br/>order_ts_month=2025-11/….parquet"]
    d2["<b>data file</b><br/>order_ts_month=2025-12/….parquet"]
    d3["… 23 more,<br/>one per month"]
    cat --> meta --> ml --> m1
    m1 --> d1
    m1 --> d2
    m1 --> d3
```

From top to bottom:

- **Catalog row**: the only mutable thing. It points at the current metadata.json.
- **metadata.json** (table metadata): schema, partition spec, properties, and the list of **snapshots**. A snapshot
  is one saved version of the whole table, created by every commit: immutable, with an id and a parent, like a Git
  commit.
- **Manifest list**: one per snapshot. It lists the manifests that make up that version and the range of partition
  values each one covers, so a query can skip whole manifests.
- **Manifests**: lists of data files with their partition, row count and per-column min/max values. Planning a query
  means reading these small files instead of listing directories in S3, which is slow and, at scale, expensive.
- **Data files**: **Parquet**, an open column-oriented file format with built-in compression and statistics. Iceberg
  never edits a data file; changes write new files.

**Measured** on the medium dataset (2026-10-28, M4 MacBook, Podman VM with 6 CPUs / 10 GB): 100,000 orders become
**25 Parquet files**, one per month (130–350 KB; the 2023-12 file holds just 2 orders), **4.35 MB in total versus
19.6 MB for `orders.csv`**, about 43.5 bytes per order with zstd compression. (An earlier run measured about 41
bytes per order; the sizes vary a little between runs.)

**Partition pruning, measured.** For the Black Friday 2025 query (`WHERE order_ts` within 28 Nov 2025), Iceberg's
scan metrics report **1 data file read and 24 skipped**, decided from the manifest alone. `bin/run-tests.sh pruning`
checks this on every run. (With one file per month, the files' min/max values for `order_ts` would also exclude
them, so this shows that files are skipped from metadata, not which of the two mechanisms decided it.)

All of this is queryable with plain SQL through Iceberg's **metadata tables**, e.g.
`SELECT * FROM iceberg.galaxberg.orders.snapshots` or `.files`, `.manifests`, `.partitions`. See
[lakehouse/iceberg/inspect/orders.sql](lakehouse/iceberg/inspect/orders.sql).

---

## 6. How a commit works

Because files are immutable and new versions only *add* files, a commit comes down to one question: can I move the
catalog pointer from the version I started from to my new version? That is exactly
`AtomicReference.compareAndSet(expected, updated)`:

```mermaid
sequenceDiagram
    participant W as Writer (Spark MERGE)
    participant S as S3 (SeaweedFS)
    participant C as Catalog (iceberg_catalog DB)
    participant R as Reader

    W->>C: current pointer? → v1.metadata.json
    W->>S: write new Parquet data files
    W->>S: write new manifest(s), manifest list, v2.metadata.json
    Note over R,S: Readers still see v1: nothing they use has changed
    W->>C: UPDATE … SET metadata_location = 'v2'<br/>WHERE metadata_location = 'v1'
    alt 1 row updated
        C-->>W: committed: v2 is now the table
    else 0 rows: someone else committed first
        C-->>W: conflict, so re-read, check for overlap, retry (or fail)
    end
    R->>C: next query → v2
```

- **Atomic**: before the pointer moves, the new files are invisible; after, they're all visible. No half-loaded
  table, without any lock held during the write.
- **Optimistic concurrency**: writers don't lock; they detect conflicts at commit time and retry, just like a CAS loop.
- **Old versions stay readable** until they are explicitly expired, which is what enables time travel (Milestone 4).

Note that the guarantee comes from the *catalog*. The JDBC catalog implements the swap as this conditional `UPDATE`
in PostgreSQL (copied from the Iceberg 1.12.0 jar), where the last condition makes it a compare-and-set:

```sql
UPDATE iceberg_tables SET metadata_location = ?, previous_metadata_location = ?
WHERE catalog_name = ? AND table_namespace = ? AND table_name = ? AND metadata_location = ?
```
Other catalogs (REST catalogs such as Apache Polaris, AWS Glue, ...) implement the same contract their own way.

---

## 7. Step C: asking the business questions

`bin/run-analytics.sh` answers the brief's questions with Spark SQL on the Iceberg tables, one file per question in
[sql/analytics/](sql/analytics/). It's read-only and takes about 18 s for all of them.

**One definition of a sale.** All questions build on one view,
[00_sales_lines.sql](sql/analytics/00_sales_lines.sql): one row per order line, with order, product, category,
seller and canton joined in (a *wide*, *denormalised* row: all the context in one place, so each question becomes a
simple `GROUP BY`). Cancelled orders are excluded, and **net revenue = line total minus the VAT it contains**: Swiss
prices include VAT, but VAT belongs to the tax authority. Defining this once is what BI tools call a *semantic layer*;
without one, two reports soon show two different revenues.

| # | Question | File | What the data says (medium dataset, seed 20241129) |
|---|---|---|---|
| Q1 | Top-selling products? | [01_top_products.sql](sql/analytics/01_top_products.sql) | A laptop leads with 3.9 M CHF; Electronics is 46 % of revenue, Beauty & Health only 4 % despite many units sold. |
| Q2 | Which cantons generate the most revenue? | [02_cantons.sql](sql/analytics/02_cantons.sql) | Zürich (17 %), Bern (12 %), Vaud (9 %): roughly population. Per inhabitant, small cantons like Glarus and Jura lead. |
| Q3 | German- vs. French- vs. Italian-speaking regions? | [03_language_regions.sql](sql/analytics/03_language_regions.sql) | 71 / 25 / 4 % of revenue. Tastes differ: coffee machines are 8.5 % of revenue in Ticino vs. 5.4 % in German-speaking cantons; fragrances 1.7 % in Romandie vs. 1.1 %. |
| Q4 | Highest return rates? | [04_returns.sql](sql/analytics/04_returns.sql) | Running shoes (19 % of units returned), sofas (16 %), mattresses; supplements lowest (1.6 %). |
| Q5 | Revenue from returning customers? | [05_returning_customers.sql](sql/analytics/05_returning_customers.sql) | 93 % of revenue comes from repeat orders. 18 % of customers ordered once and bring 1.3 %; 9 % ordered 31+ times and bring 46 %. |
| Q6 | Which sellers perform best? | [06_sellers.sql](sql/analytics/06_sellers.sql) | Revenue, commission and return rate side by side; Galaxberg's own first-party shop is 41 % of revenue. |
| Q7 | How did Black Friday affect sales? | [07_black_friday.sql](sql/analytics/07_black_friday.sql) | 4.4× a normal November day in both years, Cyber Monday about 3×. Black Week (8 days) is 6.8 % of the year's revenue vs. 2.2 % if evenly spread. |

The data is synthetic, so these "findings" are partly the patterns the generator was built with (see
[The dataset](#the-dataset)). The point is that the queries find them, and the tests check the numbers are consistent.

The SQL uses a few analyst tools worth knowing: **window functions** such as `SUM(...) OVER ()` (a total computed
alongside grouped rows, for share columns) and `row_number() OVER (PARTITION BY customer_id ORDER BY order_ts)`
(numbering each customer's orders, like sorting each group of a Java `groupingBy`); **`PIVOT`** (turning region
values into columns); and the **median** as a baseline that, unlike the average, isn't pulled up by the spikes it
is compared with.

### Why these are analytical workloads: the query plans

Run at the end of `bin/run-analytics.sh`, from [why_analytical_postgres.sql](sql/analytics/why_analytical_postgres.sql)
and [why_analytical_spark.sql](sql/analytics/why_analytical_spark.sql). `EXPLAIN ANALYZE` makes a database run a
query and report what it actually did. Measured on the medium dataset:

| | Shop query: "my last 5 orders" | Analytical query: "revenue per canton" |
|---|---|---|
| PostgreSQL access path | *Index Scan* on `orders_customer_ts_idx` | *Seq Scan* (read everything) on `orders` and `order_items`, then hash join and aggregate |
| Rows read | the customer's orders | **all** 100,000 orders and 176,712 order lines |
| Data touched | **7 pages** of 8 KB | **4,398 pages ≈ 34 MB** |
| Spark on Iceberg | not its job | reads only **3 of 19 columns** of `orders` and **3 of 11** of `order_items` (Parquet column pruning) |

An index makes the first query cheap and can't help the second, which needs every row. Columnar storage helps the
second: it reads only the columns it needs, and those compress well. (In this run PostgreSQL found every page in its
memory cache, so the plans show the amount of work, not disk speed. Timing the two engines against each other on a
laptop-sized dataset would say little; the real comparison benchmarks are planned for Milestone 5.)

---

## 8. How we know it's correct

"It ran without errors" isn't proof. `bin/run-tests.sh` checks:

| Test group | What it checks | File |
|---|---|---|
| `harness` | A failing SQL check really fails the script. (A real bug once hid a failing test; this guards it.) | [bin/run-tests.sh](bin/run-tests.sh) |
| `generator` | Java unit tests: the same seed gives byte-identical files, a different seed different data, orders are internally consistent, VAT is extracted correctly from gross prices, Black Friday dates. | [app/java-data-generator](app/java-data-generator) |
| `postgres` | Integrity of the seeded data: every table filled, 26 cantons, every order has items, subtotals and payments add up, no order before its customer signed up, consistent returns, Black Friday at least 3× a median day. | [tests/postgres/seed_checks.sql](tests/postgres/seed_checks.sql) |
| `iceberg` | Each of the 11 Iceberg tables equals its PostgreSQL table **row by row** (`EXCEPT ALL` in both directions, which also catches duplicates), and every order sits in the right monthly partition. | [tests/lakehouse/table_matches_postgres.sql](tests/lakehouse/table_matches_postgres.sql), [orders_partitions.sql](tests/lakehouse/orders_partitions.sql) |
| `pruning` | The Black Friday query reads only the November 2025 data file and skips the other 24, measured with Iceberg's own scan metrics. | [bin/run-tests.sh](bin/run-tests.sh), [tests/lakehouse/pruning_query.sql](tests/lakehouse/pruning_query.sql) |
| `analytics` | All 7 question files run; the sales view neither loses nor duplicates order lines; net revenue is identical when computed independently in PostgreSQL; every breakdown (canton, region, category, seller) adds up to the same total; Black Friday is at least 3× a normal day. | [tests/lakehouse/analytics_checks.sql](tests/lakehouse/analytics_checks.sql) |

`bin/test-incremental-ingest.sh` tests ingestion end to end. It simulates a day of shop activity in PostgreSQL across
7 tables ([incremental_changes.sql](tests/lakehouse/incremental_changes.sql)): 3 orders shipped, 1 new order with its
line and payment, a payment captured, a return requested, stock reserved, a price change, a customer opting in, and a
customer **deleted**. It checks that the next ingest moves **exactly** the expected number of rows per table (4 orders,
1 line, 2 payments, ..., 0 for untouched tables), that all tables then match PostgreSQL row for row, and that a rerun
commits nothing. Then it restores the seeded state.

Checks fail loudly with `raise_error(...)` in Spark SQL or `RAISE EXCEPTION` in PostgreSQL, which makes the script
exit non-zero. A test you have never seen fail proves little, so the important ones were broken on purpose:
deleting one order in Iceberg fails `iceberg`; filtering on a non-partition column fails `pruning`; removing
`pipefail` fails `harness`; letting cancelled orders into the sales view fails `analytics`.

---

## Scripts

All scripts are in [bin/](bin/), each named for what it does, like `bin/` in Kafka, Spark or Tomcat. They print each
command before running it, stop at the first error, and can be rerun safely unless marked otherwise.

| Script | What it does |
|---|---|
| `bin/start-services.sh` | Start PostgreSQL, SeaweedFS and Spark, wait until healthy, create the S3 buckets. |
| `bin/stop-services.sh` | Stop all containers. Data is kept. |
| `bin/seed-postgres.sh` | Generate the dataset (`SIZE`, `SEED`) and load it into PostgreSQL, then run integrity checks. Recreates the schema. |
| `bin/run-oltp-demo.sh` | Step A: everyday shop operations in PostgreSQL. Rolled back, data unchanged. |
| `bin/ingest-to-iceberg.sh` | Step B: incremental copy of all 11 tables into Iceberg. |
| `bin/run-analytics.sh [NN]` | Step C: the business questions, then the query-plan comparison. `07` runs only Q7. Read-only. |
| `bin/inspect-iceberg.sh` | Show the `orders` Iceberg table layer by layer: S3 files, catalog row, metadata tables. Read-only. |
| `bin/run-tests.sh [group...]` | Run all tests, or the groups named: `harness generator postgres iceberg pruning analytics`. Read-only. |
| `bin/test-incremental-ingest.sh` | End-to-end incremental test. **Changes data**, then restores the seeded state. |
| `bin/open-psql.sh` | Interactive SQL shell on PostgreSQL. |
| `bin/open-spark-sql.sh` | Interactive Spark SQL shell; try `SELECT count(*) FROM galaxberg.orders;`. |
| `bin/reset-iceberg.sh` | **Demo only:** drop the Iceberg tables and their files. PostgreSQL is untouched. |
| `bin/reset-everything.sh` | **Deletes all data**: containers, volumes, generated CSVs. |

Settings come from environment variables: `CONTAINER=podman|docker`, `SIZE=small|medium|large`, `SEED=<number>`.
Container status and logs: `podman compose ps`, `podman compose logs -f`.

---

## The dataset

The generator ([app/java-data-generator](app/java-data-generator), plain Java 21, no dependencies) is
deterministic: the same seed always produces byte-identical CSV files.

| Size   | Customers | Products | Sellers | Orders    | Order items (≈) |
|--------|-----------|----------|---------|-----------|-----------------|
| small  | 1,000     | 200      | 20      | 10,000    | 18k             |
| medium | 10,000    | 2,000    | 80      | 100,000   | 177k            |
| large  | 100,000   | 10,000   | 300     | 2,000,000 | 3.5M            |

Orders span 2024-01-01 to 2025-12-31 (Swiss time). Tables: `cantons`, `warehouses`, `categories`, `sellers`,
`products`, `customers`, `orders`, `order_items`, `payments`, `returns`, `inventory`.

Built-in Swiss patterns, so the analytics in Milestone 3 have something to find:

- **CHF with VAT included in prices**: 8.1 % standard rate and 2.6 % for supplements. Discounts are rounded to 5 Rappen.
- **All 26 cantons**, weighted by population, with real towns and postal codes. Customers prefer de, fr, it or en.
- **Seasonality**: Black Friday is about 5× a normal day, followed by Cyber Monday. December gifting peaks, and Sunday
  is busier than other days because shops are closed.
- **Regional tastes**: fragrances sell better in Romandie, coffee machines in Ticino, ski gear in alpine cantons.
- **Returns**: running shoes and sofas are returned often, supplements rarely. Low-quality sellers get more returns.
- **Customers**: a long tail of one-time buyers and a core of frequent repeat buyers.
- **Payments**: TWINT, credit card, PostFinance, invoice and gift-card split payments.

All people, sellers and brands are synthetic, and email addresses use `example.com`.

---

## Pinned versions

Every version is pinned and was verified to work together. Downloaded jars are checked against SHA-256 sums
([lakehouse/spark/Dockerfile](lakehouse/spark/Dockerfile)).

| Component        | Version                     | Notes |
|------------------|-----------------------------|-------|
| PostgreSQL       | 17.6                        | Shop DB and Iceberg JDBC catalog (separate databases) |
| SeaweedFS        | 4.48                        | S3-compatible object storage |
| Java (generator) | 21 (Temurin)                | Compiled with `--release 21` |
| Maven image      | 3.9.11-eclipse-temurin-21   | Builds and tests the generator |
| Spark            | 4.1.3 (Scala 2.13, Java 21) | `apache/spark:4.1.3-scala2.13-java21-ubuntu` |
| Iceberg          | 1.12.0                      | `iceberg-spark-runtime-4.1_2.13` + `iceberg-aws-bundle` |
| PostgreSQL JDBC  | 42.7.14                     | Spark reads the shop DB with it |
| Delta Lake       | pinned in Milestone 5       | Candidate: 4.4.1 (`delta-spark_4.1_2.13`) |

---

## Decision log

Every choice, with the reason and the alternatives that were rejected.

| Decision | Why | Rejected alternatives |
|---|---|---|
| **Iceberg format version 2** | Read and written by every major engine today (Spark, Trino, Flink, Snowflake, Databricks, Athena, BigQuery). | v3 (deletion vectors, row lineage): newer, not yet universally supported; discussed in Milestone 4/5. |
| **Declared DDL + incremental `MERGE`** | Atomic, idempotent, moves only changed rows; keeps `NOT NULL`, comments and partitioning under control. | `DROP TABLE` + `CREATE TABLE AS SELECT` (CTAS): breaks readers mid-load, destroys history, infers every column as nullable. |
| **Watermark on `updated_at` (10-min overlap)** | Simple, needs nothing beyond SQL; limits are documented. | CDC with Debezium: the production standard (sees deletes, no late-commit window), but needs Kafka, which the brief excludes. |
| **Three ingestion strategies, chosen per table** (watermark / child-of-orders / full-compare) | Each uses what the source table offers: `updated_at` where it exists; the immutability of order lines; a full comparison for small tables, which also sees deletes. | One strategy for all: a full reload is wasteful for big tables, and a watermark is impossible without `updated_at`. Adding `updated_at` to every table: a schema change to the shop just for the pipeline (what production would do, or use CDC). |
| **order_items' watermark derived from order_items itself** | A run that fails after committing orders can't make the next run skip lines. | Taking the watermark from `orders`: simpler, but loses lines after a partial failure. |
| **One Spark session per ingest run** (templates rendered in bash, streamed to `spark-sql`) | One JVM start instead of 22; `spark-sql` stops at the first error. | One `spark-sql -f` per file: ~80 s of start-ups. A long-running Spark server (Spark Connect / Thrift): another moving part. A metadata-driven Java job: more code than SQL templates. |
| **One commit per table, no cross-table transaction** | What Iceberg offers per table; readers may briefly see an order before its lines. | Multi-table commits: in the Iceberg REST catalog protocol, not in the JDBC catalog. |
| **Only `orders` is partitioned** | The other tables are a few MB; partitioning them would only create tiny files. | Partitioning everything by habit. |
| **One shared sales view for all analytics** (net revenue excl. VAT, cancelled excluded) | Every question uses the same definition of revenue; tested against PostgreSQL. | Each query with its own joins and filters: definitions drift. A materialised table: not needed at this size (Spark folds the view into each query). |
| **Skip empty MERGEs** (`EXECUTE IMMEDIATE`) | An empty MERGE would still create an empty snapshot and clutter history. | `BEGIN … IF … END` SQL scripting: reads better, but the `spark-sql` CLI splits files on `;`. |
| **Monthly hidden partitioning on `order_ts`** | Matches "by month" analytics; queries filter on `order_ts` and prune automatically. | No partitioning (every query scans everything); daily (730 tiny files at this size). Small files get compacted in Milestone 4. |
| **Copy-on-write for MERGE** (Iceberg's default) | Fastest reads; the ingest rewrites few files per run. | Merge-on-read: faster writes, slower reads until compaction. Compared in Milestone 4. |
| **JDBC catalog in a separate `iceberg_catalog` database** | No extra service; makes visible that a catalog stores only pointers. | REST catalog (e.g. Apache Polaris): the modern standard for multi-engine setups, but one more service; may be shown later. Hive Metastore: legacy. |
| **Iceberg's `S3FileIO`** | Iceberg's recommended S3 client (AWS SDK v2). | Hadoop's `S3A`: works, but adds Hadoop configuration that isn't needed. |
| **SeaweedFS for S3** | Apache-2.0, maintained, versioned images, supports the S3 operations Iceberg needs. | MinIO: stopped publishing community images in late 2025. |
| **Spark 4.1.3 + Iceberg 1.12.0** | The newest Spark line that Iceberg ships a runtime for; Delta 4.4.1 also has a Spark 4.1 build, so Milestone 5 uses the same Spark. | Spark 4.2: no Iceberg runtime yet. |
| **Java 21, also for Spark** | Tested: Spark 4.1.3 fails to start on Java 25 (`getSubject is not supported`): its Hadoop 3.4.2 calls an API Java 23+ disabled. Apache publishes Spark images for Java 17 and 21. | Java 25. |
| **Jars baked into the Spark image, SHA-256 pinned** | No downloads at query time, works offline, verifiable supply chain. | `--packages` at runtime: downloads on every start, unpinned transitive dependencies. |
| **One local Spark JVM (`local[*]`)** | Enough for laptop-sized data; the SQL is identical on a cluster. | A Spark standalone cluster in containers: more moving parts, no new insight at this size. |
| **CSV + `COPY`; foreign keys and indexes after the load** | The standard fast bulk-load technique. | Row-by-row `INSERT`s: much slower. |
| **Generator runs in a container** | Same Java 21 build whatever JDK the host has. | Running on the host JDK. |
| **No application framework (no Spring)** | The generator is a run-once CLI and transformations are SQL. | Spring Boot: weight without benefit here. A long-running order service could later make incremental ingestion more vivid. |
| **Bash scripts in `bin/`, named by what they do** | Familiar to Java developers (`bin/` in Kafka, Spark, Tomcat); preinstalled; `set -euo pipefail` makes failures stop the script. | **Make**, which the brief suggested: unfamiliar to most Java developers, and macOS's Make 3.81 silently ignored the setting that propagates pipeline failures, which once hid a failing test. Maven or Gradle: wrong tool for orchestrating containers. |
| **Tests compare Iceberg to PostgreSQL row by row, for every table** | A fingerprint (counts, sums) can hide compensating errors; `EXCEPT ALL` in both directions can't. | Row counts only. |

---

## Repository layout

```text
bin/                          the scripts you run (bin/lib/: shared helpers and the table list)
app/java-data-generator/      Java 21 data generator, no runtime dependencies
postgres/init/                one-time DB setup (creates the iceberg_catalog database)
postgres/schema/              shop schema: tables, then foreign keys and indexes after the bulk load
postgres/seed/                COPY-based bulk load
sql/transactional/            Step A: OLTP demo
sql/analytics/                Step C: business questions (00_sales_lines.sql defines a sale) and query-plan comparison
lakehouse/spark/              Spark image (Dockerfile) and configuration (Iceberg catalog, S3)
lakehouse/iceberg/ddl/        Iceberg table definitions
lakehouse/iceberg/ingest/     the three ingestion strategies (SQL templates)
lakehouse/iceberg/inspect/    metadata exploration queries
tests/                        SQL checks for PostgreSQL and the lakehouse
infra/seaweedfs/              S3 credentials and bucket creation
docs/                         architecture details and the glossary
```

---

## Roadmap

1. ✅ Infrastructure, PostgreSQL schema, deterministic Java data generator
2. ✅ Spark + Iceberg + JDBC catalog on S3: `orders` ingested incrementally, with tests
3. ✅ All 11 tables ingested incrementally (three strategies); analytical SQL for the brief's seven questions
4. ⏳ Iceberg features: time travel, schema and partition evolution, row-level updates and deletes
   (copy-on-write vs. merge-on-read), compaction, snapshot expiry
5. ⏳ Delta Lake on the same Spark, and a repeatable Iceberg-vs-Delta comparison with real, documented benchmarks
6. ⏳ Presenter script, troubleshooting guide, more integration tests

Further reading: [docs/concepts.md](docs/concepts.md) (glossary) · [docs/architecture.md](docs/architecture.md)
(detailed architecture) · [STATUS.md](STATUS.md) (progress, verified results, open issues) ·
[AGENTS.md](AGENTS.md) (rules for contributors).
