# Project: Galaxberg — A Swiss E-Commerce Lakehouse

Act as a senior data engineer, Apache Iceberg expert, and developer educator.

Build a complete, runnable, educational demo project called **Galaxberg**, a fictional Swiss e-commerce marketplace inspired by Galaxus and Amazon.

The project should demonstrate how modern data lakehouses work, starting with PostgreSQL and Apache Iceberg, then extending to a comparison with Delta Lake.

The intended audience is experienced Java developers who are new to data engineering.

## 1. Goals

Build a realistic but approachable project that teaches:

1. The difference between transactional databases, data warehouses, data lakes, and lakehouses.
2. How data moves from PostgreSQL into a lakehouse.
3. How Apache Iceberg manages tables stored as Parquet files.
4. How Spark SQL queries and transforms large datasets.
5. How Iceberg implements snapshots, time travel, schema evolution, and ACID transactions.
6. How to compare Apache Iceberg and Delta Lake through identical workloads.
7. How these technologies relate to AWS, Databricks, Snowflake, and Oracle.

**Prioritize learning value, clarity, and reproducibility over architectural complexity.**

## 2. Technology stack

Use:

- **Java 21:** Data generation and optional application logic.
- **PostgreSQL:** Transactional database containing marketplace data.
- **Apache Spark:** Data ingestion, transformations, and SQL analytics.
- **Apache Iceberg:** Primary open table format.
- **Apache Parquet:** Columnar storage of analytical data.
- **MinIO:** Local S3-compatible object storage.
- **Iceberg JDBC Catalog:** PostgreSQL-backed catalog for managing Iceberg tables.
- **Docker Compose:** Run the complete environment locally.
- **Delta Lake:** Introduced in Phase 2 for comparison.

Prefer SQL for data transformations and analytical queries. Use Java where application logic or data generation is useful. Avoid Python unless necessary.

Choose mutually compatible, stable dependency versions. Verify compatibility among Spark, Iceberg, Delta Lake, Java, and the selected S3-compatible storage configuration. Pin versions and explain any limitations.

## 3. Marketplace domain

Galaxberg operates throughout Switzerland.

It sells electronics, home appliances, furniture, beauty products, and sporting goods.

Create a realistic relational database containing:

- Customers
- Products
- Product categories
- Sellers
- Orders
- Order items
- Payments
- Returns
- Inventory

Include Swiss-specific details:

- CHF currency
- Swiss cantons and postal codes
- German, French, and Italian language preferences
- Swiss VAT rates where applicable
- Domestic shipping and delivery
- Seasonal shopping patterns, including Black Friday

Use entirely synthetic customer information.

Implement a deterministic Java data generator capable of producing:

- 10,000 customers
- 2,000 products
- 100,000 orders
- Corresponding order items, payments, returns, and inventory

Support a small dataset for rapid local experimentation and a larger dataset for performance demonstrations.

The generated data should include interesting patterns: seasonal sales, regional differences, popular products, high-return categories, and repeat customers.

## 4. Phase 1 — Build the lakehouse

### Step A: PostgreSQL

Create the transactional schema, populate it with sample data, and demonstrate ordinary application operations.

Show examples such as creating an order, updating inventory, processing a return, and retrieving a customer's orders.

Explain why PostgreSQL is appropriate for these operations.

### Step B: Ingest data into Iceberg

Use Spark JDBC to read marketplace data from PostgreSQL.

Write it into Iceberg tables stored in MinIO as Parquet files.

Configure an Iceberg JDBC catalog backed by PostgreSQL, using a separate database or schema from the marketplace's operational data.

Explain the roles of PostgreSQL, Spark, Parquet, Iceberg, the catalog, and MinIO.

Provide a way to inspect the generated Parquet files and Iceberg metadata.

### Step C: Analytical queries

Create practical SQL queries answering questions such as:

- What are the top-selling products in Switzerland?
- Which cantons generate the most revenue?
- How do sales differ between German- and French-speaking regions?
- Which products have the highest return rates?
- How much revenue comes from returning customers?
- Which sellers perform best?
- How did Black Friday affect sales?

Demonstrate why these queries are analytical workloads rather than ordinary transactional operations.

### Step D: Iceberg features

Create separate, reproducible scenarios demonstrating:

**Snapshots and time travel:** Change order data, inspect table history, and query earlier snapshots.

**Schema evolution:** Add a `loyalty_tier` column without rewriting the complete dataset.

**Partition evolution:** Begin with one partitioning strategy and evolve it as analytical needs change.

**Updates and deletes:** Modify and remove data using supported Iceberg operations, explaining how the storage layer handles these changes.

**Metadata inspection:** Explore snapshots, manifests, data files, and table metadata.

**Compaction:** Generate small files, run maintenance operations, and explain the effect on query performance.

Each scenario must provide commands, expected results, and explanations.

## 5. Phase 2 — Iceberg vs. Delta Lake

Extend the same project rather than creating a separate application.

Use the same generated source data to create equivalent Iceberg and Delta Lake tables.

Build a repeatable comparison suite covering:

1. Initial data ingestion
2. SQL querying
3. Inserts
4. Updates
5. Deletes
6. Schema evolution
7. Time travel
8. Metadata organization
9. Storage layout
10. Query performance

Use compatible Spark configurations and equivalent datasets.

Where the two formats use different mechanisms, explain those differences.

Do not assume one format is universally faster. Benchmark carefully, include warm-up and repeated runs where appropriate, and document hardware, caching, dataset size, and limitations.

Produce a comparison table based on actual results, not invented performance numbers.

Explain how the findings relate to the Iceberg and Delta ecosystems, including Snowflake, Databricks, and AWS, while distinguishing open-format capabilities from vendor-specific features.

## 6. Project structure

Organize the repository approximately as follows:

```text
galaxberg/
├── README.md
├── docker-compose.yml
├── Makefile
├── app/
│   └── java-data-generator/
├── postgres/
│   ├── schema/
│   └── seed/
├── lakehouse/
│   ├── iceberg/
│   ├── delta/
│   └── spark/
├── sql/
│   ├── transactional/
│   ├── analytics/
│   ├── iceberg-features/
│   └── comparisons/
├── demos/
│   ├── 01-postgres-to-iceberg/
│   ├── 02-analytics/
│   ├── 03-time-travel/
│   ├── 04-schema-evolution/
│   ├── 05-partition-evolution/
│   └── 06-iceberg-vs-delta/
├── docs/
│   ├── architecture.md
│   ├── concepts.md
│   └── troubleshooting.md
└── tests/
```

Adapt the structure if a simpler organization is more maintainable.

## 7. Developer experience

The entire project should be runnable locally.

Provide straightforward commands such as:

```bash
make up
make seed
make ingest
make analytics
make iceberg-demo
make compare
make down
```

Include:

- Health checks
- Reproducible initialization
- Idempotent setup where practical
- Clear error messages
- Integration tests
- Pinned dependency versions
- Resource requirements
- A clean reset option

Do not require paid cloud services, cloud credentials, or proprietary platforms.

Do not introduce Kubernetes, Kafka, Flink, Trino, or a graphical frontend in the initial implementation.

## 8. Educational documentation

This is especially important.

For each demo, explain:

**What problem are we solving?**

Describe the real-world e-commerce scenario.

**Why does this technology exist?**

Explain what would be difficult without it.

**How does it work internally?**

Go beyond API usage and explain important architectural concepts.

**What should I observe?**

Provide the expected SQL results, storage changes, and metadata changes.

**What are the trade-offs?**

Explain limitations and alternative approaches.

Use accessible language suitable for an experienced Java developer learning data engineering.

Define technical terms when first introduced.

Include Mermaid architecture diagrams where useful.

Create a concise glossary of essential lakehouse terminology.

## 9. DevRel and portfolio considerations

Design the project so that it could later become:

- A public GitHub repository
- A technical blog series
- A 20–30-minute conference talk
- An interactive workshop
- A comparison of Iceberg and Delta Lake
- A foundation for future demos involving Oracle, Snowflake, Databricks, or AWS

Include a `docs/demo-script.md` with presenter instructions and a recommended live-demo sequence.

Make the demos visually interesting through SQL results, metadata inspection, and reproducible before/after examples.

## 10. Implementation instructions

**Do not generate the entire project in one enormous step.**

Work incrementally:

**Milestone 1:** Establish the repository, Docker Compose infrastructure, PostgreSQL schema, Java data generator, and working seed commands.

**Milestone 2:** Configure Spark, Iceberg, MinIO, and the JDBC catalog. Successfully ingest and query one table end-to-end.

**Milestone 3:** Ingest the remaining tables and implement analytical queries.

**Milestone 4:** Implement Iceberg feature demonstrations.

**Milestone 5:** Add Delta Lake and the comparison suite.

**Milestone 6:** Polish documentation, tests, and presenter scripts.

For each milestone:

- Implement actual files and runnable functionality.
- Execute available builds and tests.
- Verify the resulting behavior.
- Explain what was implemented.
- Document any issues or unverified functionality.
- Do not claim that something works unless it has been tested.

Start with Milestone 1, but design the architecture to support all subsequent milestones.

**Success criterion:** A developer can clone the repository, start the stack locally, generate realistic Swiss marketplace data, ingest it into Iceberg, execute meaningful analytical queries, and understand what each component contributes.