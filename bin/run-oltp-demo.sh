#!/usr/bin/env bash
# Step A: everyday shop operations in PostgreSQL (order history, checkout with
# stock locking, shipping, returns, writes the database refuses). Runs in one
# transaction that is rolled back, so the data is unchanged afterwards.
source "$(dirname "$0")/lib/common.sh"

pg_sql -f /galaxberg/sql/transactional/oltp_demo.sql
