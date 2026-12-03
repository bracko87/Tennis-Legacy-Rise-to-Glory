# N03-O — rollback-only full-schema rehearsal

N03-N CI 47075185966 (14/14) and website release 47075185478 (3/3) passed, including versioned model protocol. Supabase branch listing still shows only main. Seven deployed function body fingerprints checked read-only on 2026-12-03. No full schema export is available in this environment.

## Local operator handoff
Use a dedicated local PostgreSQL 17 / Supabase instance (not a forwarded production connection). A full schema-only export including Ace and dependency schemas must be restored locally first, without user/account/game records. Follow the existing Helios schema-only export guidance in docs/HELIOS_LOCAL_GUEST_TEST_SETUP.md, adapted to include ace_runtime_private and other required dependencies; inspect the current CLI help, do not export data or store the dump in GitHub. Disable outbound network, cron and hosted callbacks before restoring; do not share credentials. Use the fixed database name ace_doubles_rehearsal. Existing Ace must be disabled and have no live jobs. In the verified local database only, create:
```sql
CREATE SCHEMA ace_rehearsal_local;
CREATE TABLE ace_rehearsal_local.marker(purpose text PRIMARY KEY);
INSERT INTO ace_rehearsal_local.marker VALUES('schema-only rollback rehearsal');
```
From the checked-out review branch in the repo root, with Node 22 and psql on PATH, run:
```sh
node experiments/ace-doubles-d01/rehearse-installation.mjs 55433
```
Replace 55433 with the actual isolated local port. Provide local credentials via the local environment, never a production password. The launcher fixes host to TCP loopback and database name, clears inherited PG connection overrides except the explicitly supplied PGPASSWORD. It cannot prove a loopback port is not a tunnel; operator verification is mandatory. The script refuses populated databases, missing marker, existing candidate schema, active cron, changed baseline fingerprints or failed 133-check preflight.

The rehearsal attaches the ten review scripts in one transaction, preserves existing production-shaped career and ranking functions/triggers rather than applying test substitutes, confirms disabled empty controls and core grants, then always rolls back and verifies baseline fingerprints and absence of candidate objects. It never simulates matches or retains an installation. If an error occurs, stop and retain the first error; do not change production or bypass a safety gate. On disconnect PostgreSQL rolls back uncommitted changes. This is a DDL rehearsal, not proof of correct runtime behavior or complete schema restoration. Function body fingerprints are drift checks, not a complete schema signature. The empty-database guard smoke test is separate and cannot certify the full attachment. A committed installation and actual scheduler/worker/cancellation, real career and browser pilot require a separate reviewed local-only step. No production modification; CI pending.
