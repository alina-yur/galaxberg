# Shared settings and helpers for the scripts in bin/. Not run directly: each
# script starts with `source "$(dirname "$0")/lib/common.sh"`.
#
# Why bash scripts and not Make: the audience is Java developers, who rarely use
# Make, and macOS ships GNU Make 3.81 (2006), whose quirks once hid a failing
# test (see STATUS.md). Bash is preinstalled on macOS and Linux. The scripts are
# written for bash 3.2, the version macOS ships as /bin/bash.

# -e: stop at the first failing command. -u: an unset variable is an error.
# -o pipefail: `a | b` fails if `a` fails, not only if `b` fails. Without it,
#   `spark-sql ... | sed` would report sed's exit code (0) and hide failed tests.
set -euo pipefail

BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$BIN/.."   # the repository root, where docker-compose.yml lives

# Settings, overridable from the environment: `SIZE=small bin/seed-postgres.sh`.
CONTAINER="${CONTAINER:-podman}"  # podman | docker
SIZE="${SIZE:-medium}"            # small (10k orders) | medium (100k) | large (2M)
SEED="${SEED:-20241129}"          # fixed random seed: same seed, same data
PG_USER="${PG_USER:-galaxberg}"
PG_DB="${PG_DB:-galaxberg}"
MAVEN_IMAGE="docker.io/library/maven:3.9.11-eclipse-temurin-21"

# Silence podman's "Executing external compose provider" banner.
export PODMAN_COMPOSE_WARNING_LOGS=false

# Print a command, then run it, so readers see what each step really does.
run() { printf '\033[2m+ %s\033[0m\n' "$*" >&2; "$@"; }
fail() { echo "ERROR: $*" >&2; exit 1; }
step() { printf '\n\033[1m== %s\033[0m\n' "$*" >&2; }

compose() { run "$CONTAINER" compose "$@"; }

# SQL against the marketplace database. ON_ERROR_STOP makes psql exit non-zero
# on the first failing statement (by default it carries on).
pg_sql() { compose exec -T postgres psql -U "$PG_USER" -d "$PG_DB" -v ON_ERROR_STOP=1 -q "$@"; }

# SQL in Spark (Iceberg catalog). spark-sql prints a "Response code" header for
# statements without results; drop it. pipefail keeps spark-sql's exit code.
spark_sql() { compose exec -T spark spark-sql -S "$@" | sed '/^Response code$/d'; }

# Print a SQL template with its ${name} placeholders replaced:
#   render_sql file.sql table=orders key_match="t.order_id = s.order_id"
# Fails if a placeholder is left over, so a typo can't reach Spark half-filled.
render_sql() {
  local file="$1" sql pair name; shift
  sql="$(cat "$file")"
  for pair in "$@"; do
    name="${pair%%=*}"
    sql="${sql//"\${$name}"/${pair#*=}}"
  done
  local placeholder='\$\{[a-z_]+\}'
  if [[ "$sql" =~ $placeholder ]]; then
    fail "unfilled placeholder in $file: ${BASH_REMATCH[0]}"
  fi
  printf '%s\n' "$sql"
}

check_runtime() {
  "$CONTAINER" info >/dev/null 2>&1 || fail "cannot reach the '$CONTAINER' engine.
  Podman on macOS: run 'podman machine start'.
  Docker: start Docker Desktop, then prefix commands with CONTAINER=docker."
}
