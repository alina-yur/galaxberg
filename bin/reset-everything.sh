#!/usr/bin/env bash
# DELETES ALL DATA: stops the containers, removes their volumes (PostgreSQL,
# S3 objects, Iceberg catalog) and the generated CSV files. The way to a clean
# demo slate; pipelines never do this.
source "$(dirname "$0")/lib/common.sh"

compose --profile tools down -v
run rm -rf data/seed
echo "Clean slate. Run bin/start-services.sh and bin/seed-postgres.sh to start over."
