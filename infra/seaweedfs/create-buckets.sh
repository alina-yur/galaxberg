#!/bin/sh
# Creates the lakehouse buckets in SeaweedFS. Safe to run repeatedly.
#   iceberg-warehouse : Iceberg tables (Milestone 2+)
#   delta-warehouse   : Delta Lake tables (Milestone 5)
set -eu

MASTER="${SEAWEED_MASTER:-seaweedfs:9333}"

existing=$(echo "s3.bucket.list" | weed shell -master="$MASTER" 2>/dev/null || true)

for bucket in iceberg-warehouse delta-warehouse; do
  if echo "$existing" | grep -q "^  $bucket"; then
    echo "bucket exists: $bucket"
  else
    echo "s3.bucket.create -name $bucket" | weed shell -master="$MASTER" >/dev/null
    echo "bucket created: $bucket"
  fi
done

echo "s3.bucket.list" | weed shell -master="$MASTER"
