-- Read-only production preflight. No activation.
SELECT
 (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) AS global_enabled,
 (SELECT count(*) FROM private.tennis_recovery_pilot_v1 WHERE enabled) AS pilot_enrolled,
 (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE status='active') AS active_loans,
 (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE loan_no=3 AND status='active') AS active_third_loans;
SELECT p.oid::regprocedure::text AS function_name,
 has_function_privilege('authenticated',p.oid,'execute') AS authenticated_execute,
 has_function_privilege('anon',p.oid,'execute') AS anonymous_execute
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public' AND p.proname IN
 ('post_career_finance_transaction_v1','post_tournament_hotel_night_v1','process_tournament_hotel_day_v1','process_human_finance_to_current_day_v1');
SELECT jobname,schedule,active,command FROM cron.job
WHERE jobname IN ('tennis-financial-recovery-pilot-v1','process-human-finance-hourly-v1');
