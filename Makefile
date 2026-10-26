# Galaxberg — a Swiss e-commerce lakehouse demo.
# Run `make` or `make help` to list targets.
#
# Container runtime: Podman by default. Docker users: `make <target> CONTAINER=docker`.

# bash with pipefail: a failing command inside a pipeline fails the target.
SHELL       := bash
.SHELLFLAGS := -o pipefail -c

CONTAINER ?= podman
COMPOSE   ?= $(CONTAINER) compose
SIZE      ?= medium
SEED      ?= 20241129

PG_USER ?= galaxberg
PG_DB   ?= galaxberg
PSQL     = $(COMPOSE) exec -T postgres psql -U $(PG_USER) -d $(PG_DB) -v ON_ERROR_STOP=1 -q
MAVEN_IMAGE = docker.io/library/maven:3.9.11-eclipse-temurin-21
# spark-sql prints a "Response code" header for statements without results; hide it.
SPARK_SQL   = $(COMPOSE) exec -T spark spark-sql -S
QUIET_SQL   = | sed '/^Response code$$/d'

# Silence podman's "Executing external compose provider" banner.
export PODMAN_COMPOSE_WARNING_LOGS = false

.DEFAULT_GOAL := help
.PHONY: help check-runtime up down reset ps logs \
        generator-image generate schema load seed psql oltp-demo \
        spark-image ingest inspect spark-sql \
        lakehouse-reset test test-generator test-seed test-ingest test-incremental \
        analytics iceberg-demo compare

help: ## Show this help
	@echo "Galaxberg — Swiss e-commerce lakehouse demo"
	@echo
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'
	@echo
	@echo "Variables: SIZE=small|medium|large (default medium), SEED=$(SEED), CONTAINER=podman|docker"

check-runtime:
	@$(CONTAINER) info >/dev/null 2>&1 || { \
	  echo "ERROR: cannot reach the '$(CONTAINER)' engine."; \
	  echo "  Podman on macOS: run 'podman machine start'."; \
	  echo "  Docker: start Docker Desktop, then use 'make <target> CONTAINER=docker'."; \
	  exit 1; }

# ----------------------------------------------------------------- infrastructure

up: check-runtime ## Start PostgreSQL, SeaweedFS (S3) and Spark; create buckets
	@mkdir -p data/seed
	$(COMPOSE) up -d --wait postgres seaweedfs
	@$(COMPOSE) run --rm s3-init
	$(COMPOSE) up -d --wait spark
	@echo
	@echo "PostgreSQL : localhost:5432  (db $(PG_DB), user $(PG_USER), password galaxberg)"
	@echo "S3 API     : http://localhost:8333  (access key galaxberg / galaxberg-secret)"
	@echo "Filer UI   : http://localhost:8888  (browse buckets under /buckets)"
	@echo "Spark UI   : http://localhost:4040  (only while a spark-sql job runs)"

down: ## Stop all containers (data volumes are kept)
	$(COMPOSE) --profile tools down

reset: ## Stop everything and DELETE all data (volumes + generated CSVs)
	$(COMPOSE) --profile tools down -v
	rm -rf data/seed
	@echo "Clean slate. Run 'make up seed' to start over."

ps: ## Show container status
	$(COMPOSE) ps

logs: ## Tail container logs
	$(COMPOSE) logs -f --tail=100

# ----------------------------------------------------------------- data

generator-image: check-runtime ## Build the Java 21 data generator image
	$(COMPOSE) --profile tools build generator

generate: generator-image ## Generate CSV seed data into data/seed (SIZE=small|medium|large)
	@mkdir -p data/seed
	$(COMPOSE) --profile tools run --rm generator --size $(SIZE) --seed $(SEED) --out /out

schema: ## (Re)create the marketplace schema in PostgreSQL — drops existing data
	$(PSQL) -f /galaxberg/postgres/schema/01_tables.sql

load: ## Bulk-load data/seed/*.csv into PostgreSQL (expects 'make schema' first)
	@test -f data/seed/manifest.json || { echo "ERROR: no complete dataset in data/seed. Run 'make generate' first."; exit 1; }
	$(PSQL) -f /galaxberg/postgres/seed/load.sql
	$(PSQL) -f /galaxberg/postgres/schema/02_constraints_indexes.sql
	$(PSQL) -c "ANALYZE"

seed: generate schema load test-seed ## Generate data and load it into PostgreSQL (idempotent)
	@$(PSQL) -f /galaxberg/postgres/seed/summary.sql

oltp-demo: ## Step A: everyday transactional operations in PostgreSQL (rolled back)
	$(PSQL) -f /galaxberg/sql/transactional/oltp_demo.sql

psql: ## Open an interactive psql shell on the marketplace database
	$(COMPOSE) exec postgres psql -U $(PG_USER) -d $(PG_DB)


# ----------------------------------------------------------------- lakehouse

spark-image: check-runtime ## Build the Spark 4.1 + Iceberg image
	$(COMPOSE) build spark

ingest: ## Step B: incremental upsert of marketplace.orders into Iceberg (idempotent)
	@max=$$($(PSQL) -tAc "SELECT coalesce(max(order_id), 1) FROM marketplace.orders") || { \
	  echo "ERROR: cannot read marketplace.orders. Run 'make up seed' first."; exit 1; }; \
	$(SPARK_SQL) -f /galaxberg/lakehouse/iceberg/ddl/orders.sql $(QUIET_SQL) && \
	$(SPARK_SQL) --hivevar max_order_id=$$max -f /galaxberg/lakehouse/iceberg/ingest/orders.sql $(QUIET_SQL)

inspect: ## Show the Iceberg table's files in S3, its catalog entry and metadata tables
	@echo "== Objects in s3://iceberg-warehouse/galaxberg/orders (raw storage view)"
	@$(COMPOSE) exec -T seaweedfs sh -c 'echo "fs.tree /buckets/iceberg-warehouse/galaxberg/orders" | weed shell 2>/dev/null' | grep -v '^>'
	@echo
	@echo "== The catalog entry (PostgreSQL database iceberg_catalog): just a pointer"
	@$(COMPOSE) exec -T postgres psql -U iceberg -d iceberg_catalog -c \
	  "SELECT table_namespace, table_name, metadata_location FROM iceberg_tables"
	$(SPARK_SQL) -f /galaxberg/lakehouse/iceberg/inspect/orders.sql $(QUIET_SQL)

lakehouse-reset: ## DEMO ONLY: drop all Iceberg tables and their files (pipelines never do this)
	$(SPARK_SQL) -e "DROP TABLE IF EXISTS iceberg.galaxberg.orders PURGE" $(QUIET_SQL)

spark-sql: ## Open an interactive Spark SQL shell (Iceberg catalog is the default)
	$(COMPOSE) exec spark spark-sql

# ----------------------------------------------------------------- tests

test: test-generator test-seed test-ingest ## Run all tests

test-generator: check-runtime ## Unit tests for the Java generator (runs Maven in a Java 21 container)
	$(CONTAINER) run --rm -v "$(CURDIR)/app/java-data-generator:/src" -v galaxberg-m2:/root/.m2 -w /src \
	  $(MAVEN_IMAGE) mvn -q -B test

test-seed: ## Integrity checks on the data loaded into PostgreSQL
	$(PSQL) -f /galaxberg/tests/postgres/seed_checks.sql

test-incremental: ## Change orders in PostgreSQL, check that ingest upserts exactly those (re-seeds after)
	$(MAKE) --no-print-directory ingest >/dev/null
	$(PSQL) -f /galaxberg/tests/lakehouse/incremental_changes.sql
	$(MAKE) --no-print-directory ingest | tee /dev/stderr | grep -qE '^[0-9: -]+\s4$$' || { \
	  echo "ERROR: expected ingest to pick up exactly 4 changed rows"; exit 1; }
	$(MAKE) --no-print-directory test-ingest
	$(MAKE) --no-print-directory ingest | grep -q 'no changes: nothing to commit' || { \
	  echo "ERROR: a second ingest without changes should commit nothing"; exit 1; }
	@echo "OK: incremental ingest picked up 4 changes; rerun was a no-op"
	@echo "Restoring the seeded state (PostgreSQL re-seed + Iceberg rebuild)..."
	$(MAKE) --no-print-directory seed lakehouse-reset ingest >/dev/null

test-ingest: ## Iceberg orders must match PostgreSQL row for row (run 'make ingest' first)
	$(SPARK_SQL) -f /galaxberg/tests/lakehouse/orders_checks.sql $(QUIET_SQL)

# ----------------------------------------------------------------- later milestones

analytics iceberg-demo compare:
	@echo "'make $@' is not implemented yet (Milestones 3–5). See README.md → Roadmap."; exit 1
