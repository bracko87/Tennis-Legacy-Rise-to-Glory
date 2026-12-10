-- Read-only contract checks; behavioral fixture should run in an isolated test database.
DO $test$
DECLARE v_def text:=pg_get_functiondef('public.process_staff_weekly_salary_events_v1()'::regprocedure);
BEGIN
 IF v_def NOT LIKE '%FOR UPDATE%' OR v_def NOT LIKE '%v_balance<c.weekly_salary%' OR v_def NOT LIKE '%''pending''%' OR v_def NOT LIKE '%''already_posted''%' THEN RAISE EXCEPTION 'Missing salary safeguard'; END IF;
 IF has_function_privilege('anon','public.process_staff_weekly_salary_events_v1()','EXECUTE') OR has_function_privilege('authenticated','public.process_staff_weekly_salary_events_v1()','EXECUTE') THEN RAISE EXCEPTION 'Internal salary RPC exposed'; END IF;
 IF EXISTS(SELECT 1 FROM public.player_career_finance_accounts WHERE balance<0) THEN RAISE EXCEPTION 'Negative balance'; END IF;
END $test$;
