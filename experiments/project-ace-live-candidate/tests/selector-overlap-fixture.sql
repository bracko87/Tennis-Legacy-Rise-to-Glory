-- Disposable fixture only: never deploy. Preserve B1 selection and admission functions.
BEGIN;
DO $gate$ BEGIN
 IF inet_server_addr() IS NOT NULL OR current_setting('listen_addresses')<>'' OR to_regclass('net.fixture_requests') IS NULL OR to_regclass('public.ace_auto_fixture_clock') IS NULL
 THEN RAISE EXCEPTION 'Local selector fixture required'; END IF;
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE auto_remaining<>0)
 THEN RAISE EXCEPTION 'Drain the preceding B1 fixture before stress testing'; END IF;
END $gate$;
UPDATE ace_runtime_private.live_control SET admission_enabled=false,max_active_matches=25 WHERE id;
ALTER TABLE ace_runtime_private.live_control DROP CONSTRAINT live_control_max_active_matches_check,
 ADD CONSTRAINT live_control_max_active_matches_check CHECK(max_active_matches BETWEEN 1 AND 100);
ALTER TABLE ace_runtime_private.live_jobs DROP CONSTRAINT live_jobs_capacity_slot_check,
 ADD CONSTRAINT live_jobs_capacity_slot_check CHECK(capacity_slot BETWEEN 1 AND 100);
ALTER TABLE ace_runtime_private.live_control DROP CONSTRAINT live_control_auto_remaining_check,
 ADD CONSTRAINT live_control_auto_remaining_check CHECK(auto_remaining BETWEEN 0 AND 161);
COMMIT;
