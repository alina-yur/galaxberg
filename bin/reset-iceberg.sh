#!/usr/bin/env bash
# DEMO ONLY: drops all Iceberg tables and deletes their files (PURGE), leaving
# PostgreSQL untouched. The next ingest-to-iceberg.sh then does a full load.
# Pipelines never drop tables: that would erase history and break readers.
source "$(dirname "$0")/lib/common.sh"
source "$BIN/lib/tables.sh"

sql=""
while read -r table _; do
  if [ -n "$table" ]; then sql+="DROP TABLE IF EXISTS iceberg.galaxberg.$table PURGE;"$'\n'; fi
done <<<"$TABLES"
compose exec -T spark spark-sql -S -f /dev/stdin <<<"$sql" | sed '/^Response code$/d'
