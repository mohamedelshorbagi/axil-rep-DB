#!/usr/bin/env bash
# Applies every migration to an empty throwaway PostgreSQL, then the seed twice, then runs the
# SQL constraint tests. Needs the PostgreSQL server binaries (PGBIN) and runs as a non-root user.
# Listens on 127.0.0.1 only (works on Linux and Windows). Usage: PGBIN=/usr/lib/postgresql/18/bin tests/run_tests.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PGBIN="${PGBIN:-/usr/lib/postgresql/18/bin}"
WORK="$(mktemp -d)"
PORT="${PGPORT:-54329}"
trap '"$PGBIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

"$PGBIN/initdb" -D "$WORK/data" -A trust -U postgres -E UTF8 --locale=C >/dev/null
"$PGBIN/pg_ctl" -D "$WORK/data" -o "-p $PORT -c listen_addresses=127.0.0.1" -w -l "$WORK/log" start </dev/null >/dev/null
PSQL=("$PGBIN/psql" -X -h 127.0.0.1 -p "$PORT" -U postgres -v ON_ERROR_STOP=1 -q)

"${PSQL[@]}" -c "CREATE DATABASE axil_test" >/dev/null
DB=(-d axil_test)

echo "== migrations on an empty database"
for f in "$ROOT"/migrations/V*.sql; do echo "apply $(basename "$f")"; "${PSQL[@]}" "${DB[@]}" -f "$f" >/dev/null; done

echo "== seed, first run"
for f in "$ROOT"/seed/R__*.sql; do "${PSQL[@]}" "${DB[@]}" -f "$f" >/dev/null; done
echo "== seed, second run (must change nothing)"
BEFORE=$("${PSQL[@]}" "${DB[@]}" -At -c "SELECT (SELECT count(*) FROM role)||','||(SELECT count(*) FROM permission)||','||(SELECT count(*) FROM role_permission)")
for f in "$ROOT"/seed/R__*.sql; do "${PSQL[@]}" "${DB[@]}" -f "$f" >/dev/null; done
AFTER=$("${PSQL[@]}" "${DB[@]}" -At -c "SELECT (SELECT count(*) FROM role)||','||(SELECT count(*) FROM permission)||','||(SELECT count(*) FROM role_permission)")
[ "$BEFORE" = "$AFTER" ] && echo "PASS seed idempotent ($AFTER)" || { echo "FAIL seed not idempotent: $BEFORE vs $AFTER"; exit 1; }

echo "== constraint tests"
for t in "$ROOT"/tests/*_test.sql; do
  echo "-- $(basename "$t")"
  OUT=$("${PSQL[@]}" "${DB[@]}" -f "$t" 2>&1) || { echo "$OUT" | grep -E "PASS|FAIL|ERROR"; echo "RESULT: FAILED"; exit 1; }
  echo "$OUT" | grep -E "PASS|FAIL|ERROR" || true
  if echo "$OUT" | grep -qE "FAIL|ERROR"; then echo "RESULT: FAILED"; exit 1; fi
done
echo "RESULT: all checks passed"
