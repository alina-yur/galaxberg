# Working on Galaxberg

Instructions for anyone (human or AI agent) changing this repository. The full original brief is in
[initial-prompt.md](initial-prompt.md); current progress is in [STATUS.md](STATUS.md).

## The bar: presentable and defensible

Galaxberg is a portfolio project. It will be shown in **job interviews**, conference talks, blog posts and
workshops, potentially to engineers from **Snowflake, Databricks, AWS** and the Apache Iceberg / Delta communities.
Every file must survive an expert asking "why did you do it this way?".

- **Production best practices by default.** If a shortcut is taken for the demo, say so in a comment, explain
  what production would do instead, and keep it out of the core pipeline. Example: ingestion uses declared DDL
  and an idempotent `MERGE`, never `DROP TABLE` + CTAS; a clean demo slate comes from `bin/reset-everything.sh`.
- **Every decision has a written reason.** Record it in the README's decision log (and STATUS.md while a
  milestone is in progress). "It worked" is not a reason; trade-offs and rejected alternatives are.
- **No unverified claims.** Do not claim something works, is faster, or behaves a certain way unless it was
  run and observed. Benchmark numbers come only from actual runs, with hardware and method stated. When
  something is unverified, label it as such.
- **Vendor-neutral and fair.** Do not present one format or vendor as universally better. Separate what the
  open format specifies from what a vendor adds on top.
- **Correct terminology.** Use the terms the Iceberg/Spark/Delta docs use (snapshot, manifest, manifest list,
  catalog, copy-on-write, merge-on-read, ...). Define each term the first time it appears in user-facing docs.

## Audience, including the project owner

Experienced Java developers who are **completely new** to data engineering. That includes the person building
this project, who is learning the domain while building it. Write for them everywhere: in docs, in code
comments, **and in chat/progress messages to the owner**.

- **Assume no prior knowledge** of Spark, Iceberg, Parquet, catalogs, lakehouses or data-warehouse jargon.
- **Define every term the first time it appears** in a file or message, in one plain sentence ("a *snapshot*
  is a saved version of the whole table, like a Git commit").
- **Explain why before how.** What problem does this step solve? What would go wrong without it?
- **Use Java analogies**: a catalog is like a JNDI registry, a snapshot like a Git commit or an immutable
  object, an Iceberg commit like an `AtomicReference.compareAndSet`, Spark like a parallel `Stream` that runs
  on many machines, Parquet like a column-oriented serialization format.
- **Teach along the way.** Every milestone should leave the owner able to explain what was built and why,
  in their own words, in an interview. When reporting progress, include a short "what this means" recap.
- Avoid unexplained abbreviations (CTAS, CoW/MoR, CDC, OLTP/OLAP...): spell them out and explain them.

## Technical ground rules

- **Pinned versions only**, verified to exist and to work together before pinning (record checksums for
  downloaded jars). Current stack: PostgreSQL 17.6, SeaweedFS 4.48, Spark 4.1.3, Iceberg 1.12.0, Java 21.
- **Java 21**, also for Spark: Spark 4.1 does not start on Java 25 (Hadoop's `Subject.getSubject` call).
- **SQL first** for transformations and analytics; Java where application logic helps; avoid Python.
- **No frameworks or infrastructure beyond the brief**: no Kubernetes, Kafka, Flink, Trino or GUI frontend.
  No Spring unless a milestone needs a long-running service.
- **Reproducible and idempotent**: deterministic data (fixed seed), `bin/` scripts that can be rerun safely,
  demos that leave the seeded data unchanged or say clearly what they change.
- **Runs locally** with Podman (default) or Docker, without cloud accounts or paid services.

## Definition of done for a change

1. It runs: the relevant `bin/` scripts were run, ideally from `bin/reset-everything.sh` for pipeline changes.
2. It is tested: `bin/run-tests.sh` passes, and new behaviour has a check that fails when it breaks.
3. It is explained: comments in the SQL/Java say why, and README/STATUS reflect what changed and what is
   still unverified.
