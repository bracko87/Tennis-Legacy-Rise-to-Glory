#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
python3 - <<'PY'
import json,hashlib,pathlib
p=pathlib.Path('.')
m=json.loads((p/'release-manifest.json').read_text())
for n,h in m['worker_files'].items():
 assert hashlib.sha256((p/'worker'/n).read_bytes()).hexdigest()==h,n
print('PASS: all eight accepted worker source hashes.')
PY
for f in worker/*.cjs tests/*.cjs; do node --check "$f"; done
node tests/adapter.test.cjs
node tests/live-worker.test.cjs
PG_BIN=${PG_BIN:-/usr/lib/postgresql/17/bin}
for f in initdb pg_ctl psql; do [[ -x "$PG_BIN/$f" ]] || { echo "BLOCKED: PostgreSQL 17 binary $PG_BIN/$f unavailable"; exit 1; }; done
ROOT=$(mktemp -d "$HOME/ace49-live-candidate.XXXXXXXX")
chmod 700 "$ROOT"; mkdir "$ROOT/socket"; touch "$ROOT/empty.pgpass";chmod 600 "$ROOT/empty.pgpass"
export PGHOST="$ROOT/socket" PGPORT=55439 PGDATABASE=postgres PGUSER=postgres
unset PGPASSWORD PGHOSTADDR PGSERVICE PGSERVICEFILE PGOPTIONS PGSSLMODE PGSSLROOTCERT
export PGPASSFILE="$ROOT/empty.pgpass" ACE_LOCAL_PSQL="$PG_BIN/psql"
cleanup(){ "$PG_BIN/pg_ctl" -D "$ROOT/db" -m fast stop >/dev/null 2>&1 || true; echo "Evidence: $ROOT"; }
trap cleanup EXIT
"$PG_BIN/initdb" -D "$ROOT/db" -U postgres -A trust --no-locale --encoding=UTF8 > "$ROOT/initdb.log"
"$PG_BIN/pg_ctl" -D "$ROOT/db" -l "$ROOT/server.log" -o "-c listen_addresses='' -c unix_socket_directories='$ROOT/socket' -p 55439 -c max_connections=160" -w start >/dev/null
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/fixture.sql -f tests/archived-core.sql -f tests/production-replay-triggers.sql -f sql/stage-runtime-review.sql -f sql/attach-routing-review.sql > "$ROOT/setup.log"
echo 'PASS: inert staging and separate disabled routing attachment accepted.'
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/hosted-net-fixture.sql -f sql/hosted-ticket-review.sql >> "$ROOT/setup.log"
node tests/hosted-ticket.test.cjs
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/insights-fixture.sql -f sql/live-insights-review.sql >> "$ROOT/setup.log"
node tests/live-sql.test.cjs | tee "$ROOT/results.json"
echo 'PASS: isolated live canary routing and finalization review; no production action.'
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f sql/phase-a-capacity-review.sql >> "$ROOT/setup.log"
node tests/phase-a-concurrency.test.cjs | tee "$ROOT/phase-a-results.json"
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f sql/phase-a2-ten-capacity-review.sql >> "$ROOT/setup.log"
node tests/phase-a-concurrency.test.cjs 10 | tee "$ROOT/phase-a2-results.json"
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f sql/phase-a3-25-capacity-review.sql >> "$ROOT/setup.log"
node tests/phase-a-concurrency.test.cjs 25 | tee "$ROOT/phase-a3-results.json"
if [[ "${ACE_CAPACITY_STRESS_ONLY:-0}" == 1 ]]; then
  "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/stress-50-fixture.sql >> "$ROOT/setup.log"
  node tests/phase-a-concurrency.test.cjs 50 | tee "$ROOT/stress-50-results.json"
  "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/stress-100-fixture.sql >> "$ROOT/setup.log"
  node tests/phase-a-concurrency.test.cjs 100 | tee "$ROOT/stress-100-results.json"
  exit 0
fi
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/auto-selection-fixture.sql -f sql/phase-b-auto-selection-review.sql >> "$ROOT/setup.log"
node tests/auto-selection.test.cjs | tee "$ROOT/phase-b-results.json"
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/selector-overlap-fixture.sql >> "$ROOT/setup.log"
node tests/selector-overlap.test.cjs | tee "$ROOT/selector-overlap-results.json"

# Preserve the original B1 fixture acceptance and run higher capacity in a second disposable database.
"$PG_BIN/pg_ctl" -D "$ROOT/db" -m fast stop >/dev/null
ACE_CAPACITY_STRESS_ONLY=1 bash ./verify.sh
