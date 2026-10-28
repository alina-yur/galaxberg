#!/usr/bin/env bash
# Shows what an Iceberg table really is, layer by layer: the raw files in S3,
# the catalog's one-row pointer, and Iceberg's metadata tables (snapshots,
# manifests, partitions, data files with min/max statistics). Read-only.
source "$(dirname "$0")/lib/common.sh"

step "Objects in s3://iceberg-warehouse/galaxberg/orders (raw storage view)"
compose exec -T seaweedfs sh -c 'echo "fs.tree /buckets/iceberg-warehouse/galaxberg/orders" | weed shell 2>/dev/null' |
  grep -v '^>'
step "The catalog entry (PostgreSQL database iceberg_catalog): just a pointer"
compose exec -T postgres psql -U iceberg -d iceberg_catalog -c \
  "SELECT table_namespace, table_name, metadata_location FROM iceberg_tables"
step "Iceberg metadata tables"
spark_sql -f /galaxberg/lakehouse/iceberg/inspect/orders.sql
