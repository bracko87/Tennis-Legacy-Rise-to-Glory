BEGIN;
SELECT pg_try_advisory_xact_lock_shared(hashtextextended('tennis-retirement:fixture',0)) AS acquired \gset
\if :acquired
SELECT pg_sleep(2);
DO $$ BEGIN
 IF pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:fixture',0)) THEN
 RAISE EXCEPTION 'Expected concurrent shared holder';
 END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:unrelated:'||pg_backend_pid()::text,0)) THEN
 RAISE EXCEPTION 'Unrelated account blocked';
 END IF;
 RAISE NOTICE 'PASS: shared presence blocks exclusive retirement';
END $$;
SELECT pg_sleep(2);
\else
DO $$ BEGIN RAISE EXCEPTION 'Shared lock unexpectedly unavailable'; END $$;
\endif
ROLLBACK;
