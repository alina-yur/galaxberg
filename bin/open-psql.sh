#!/usr/bin/env bash
# Opens an interactive psql shell on the marketplace database.
# Try: SELECT * FROM marketplace.orders LIMIT 5;
source "$(dirname "$0")/lib/common.sh"

compose exec postgres psql -U "$PG_USER" -d "$PG_DB"
