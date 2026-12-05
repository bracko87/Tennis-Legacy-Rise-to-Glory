-- Operational hotfix applied to the live database on 2026-12-05.
-- Supabase migration version: 20261205084620.
-- Keep outside the generic migrations: this requires the separately installed
-- Ace runtime and both pre-existing scheduled jobs. Review before reapplying.
-- Incident: reserved singles matches remained scheduled while both minute
-- jobs competed for the same advisory lock. Serialize them in one transaction.
-- Keep the standalone selector inactive for operator-controlled rollback.
DO $migration$
DECLARE replay_id bigint; selector_id bigint;
BEGIN
 SELECT jobid INTO STRICT replay_id FROM cron.job WHERE jobname='tennis-match-replay-clock-v1' AND active;
 SELECT jobid INTO STRICT selector_id FROM cron.job WHERE jobname='ace-auto-select-tick' AND active;
 PERFORM cron.alter_job(job_id := replay_id, command := $job$
DO $tick$
BEGIN
 IF (SELECT speed_multiplier FROM public.get_game_clock_v1()) > 0
    AND NOT (SELECT is_paused FROM public.game_clock WHERE id=1) THEN
   PERFORM pg_advisory_xact_lock(171106,20261117);
   PERFORM ace_runtime_private.auto_select_tick();
   PERFORM public.process_match_replay_clock_v1();
 END IF;
END
$tick$;
$job$);
 PERFORM cron.alter_job(job_id := selector_id, active := false);
END
$migration$;

-- Post-deployment verification (read-only):
-- SELECT jobname, active, schedule, command FROM cron.job
-- WHERE jobname IN ('ace-auto-select-tick','tennis-match-replay-clock-v1');
-- Confirm a successful execution of the NEW command in cron.job_run_details,
-- current live-job revisions advancing, and zero overdue singles in watchdog.
-- Do not restore the competing schedules without separate review.
