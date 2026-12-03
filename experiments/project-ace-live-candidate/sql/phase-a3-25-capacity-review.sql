-- Phase A3: extend the tested hard ceiling to twenty-five; retain current configured capacity.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $gate$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE admission_enabled OR max_active_matches<>10)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 THEN RAISE EXCEPTION 'Phase A3 requires a drained, disabled ten-slot runtime'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control DROP CONSTRAINT live_control_max_active_matches_check,
 ADD CONSTRAINT live_control_max_active_matches_check CHECK(max_active_matches BETWEEN 1 AND 25);
ALTER TABLE ace_runtime_private.live_jobs DROP CONSTRAINT live_jobs_capacity_slot_check,
 ADD CONSTRAINT live_jobs_capacity_slot_check CHECK(capacity_slot BETWEEN 1 AND 25);
DO $verify$ BEGIN
 IF (SELECT max_active_matches FROM ace_runtime_private.live_control WHERE id)<>10
 OR NOT EXISTS(SELECT 1 FROM pg_indexes WHERE schemaname='ace_runtime_private' AND indexname='ace_unique_active_slot')
 THEN RAISE EXCEPTION 'Phase A3 installation invariant failed'; END IF;
END $verify$;
COMMIT;
