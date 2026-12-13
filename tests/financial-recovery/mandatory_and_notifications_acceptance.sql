-- Full candidate adapter tests. All accounts, assets and emails are fictitious.
BEGIN;
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000401'; u uuid:='00000000-0000-0000-0000-000000000501';
 q uuid:='00000000-0000-0000-0000-000000000402'; gu uuid:='00000000-0000-0000-0000-000000000502';
 c uuid:='00000000-0000-0000-0000-000000000403'; cu uuid:='00000000-0000-0000-0000-000000000503';
 comp uuid:='00000000-0000-0000-0000-000000000601'; leg uuid:='00000000-0000-0000-0000-000000000602';
 staff uuid:='00000000-0000-0000-0000-000000000603'; contract uuid:='00000000-0000-0000-0000-000000000604';
 v jsonb; j record; j2 record; n integer;
BEGIN
 INSERT INTO auth.users VALUES(u,'registered@example.invalid',now(),false),(gu,NULL,NULL,true),(cu,'unconfirmed@example.invalid',NULL,false);
 INSERT INTO public.user_language_preferences VALUES(u,'de'),(gu,'sr'),(cu,'pt');
 INSERT INTO public.players(id,owner_user_id,player_type,country_code) VALUES(p,u,'human','DE'),(q,gu,'human','RS'),(c,cu,'human','BR');
 INSERT INTO public.player_career_finance_accounts(player_id,balance) VALUES(p,0),(q,0),(c,0);
 UPDATE private.tennis_financial_recovery_control_v1 SET enabled=true;
 PERFORM set_config('test.game_day','0',true);
 -- Required expense is accrued, not marked paid, when one loan is insufficient.
 v:=private.tennis_recovery_charge_mandatory_v1(q,-12000,'hotel','tournament_hotel','Test hotel','tournament',comp::text,'hotel:large',jsonb_build_object('competition_id',comp),true,0);
 IF v->>'status'<>'pending' OR EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=q AND idempotency_key='hotel:large') THEN RAISE EXCEPTION 'Unpaid expense falsely posted'; END IF;
 v:=private.tennis_recovery_charge_mandatory_v1(q,-12000,'hotel','tournament_hotel','Test hotel','tournament',comp::text,'hotel:large',jsonb_build_object('competition_id',comp),true,0);
 IF (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE player_id=q)<>1 THEN RAISE EXCEPTION 'Same-day replay issued extra loan'; END IF;
 PERFORM set_config('test.game_day','1',true);
 PERFORM private.tennis_recovery_settle_obligations_v1(q,1);
 IF NOT EXISTS(SELECT 1 FROM private.tennis_mandatory_obligations_v1 WHERE player_id=q AND obligation_key='hotel:large' AND status='posted' AND finance_transaction_id IS NOT NULL AND paid_day=1) THEN RAISE EXCEPTION 'Mandatory arrears not settled'; END IF;
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=q)<>8000 THEN RAISE EXCEPTION 'Incorrect expense cash'; END IF;
 -- Cancellation refunds a paid expense once.
 v:=public.refund_tournament_cancellation_costs_v1(q,comp,'test');
 IF (v->>'refunded_amount')::bigint<>12000 THEN RAISE EXCEPTION 'Paid expense refund incorrect'; END IF;
 v:=public.refund_tournament_cancellation_costs_v1(q,comp,'test');
 IF (v->>'refunded_amount')::bigint<>0 THEN RAISE EXCEPTION 'Duplicate refund'; END IF;
 -- An unpaid expense is cancelled without issuing a cash refund.
 v:=private.tennis_recovery_charge_mandatory_v1(c,-15000,'hotel','tournament_hotel','Test hotel','tournament',comp::text,'hotel:unpaid',jsonb_build_object('competition_id',comp),true,1);
 IF v->>'status'<>'pending' THEN RAISE EXCEPTION 'Expected pending hotel'; END IF;
 v:=public.refund_tournament_cancellation_costs_v1(c,comp,'test');
 IF (v->>'refunded_amount')::bigint<>0 OR NOT EXISTS(SELECT 1 FROM private.tennis_mandatory_obligations_v1 WHERE player_id=c AND obligation_key='hotel:unpaid' AND status='cancelled') THEN RAISE EXCEPTION 'Cancellation minted money or kept claim'; END IF;
 -- Future cancelled travel claims never produce a second debit.
 INSERT INTO public.player_travel_legs(id,player_id,status,departure_absolute_day,estimated_cost,purpose,source_location_type) VALUES(leg,c,'planned',5,30000,'tournament','home');
 INSERT INTO private.tennis_mandatory_obligations_v1(player_id,obligation_key,amount,category,subcategory,description,source_type,source_id,due_day) VALUES(c,'travel:unused',30000,'travel','tournament','Test travel','travel_leg',leg::text,5);
 UPDATE public.player_travel_legs SET status='cancelled' WHERE id=leg;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_mandatory_obligations_v1 WHERE player_id=c AND obligation_key='travel:unused' AND status='cancelled') THEN RAISE EXCEPTION 'Cancelled travel debt retained'; END IF;
 -- Three loans and no concurrent weekly repayments. Third loan email for registered user only.
 FOR n IN 1..3 LOOP
   PERFORM private.tennis_recovery_cover_v1(p,100,'test-loan:'||n,n);
   PERFORM public.post_career_finance_transaction_v1(p,-10000,'staff','weekly_salary','Expense','test',n::text,'expense:'||n,'{}',true,n);
 END LOOP;
 IF (SELECT count(*) FROM private.tennis_recovery_email_outbox_v1 WHERE user_id=u)<>1 OR NOT EXISTS(SELECT 1 FROM private.tennis_recovery_email_outbox_v1 WHERE user_id=u AND locale='de' AND subject='Letzter Notkredit') THEN RAISE EXCEPTION 'Localized critical email not queued'; END IF;
 PERFORM private.tennis_recovery_notify_v1(p,'loan_final','loan:3',jsonb_build_object('loan_no',3));
 IF (SELECT count(*) FROM private.tennis_recovery_email_outbox_v1 WHERE user_id=u)<>1 THEN RAISE EXCEPTION 'Duplicate critical email'; END IF;
 PERFORM private.tennis_recovery_notify_v1(q,'loan_final','guest-test','{}');
 IF EXISTS(SELECT 1 FROM private.tennis_recovery_email_outbox_v1 WHERE user_id=gu) OR NOT EXISTS(SELECT 1 FROM public.user_notifications WHERE user_id=gu AND notification_code='finance.recovery.loan_final') THEN RAISE EXCEPTION 'Guest notification incorrect'; END IF;
 SELECT * INTO j FROM public.claim_tennis_recovery_emails_v1(10);
 IF j.job_id IS NULL OR j.recipient_email<>'registered@example.invalid' THEN RAISE EXCEPTION 'Email lease missing'; END IF;
 IF EXISTS(SELECT 1 FROM public.claim_tennis_recovery_emails_v1(10)) THEN RAISE EXCEPTION 'Email leased twice'; END IF;
 IF public.finish_tennis_recovery_email_v1(j.job_id,gen_random_uuid(),true,'test','') THEN RAISE EXCEPTION 'Incorrect lease accepted'; END IF;
 IF NOT public.finish_tennis_recovery_email_v1(j.job_id,j.lease_id,false,NULL,'synthetic_retry') THEN RAISE EXCEPTION 'Failed email not requeued'; END IF;
 UPDATE private.tennis_recovery_email_outbox_v1 SET next_attempt_at=now()-interval '1 second' WHERE id=j.job_id;
 SELECT * INTO j2 FROM public.claim_tennis_recovery_emails_v1(10);
 IF j2.job_id IS DISTINCT FROM j.job_id OR j2.attempt_no<>2 THEN RAISE EXCEPTION 'Retry did not preserve stable job identity'; END IF;
 IF NOT public.finish_tennis_recovery_email_v1(j2.job_id,j2.lease_id,true,'synthetic-provider',NULL) THEN RAISE EXCEPTION 'Email completion failed'; END IF;
 IF has_function_privilege('authenticated','public.claim_tennis_recovery_emails_v1(integer)','EXECUTE') OR has_function_privilege('anon','public.finish_tennis_recovery_email_v1(uuid,uuid,boolean,text,text)','EXECUTE') THEN RAISE EXCEPTION 'Email PII RPC exposed'; END IF;
 -- Warning before payment, no loan on a forecast.
 INSERT INTO public.staff_members VALUES(staff,'Test','Coach','employed',c);
 INSERT INTO public.player_staff_contracts(id,player_id,staff_id,start_absolute_day,end_absolute_day,weekly_salary,status) VALUES(contract,c,staff,0,90,12000,'active');
 PERFORM private.tennis_recovery_warn_upcoming_v1(c,4);
 PERFORM private.tennis_recovery_warn_upcoming_v1(c,4);
 IF (SELECT count(*) FROM public.user_notifications WHERE player_id=c AND notification_code='finance.recovery.upcoming_shortfall')<>1 OR (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE player_id=c)<>1 THEN RAISE EXCEPTION 'Advance warning or deduplication wrong'; END IF;
 -- Force no-asset bankruptcy while assessing a real ordinary tax period.
 PERFORM public.post_career_finance_transaction_v1(p,10000,'prize_money','test','Prize','test','p','taxable-prize','{}',true,1);
 PERFORM public.post_career_finance_transaction_v1(p,-10000,'staff','weekly_salary','Expense','test','p','taxable-expense','{}',true,1);
 PERFORM set_config('test.game_day','31',true);
 PERFORM public.process_due_career_tax_v1(p,31);
 IF NOT EXISTS(SELECT 1 FROM public.career_tax_periods WHERE player_id=p AND month=1 AND tax_amount=1800 AND settled_absolute_day IS NULL AND transaction_id IS NULL) THEN RAISE EXCEPTION 'Unpaid tax falsely settled or tax calculation wrong'; END IF;
 PERFORM public.post_career_finance_transaction_v1(p,5000,'prize_money','test','Prize','test','p','new-prize','{}',true,31);
 PERFORM private.tennis_recovery_settle_obligations_v1(p,31);
 IF NOT EXISTS(SELECT 1 FROM public.career_tax_periods WHERE player_id=p AND month=1 AND tax_amount=1800 AND settled_absolute_day=31 AND transaction_id IS NOT NULL) THEN RAISE EXCEPTION 'Tax arrears not linked to payment'; END IF;
 IF EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE category='financial_recovery' AND is_taxable) THEN RAISE EXCEPTION 'Recovery transaction taxable'; END IF;
 IF EXISTS(SELECT 1 FROM public.player_career_finance_accounts WHERE balance<0) THEN RAISE EXCEPTION 'Negative account'; END IF;
END $test$;
ROLLBACK;
