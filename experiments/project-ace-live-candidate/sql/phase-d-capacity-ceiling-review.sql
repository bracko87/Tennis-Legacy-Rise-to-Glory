-- Phase D capacity ceiling: operator-reviewed installation, no activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
SELECT pg_advisory_xact_lock(171106,20261117);
DO $gate$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND auto_remaining=0 AND max_active_matches=25)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_coaching)
 THEN RAISE EXCEPTION 'Phase D requires a drained disabled 25-slot runtime with exhausted budget'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control DROP CONSTRAINT live_control_max_active_matches_check,
 ADD CONSTRAINT live_control_max_active_matches_check CHECK(max_active_matches BETWEEN 1 AND 100);
ALTER TABLE ace_runtime_private.live_jobs DROP CONSTRAINT live_jobs_capacity_slot_check,
 ADD CONSTRAINT live_jobs_capacity_slot_check CHECK(capacity_slot BETWEEN 1 AND 100);
ALTER TABLE ace_runtime_private.live_control DROP CONSTRAINT live_control_auto_remaining_check,
 ADD CONSTRAINT live_control_auto_remaining_check CHECK(auto_remaining BETWEEN 0 AND 100);
DO $verify$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND auto_remaining=0 AND max_active_matches=25)
 OR NOT EXISTS(SELECT 1 FROM pg_indexes WHERE schemaname='ace_runtime_private' AND indexname='ace_unique_active_slot')
 OR EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_function_privilege(r,'ace_runtime_private.auto_select_tick()','EXECUTE') OR has_function_privilege(r,'ace_runtime_private.auto_eligible(uuid)','EXECUTE'))
 THEN RAISE EXCEPTION 'Capacity installation invariant failed'; END IF;
END $verify$;
COMMIT;
