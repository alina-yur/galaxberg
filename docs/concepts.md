# Concepts and glossary

Every term used in Galaxberg, in plain words, with a Java analogy where one helps. Terms are grouped by topic and
roughly ordered so that each one only uses terms defined above it.

## Databases and workloads

**OLTP (online transaction processing)**
: The everyday work of an application database: many small reads and writes, each touching a few rows ("place this
  order", "show this customer's last orders"). PostgreSQL is built for this. Think of it as the `HashMap.get/put`
  of data: fast lookups by key, thanks to indexes.

**OLAP (online analytical processing)**
: Big questions over many rows ("revenue per canton per month over two years"). These read most of a table but only
  a few of its columns. Running them on the OLTP database is slow and steals resources from the shop.

**Index**
: A sorted lookup structure (usually a B-tree) next to a table, so the database can find rows by a column without
  reading the whole table. Like a `TreeMap<customerId, rowLocation>`.

**Transaction, ACID**
: A group of changes that succeed or fail together. ACID: *atomic* (all or nothing), *consistent* (constraints hold),
  *isolated* (concurrent transactions don't see each other's half-done work), *durable* (committed means saved).

**Constraint (CHECK, foreign key, primary key)**
: Rules the database enforces on every write: a price can't be negative, an order must point to an existing customer,
  an id must be unique. Like validation in a constructor, except nobody can bypass it.

## Storage

**Row-oriented vs. column-oriented storage**
: Row storage keeps all fields of one row together (good for "give me order 42"). Column storage keeps all values of
  one column together (good for "sum all `total_chf`": read one column, skip the other 18). Compare an
  `Order[]` array of objects with one `BigDecimal[]` array per field.

**Parquet**
: An open, column-oriented file format. Each file stores its columns compressed and keeps min/max statistics per
  column, so a reader can skip data that can't match a filter. Think of it as a serialization format designed for
  scanning, the way Protobuf is designed for messages.

**zstd**
: The compression codec used for Galaxberg's Parquet files. A good balance of speed and size.

**Object storage, S3**
: Storage for whole files ("objects") addressed by a key such as `s3://bucket/path/file.parquet`. Cheap and nearly
  unlimited, but objects can't be edited in place, and there are no directories or renames in the file-system
  sense. Amazon S3 defined the API; SeaweedFS implements the same API locally.

**Data lake**
: Files (often Parquet) in object storage, queried directly. Cheap and open, but plain files have no transactions:
  a reader can see a half-written load, and nobody knows which files form "the table".

## Lakehouse and Apache Iceberg

**Table format, Apache Iceberg**
: A specification for turning a pile of data files into a real table: it records, in extra metadata files, exactly
  which data files belong to each version of the table, and the schema and partitioning. This adds transactions,
  versioning and schema changes on top of plain files. Delta Lake is another table format (Milestone 5).

**Lakehouse**
: A data lake plus a table format: the cheap, open storage of a lake with the transactions and table semantics of a
  data warehouse. Many engines (Spark, Trino, Snowflake, Databricks, Athena, ...) can read the same tables.

**Snapshot**
: One saved version of the whole table, created by each commit. Like a Git commit: it is immutable, has an id and a
  parent, and you can read the table "as of" any snapshot that is still kept (*time travel*).

**Commit**
: Making a new snapshot the current one. In Iceberg this is a single atomic swap of a pointer in the catalog. If two
  writers race, one wins and the other retries, like `AtomicReference.compareAndSet` in a retry loop.

**metadata.json (table metadata file)**
: The root file of one table version: schema, partition spec, properties, the list of snapshots, and which one is
  current. Each commit writes a new metadata.json; old ones are never edited.

**Manifest list**
: One file per snapshot (`snap-*.avro`) listing the manifests that make up that snapshot, with a summary of the
  partition values each manifest covers, so whole manifests can be skipped.

**Manifest**
: A file (`*-m0.avro`) listing data files, with each file's partition, row count and per-column min/max values.
  The query planner reads manifests instead of listing directories in S3.

**Data file**
: A Parquet file holding the actual rows. Iceberg never modifies one; changes write new files.

**Delete file (position delete, equality delete, deletion vector)**
: Files that mark rows in a data file as deleted without rewriting the data file. Used by *merge-on-read*.
  Galaxberg's tables currently don't have any (see copy-on-write).

**Copy-on-write (CoW) vs. merge-on-read (MoR)**
: Two ways to update rows in immutable files. *Copy-on-write* rewrites every data file that contains a changed row:
  slower writes, fastest reads. *Merge-on-read* writes small delete files and merges them while reading: faster
  writes, slower reads until compaction. Iceberg's default for `MERGE` is copy-on-write. Milestone 4 compares them.

**Catalog**
: The service that maps a table name (`galaxberg.orders`) to the location of its current metadata.json. Galaxberg
  uses Iceberg's *JDBC catalog*: one row per table in the PostgreSQL database `iceberg_catalog`. Like a JNDI
  registry: you look up a name and get a reference. Other catalogs: REST catalogs (Apache Polaris, Snowflake Open
  Catalog, Unity Catalog), AWS Glue, Hive Metastore.

**Namespace**
: A folder-like grouping of tables in a catalog, like a Java package. Galaxberg's is `galaxberg`, so the full name
  is `iceberg.galaxberg.orders` (`iceberg` is the Spark catalog name).

**FileIO, S3FileIO**
: Iceberg's abstraction for reading and writing files. `S3FileIO` talks to S3 directly with the AWS SDK v2.

**Partition, partitioning**
: Splitting a table's data files by the value of an expression, e.g. one group of files per month. A query that
  filters on that month can then skip all other files (*partition pruning*).

**Hidden partitioning, partition transform**
: In Iceberg you declare `PARTITIONED BY (months(order_ts))` and Iceberg derives the month itself (the *transform*).
  Queries just filter on `order_ts`; nobody has to maintain or remember a separate `order_month` column. Iceberg's
  timestamp transforms work in UTC.

**Partition evolution**
: Changing the partitioning of an existing table without rewriting old data. Old files keep their old layout; new
  files use the new one (Milestone 4).

**Identifier fields**
: Iceberg's way of declaring a table's primary key. It is metadata that tools can read; like a primary key in every
  lakehouse format, it is *not* enforced on write.

**Format version (v1, v2, v3)**
: The version of the Iceberg specification a table uses. v2 added row-level deletes; v3 adds deletion vectors,
  new types and row lineage. Galaxberg uses v2 because every major engine reads and writes it today.

**Compaction**
: Rewriting many small files into fewer large ones (and applying delete files). A maintenance job, comparable to
  garbage collection plus defragmentation (Milestone 4).

**Metadata tables**
: Read-only tables that expose a table's metadata as rows: `orders.snapshots`, `orders.manifests`, `orders.files`,
  `orders.partitions`, ... `bin/inspect-iceberg.sh` queries them.

## Apache Spark

**Spark**
: A distributed SQL and data-processing engine. Conceptually a parallel `Stream` pipeline that can run on many
  machines: it splits work into *tasks* on *partitions* of the data. Galaxberg runs it in one JVM
  (`local[*]`); the same SQL would run unchanged on a cluster.

**Spark SQL, `spark-sql`**
: Spark's SQL dialect, and the command-line shell that runs SQL files with it. All Galaxberg transformations are
  SQL files run by `spark-sql -f`.

**Driver, executor**
: The driver plans the query and coordinates; executors run the tasks. In `local[*]` mode both live in one JVM.

**Spark catalog**
: A name in Spark (here `iceberg`) bound to a catalog implementation. `iceberg.galaxberg.orders` means catalog
  `iceberg`, namespace `galaxberg`, table `orders`.

**JDBC data source**
: Spark reading a database table through a JDBC driver. Spark can split the read into parallel range queries and
  *push down* filters, i.e. put the `WHERE` clause into the SQL it sends to PostgreSQL.

**Predicate pushdown**
: Evaluating a filter as early as possible: in the source database, or by skipping Parquet files and row groups
  using min/max statistics. Less data read means faster queries.

## Data pipelines

**Ingestion**
: Copying data from a source system (PostgreSQL) into the lakehouse.

**Full load vs. incremental load**
: A full load copies everything every time. An incremental load copies only what changed since the last run.

**Watermark (high-water mark)**
: The point up to which data has been copied, here the newest `updated_at` already in Iceberg. The next run reads
  only rows changed after it. Like a cursor or a resume token.

**Upsert, MERGE**
: "Update if it exists, insert if it doesn't", by key. SQL's `MERGE INTO target USING source ON key` does this in
  one statement, and in Iceberg as one atomic commit.

**Idempotent**
: Running it twice has the same effect as running it once. `bin/ingest-to-iceberg.sh` is idempotent: a rerun without new
  changes commits nothing.

**CTAS (CREATE TABLE AS SELECT)**
: Creating a table from a query result, with the schema inferred from the query. Galaxberg avoids it for pipeline
  tables: an explicit DDL statement keeps `NOT NULL`, column comments and partitioning under control.

**DDL (data definition language)**
: SQL that defines structure: `CREATE TABLE`, `ALTER TABLE`, ...

**CDC (change data capture)**
: Reading every insert, update and delete from the database's own change log (in PostgreSQL the *write-ahead log*,
  WAL), typically with Debezium and Kafka. The production standard for replicating OLTP data, because it also sees
  deletes and never misses late commits. Galaxberg uses a watermark instead because the brief excludes Kafka.

**Full comparison**
: Finding changes by reading the whole source table and comparing it with the copy (`EXCEPT`, plus keys that
  disappeared). Sees inserts, updates and deletes without any help from the source, but costs a full read per run.
  Galaxberg uses it for small tables without `updated_at`.

**Child-of-parent watermark**
: Finding new child rows (order lines) through their parent's timestamp (the order's `order_ts`). Works when children
  never change and are written together with their parent.

**Multi-table transaction**
: One commit that changes several tables atomically. Iceberg commits are per table; the Iceberg REST catalog
  protocol defines a multi-table commit that some catalogs implement. The JDBC catalog has none.

## Analytics

**Denormalised (wide) table or view**
: One row that already carries all its context (the order line plus its order, product, category, canton...), the
  opposite of the normalised OLTP schema. Makes analytical questions simple `GROUP BY`s.

**Semantic layer**
: One shared definition of business terms ("net revenue = line total minus VAT, cancelled orders excluded") that
  every report uses. Galaxberg's is the `sales_lines` view.

**Window function**
: A calculation over a group of rows that keeps every row, e.g. `SUM(x) OVER ()` (a grand total on each row) or
  `row_number() OVER (PARTITION BY customer_id ORDER BY order_ts)` (numbering each customer's orders).

**Column pruning (projection pushdown)**
: Reading only the columns a query needs. In a columnar format like Parquet the other columns are never read from
  storage at all.

**Query plan, `EXPLAIN`**
: The steps a database chooses to answer a query (index scan or full scan, join method, ...). `EXPLAIN ANALYZE`
  runs the query and reports what actually happened, including rows and pages read.
