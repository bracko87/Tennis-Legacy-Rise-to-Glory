-- DISPOSABLE FIXTURE ONLY. Never apply this to the game database.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $gate$ BEGIN
 IF inet_server_addr() IS NOT NULL OR current_setting('listen_addresses')<>'' OR to_regclass('net.fixture_requests') IS NULL
 THEN RAISE EXCEPTION 'This capacity stress test requires the isolated Unix-socket fixture'; END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND max_active_matches=50)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 THEN RAISE EXCEPTION 'Stress test requires a drained disabled 50-slot fixture'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control DROP CONSTRAINT live_control_max_active_matches_check,
 ADD CONSTRAINT live_control_max_active_matches_check CHECK(max_active_matches BETWEEN 1 AND 100);
ALTER TABLE ace_runtime_private.live_jobs DROP CONSTRAINT live_jobs_capacity_slot_check,
 ADD CONSTRAINT live_jobs_capacity_slot_check CHECK(capacity_slot BETWEEN 1 AND 100);
COMMIT;
