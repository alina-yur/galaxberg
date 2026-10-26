# Galaxberg — a Swiss e-commerce lakehouse

Galaxberg is a fictional Swiss online marketplace (think Galaxus or Amazon, but in CHF and four languages).
This repository uses it to teach how a modern **data lakehouse** works, for **Java developers who are new to data engineering**:

1. Start with a normal transactional database (PostgreSQL).
2. Move the data into **Apache Iceberg** tables stored as **Parquet** files on S3-compatible object storage.
3. Query and transform it with **Spark SQL**, and explore snapshots, time travel and schema evolution.
4. Run the same workloads on **Delta Lake** and compare the two formats.

Everything runs locally in containers. No cloud account is needed.

> **Status:** Milestone 1 is done; Milestone 2 (Spark + Iceberg, `orders` ingested incrementally) is mostly done. See [STATUS.md](STATUS.md). A full blog-style rewrite of this README is next.

## Architecture (target)

```mermaid
flowchart LR
    gen[Java 21 data generator] -->|CSV + COPY| pg[(PostgreSQL<br/>marketplace DB)]
    pg -->|Spark JDBC read| spark[Apache Spark]
    spark -->|Parquet data + metadata| s3[(SeaweedFS<br/>S3-compatible storage)]
    spark <-->|table pointers| cat[(PostgreSQL<br/>iceberg_catalog DB)]
    s3 --- ice[Iceberg tables]
    s3 --- delta[Delta tables]
```

Milestone 1 implements the left-hand side: the generator, PostgreSQL, and the (still empty) S3 buckets.

## Quick start

Prerequisites: [Podman](https://podman.io) with a Compose provider (or Docker Desktop) and `make`.
You don't need Java on the host, because the generator builds and runs in a Java 21 container.

```bash
# one-time Podman setup on macOS
brew install podman docker-compose
podman machine init --cpus 6 --memory 10240 --disk-size 60
podman machine start

make up      # PostgreSQL + SeaweedFS, healthchecked, buckets created
make seed    # generate the medium dataset and load it into PostgreSQL (~10 s)
make psql    # explore: SELECT * FROM marketplace.orders LIMIT 5;
make test    # generator unit tests + PostgreSQL integrity checks
make down    # stop (data kept)    |    make reset  # delete everything
```

To use Docker instead of Podman, append `CONTAINER=docker` to any target.
For other dataset sizes, use `make seed SIZE=small` (10k orders) or `make seed SIZE=large` (2M orders).

## The dataset

The generator is deterministic: the same seed always produces byte-identical CSV files.

| Size   | Customers | Products | Sellers | Orders    | Order items (≈) |
|--------|-----------|----------|---------|-----------|-----------------|
| small  | 1,000     | 200      | 20      | 10,000    | 18k             |
| medium | 10,000    | 2,000    | 80      | 100,000   | 177k            |
| large  | 100,000   | 10,000   | 300     | 2,000,000 | 3.5M            |

Orders span 2024-01-01 to 2025-12-31. Tables: `cantons`, `warehouses`, `categories`, `sellers`, `products`,
`customers`, `orders`, `order_items`, `payments`, `returns`, `inventory`.

The data contains some deliberately built-in Swiss patterns:

- **CHF with VAT included in prices**: 8.1 % standard rate and 2.6 % for supplements. Discounts are rounded to 5 Rappen.
- **All 26 cantons**, weighted by population, with real towns and postal codes. Customers prefer de, fr, it or en.
- **Seasonality**: Black Friday is about 5× a normal day, followed by Cyber Monday. December gifting peaks, and Sunday is busier than other days because shops are closed.
- **Regional tastes**: fragrances sell better in Romandie, coffee machines in Ticino, ski gear in alpine cantons.
- **Returns**: running shoes and sofas are returned often, supplements rarely. Low-quality sellers get more returns.
- **Customers**: a long tail of one-time buyers and a core of frequent repeat buyers.
- **Payments**: TWINT, credit card, PostFinance, invoice and gift-card split payments.

All people, sellers and brands are synthetic, and email addresses use `example.com`.

## Pinned versions

| Component      | Version                         | Notes |
|----------------|---------------------------------|-------|
| PostgreSQL     | 17.6                            | Marketplace DB and Iceberg JDBC catalog (separate databases) |
| SeaweedFS      | 4.48                            | S3-compatible object storage (see below) |
| Java (generator) | 21 (Temurin 21.0.8 JRE)       | Compiled with `--release 21` |
| Maven image    | 3.9.11-eclipse-temurin-21       | Builds the generator |
| Spark          | 4.1.3 (Scala 2.13, Java 21)     | `apache/spark:4.1.3-scala2.13-java21-ubuntu`; not Java 25 (see STATUS.md) |
| Iceberg        | 1.12.0                          | `iceberg-spark-runtime-4.1_2.13` + `iceberg-aws-bundle` |
| PostgreSQL JDBC | 42.7.14                        | Used by Spark to read the marketplace DB |
| Delta Lake     | to be pinned in Milestone 5     | Candidate: 4.4.1 (`delta-spark_4.1_2.13`) |

**Why SeaweedFS and not MinIO?** MinIO stopped publishing community container images in late 2025, so not even
`minio/minio:latest` can be pulled any more. SeaweedFS is Apache-2.0 licensed, actively maintained, and publishes
versioned images. It supports the S3 operations that Iceberg and Delta need. The lakehouse code only talks to
"an S3 endpoint", so swapping the storage backend is a configuration change. That is part of the point of
open table formats.

## Repository layout

```text
app/java-data-generator/   Java 21 generator (no runtime dependencies)
postgres/init/             one-time DB init (creates the iceberg_catalog database)
postgres/schema/           OLTP schema: tables, then FKs + indexes after bulk load
postgres/seed/             COPY-based bulk load
infra/seaweedfs/           S3 credentials and bucket bootstrap
tests/postgres/            post-seed integrity checks
lakehouse/ sql/ demos/ docs/   filled in by later milestones
```

## Roadmap

1. ✅ Repository, Compose infrastructure, PostgreSQL schema, Java data generator, `make seed`
2. 🚧 Spark + Iceberg + JDBC catalog on SeaweedFS: ingest and query one table end-to-end
3. ⏳ Ingest all tables, analytical SQL (top products, cantons, language regions, Black Friday...)
4. ⏳ Iceberg feature demos: time travel, schema and partition evolution, updates and deletes, metadata, compaction
5. ⏳ Delta Lake and a repeatable Iceberg-vs-Delta comparison suite with real benchmarks
6. ⏳ Documentation, glossary, presenter script, integration tests
