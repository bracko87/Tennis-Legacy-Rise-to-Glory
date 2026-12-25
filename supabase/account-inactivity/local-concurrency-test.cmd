@echo off
setlocal
set "PGSSLMODE="
set "PGDATABASE=tennis_inactivity_test"
set "PGHOST=localhost"
set "PGPORT=5432"
set "PGUSER=postgres"
echo Open a second CMD window and run the following command first:
echo psql -v ON_ERROR_STOP=1 -c "BEGIN; SELECT pg_advisory_xact_lock(hashtextextended('tennis-retirement:00000000-0000-0000-0000-000000000001',0)); SELECT pg_sleep(60); ROLLBACK;"
echo Run it with the same local connection settings.
echo Once the lock is acquired, press any key here.
pause >nul
psql -v ON_ERROR_STOP=1 -c "DO $$ BEGIN IF pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:00000000-0000-0000-0000-000000000001',0)) THEN RAISE EXCEPTION 'Expected busy account'; END IF; IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:00000000-0000-0000-0000-000000000002',0)) THEN RAISE EXCEPTION 'Unrelated account blocked'; END IF; END $$; SELECT 'PASS: busy account skipped, unrelated account available' AS result;"
if errorlevel 1 exit /b 1
endlocal
