#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_safeshift}"

if ! docker inspect -f '{{.State.Running}}' "$CONTAINER" >/dev/null 2>&1; then
  echo "error: $CONTAINER is not running." >&2
  echo "Start it with: pnpm db:start" >&2
  exit 1
fi

SCRIPTS="$ROOT/supabase/scripts"
output="$(mktemp)"
trap 'rm -f "$output"' EXIT

# Runs one gate. It must exit cleanly, report no FAIL and, when a pattern is
# given, print the summary line that matches it.
run_gate() {
  local name="$1" summary="${2:-}"
  echo "==> $name"
  if ! docker exec -i "$CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
    < "$SCRIPTS/$name.sql" > "$output" 2>&1 \
    || grep -Eq '(^|[[:space:]|])FAIL([[:space:]|]|$)' <(grep -v ', 0 FAIL' "$output") \
    || { [[ -n "$summary" ]] && ! grep -Eq "$summary" "$output"; }; then
    cat "$output"
    echo "FAILED: $name" >&2
    exit 1
  fi
  if [[ -n "$summary" ]]; then grep -E "$summary" "$output" | tail -1; fi
}

# These run inside a transaction that is rolled back, so they go first: the
# phase gates below leave fixtures behind. A new gate is picked up by itself.
for file in "$SCRIPTS"/verify-*.sql; do
  name="$(basename "$file" .sql)"
  case "$name" in
    verify-phase-*|verify-production-schema) ;;
    *) run_gate "$name" ;;
  esac
done

for phase in 1 2 3 4 5 6 7 8 9; do
  run_gate "verify-phase-${phase}-schema" "PHASE ${phase} SCHEMA VERIFICATION: [0-9]+ PASS, 0 FAIL"
done

run_gate verify-phase-10-config 'PASS'
run_gate verify-production-schema

echo "All database gates passed."
