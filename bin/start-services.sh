#!/usr/bin/env bash
# Starts PostgreSQL, SeaweedFS (local S3) and Spark, waits until each is healthy,
# and creates the S3 buckets. Builds the Spark image on first use. Safe to rerun.
source "$(dirname "$0")/lib/common.sh"

check_runtime
mkdir -p data/seed
compose up -d --wait postgres seaweedfs
compose run --rm s3-init
compose up -d --wait spark
cat <<INFO

PostgreSQL : localhost:5432  (db $PG_DB, user $PG_USER, password galaxberg)
S3 API     : http://localhost:8333  (access key galaxberg / galaxberg-secret)
Filer UI   : http://localhost:8888  (browse buckets under /buckets)
Spark UI   : http://localhost:4040  (only while a spark-sql job runs)
INFO
