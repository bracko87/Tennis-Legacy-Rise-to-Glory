-- Execute only after candidate migration in an isolated DB.
DO $test$
BEGIN
 IF (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RAISE EXCEPTION 'Candidate unexpectedly enabled'; END IF;
 IF (SELECT is_active FROM public.career_taxable_categories WHERE category='financial_recovery') THEN RAISE EXCEPTION 'Recovery taxable'; END IF;
 IF has_function_privilege('authenticated','private.tennis_recovery_issue_loan_v1(uuid,bigint,text,integer)','EXECUTE') OR has_function_privilege('anon','public.get_my_financial_recovery_v1()','EXECUTE') THEN RAISE EXCEPTION 'Private finance RPC exposed'; END IF;
 IF (SELECT count(*) FROM public.notification_catalog WHERE code LIKE 'finance.recovery.%' AND is_active AND default_in_app AND NOT is_user_configurable)<>17 THEN RAISE EXCEPTION 'Required notification coverage incomplete'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.career_finance_transactions'::regclass AND conname='tennis_recovery_non_taxable_v1') THEN RAISE EXCEPTION 'Tax constraint missing'; END IF;
END $test$;
