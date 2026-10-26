#!/bin/bash
# Runs once, when the PostgreSQL volume is first initialised.
#
# Creates a dedicated database + role for the Iceberg JDBC catalog. Keeping
# catalog metadata out of the marketplace database makes the separation of
# concerns visible: `galaxberg` holds business data, `iceberg_catalog` holds
# only pointers to Iceberg table metadata files in object storage.
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-SQL
  CREATE ROLE iceberg LOGIN PASSWORD '${ICEBERG_CATALOG_PASSWORD}';
  CREATE DATABASE iceberg_catalog OWNER iceberg;
SQL
