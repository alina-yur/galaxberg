#!/usr/bin/env bash
# Opens an interactive Spark SQL shell. The Iceberg catalog is the default,
# so `SELECT count(*) FROM galaxberg.orders;` works directly.
source "$(dirname "$0")/lib/common.sh"

compose exec spark spark-sql
