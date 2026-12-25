BEGIN;
SELECT pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:00000000-0000-0000-0000-000000000001',0)) AS acquired \gset
\if :acquired
SELECT pg_sleep(3);
\else
DO $$ BEGIN IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:00000000-0000-0000-0000-000000000002',0)) THEN RAISE EXCEPTION 'Unrelated account blocked'; END IF; RAISE NOTICE 'PASS: busy account skipped, unrelated account available'; END $$;
\endif
ROLLBACK;
