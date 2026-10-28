#!/usr/bin/env bash
# DEMO ONLY: drops the Iceberg tables and deletes their files (PURGE), leaving
# PostgreSQL untouched. The next ingest-to-iceberg.sh then does a full load.
# Pipelines never drop tables: that would erase history and break readers.
source "$(dirname "$0")/lib/common.sh"

spark_sql -e "DROP TABLE IF EXISTS iceberg.galaxberg.orders PURGE"
