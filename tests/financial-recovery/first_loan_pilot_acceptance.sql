-- Synthetic reproduction of the observed 230 cash / 370 overdue wage case.
-- No production player identifiers, email, or data copied. Never execute in production.
BEGIN;
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000701';
 u uuid:='00000000-0000-0000-0000-000000000702';
 s uuid:='00000000-0000-0000-0000-000000000703';
 c uuid:='00000000-0000-0000-0000-000000000704';
 v jsonb;
BEGIN
 INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous) VALUES(u,NULL,NULL,true);
 INSERT INTO public.user_language_preferences VALUES(u,'en');
 INSERT INTO public.players(id,owner_user_id,player_type,country_code) VALUES(p,u,'human','GB');
 INSERT INTO public.player_career_finance_accounts(player_id,balance) VALUES(p,230);
 INSERT INTO public.player_skills VALUES(p,60,now());
 INSERT INTO public.staff_members VALUES(s,'Synthetic','Coach','employed',p);
 INSERT INTO public.player_staff_contracts(id,player_id,staff_id,start_absolute_day,end_absolute_day,weekly_salary,status) VALUES(c,p,s,0,90,370,'active');
 INSERT INTO public.staff_financial_events(player_id,contract_id,event_type,amount,status,game_absolute_day) VALUES(p,c,'weekly_salary',370,'pending',6);
 PERFORM set_config('test.game_day','6',true);
 UPDATE private.tennis_financial_recovery_control_v1 SET enabled=true;
 PERFORM public.process_staff_weekly_salary_events_v1();
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>9860 THEN RAISE EXCEPTION 'Pilot cash must equal 9860'; END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p AND loan_no=1 AND principal_remaining=10000 AND interest_remaining=2500 AND status='active') THEN RAISE EXCEPTION 'First loan debt not recorded'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.staff_financial_events WHERE contract_id=c AND game_absolute_day=6 AND status='posted') THEN RAISE EXCEPTION 'Pending salary not settled'; END IF;
 IF (SELECT count(*) FROM public.career_finance_transactions WHERE player_id=p AND subcategory='emergency_loan_issued' AND amount=10000 AND NOT is_taxable)<>1 THEN RAISE EXCEPTION 'Loan ledger missing or taxable'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.user_notifications WHERE player_id=p AND notification_code='finance.recovery.loan_issued') THEN RAISE EXCEPTION 'Loan notification missing'; END IF;
 IF EXISTS(SELECT 1 FROM private.tennis_recovery_email_outbox_v1 WHERE user_id=u) THEN RAISE EXCEPTION 'Guest email attempted'; END IF;
 PERFORM public.process_staff_weekly_salary_events_v1();
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>9860 OR (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE player_id=p)<>1 THEN RAISE EXCEPTION 'Payroll replay changed funds or loan count'; END IF;
 -- First repayment after seven game days; repeat worker must not double charge.
 PERFORM set_config('test.game_day','13',true);
 PERFORM private.tennis_recovery_process_player_v1(p,13);
 PERFORM private.tennis_recovery_process_player_v1(p,13);
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>7360 THEN RAISE EXCEPTION 'First weekly repayment incorrect'; END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p AND loan_no=1 AND principal_remaining=8000 AND interest_remaining=2000 AND installments_paid=1) THEN RAISE EXCEPTION 'Repayment principal or interest incorrect'; END IF;
 IF EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=p AND category='financial_recovery' AND is_taxable) THEN RAISE EXCEPTION 'Pilot recovery taxed'; END IF;
END $test$;
ROLLBACK;
