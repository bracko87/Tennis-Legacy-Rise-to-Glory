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
node --test tests/rebalance-v2.test.cjs
node tests/adapter.test.cjs
node tests/live-worker.test.cjs
node tests/coaching-outcome.test.cjs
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
# Run each review scenario in its own disposable database via CI matrix.
if [[ "${ACE_SCENARIO:-continuous}" == stress ]]; then
  "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/stress-50-fixture.sql >> "$ROOT/setup.log"
  node tests/phase-a-concurrency.test.cjs 50 | tee "$ROOT/stress-50-results.json"
  "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/stress-100-fixture.sql >> "$ROOT/setup.log"
  node tests/phase-a-concurrency.test.cjs 100 --paced | tee "$ROOT/stress-100-paced-results.json"
  exit 0
fi
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/auto-selection-fixture.sql -f sql/phase-b-auto-selection-review.sql >> "$ROOT/setup.log"
node tests/auto-selection.test.cjs | tee "$ROOT/phase-b-results.json"

case "${ACE_SCENARIO:-continuous}" in
  human)
    "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -c "UPDATE ace_runtime_private.live_control SET admission_enabled=false,max_active_matches=25" >> "$ROOT/setup.log"
    "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f sql/phase-b3-human-selection-review.sql >> "$ROOT/setup.log"
    node tests/human-auto-selection.test.cjs | tee "$ROOT/phase-b3-results.json"
    exit 0;;
  overlap)
    "$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f tests/selector-overlap-fixture.sql >> "$ROOT/setup.log"
    node tests/selector-overlap.test.cjs | tee "$ROOT/selector-overlap-results.json"
    exit 0;;
  continuous) ;;
  *) echo "Unknown Ace scenario";exit 1;;
esac
# The capacity candidate is separate from the stress fixtures. Exercise its exact
# production gate after the completed finite B1 fixture, with no external worker.
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -c "UPDATE ace_runtime_private.live_control SET admission_enabled=false,max_active_matches=25 WHERE id" >> "$ROOT/setup.log"
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f sql/phase-d-capacity-ceiling-review.sql >> "$ROOT/setup.log"
"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 <<'SQL' >> "$ROOT/setup.log"
BEGIN;
DO $test$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND auto_remaining=0 AND max_active_matches=25) THEN RAISE EXCEPTION 'Installation activated capacity'; END IF;
 UPDATE ace_runtime_private.live_control SET max_active_matches=50,auto_remaining=50 WHERE id;
 UPDATE ace_runtime_private.live_control SET max_active_matches=100,auto_remaining=100 WHERE id;
 BEGIN
  UPDATE ace_runtime_private.live_control SET max_active_matches=101 WHERE id;
  RAISE EXCEPTION 'Cap 101 accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  UPDATE ace_runtime_private.live_control SET auto_remaining=101 WHERE id;
  RAISE EXCEPTION 'Budget 101 accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $test$;
ROLLBACK;
SQL
echo 'PASS: exact Phase D capacity candidate installed inert; 50/100 permitted, 101 rejected, configured capacity remains 25.'

"$ACE_LOCAL_PSQL" -X -v ON_ERROR_STOP=1 -f sql/phase-b3-human-selection-review.sql -f sql/phase-d-continuous-selection-review.sql >> "$ROOT/setup.log"
node tests/continuous-auto-selection.test.cjs | tee "$ROOT/phase-d-continuous-results.json"
