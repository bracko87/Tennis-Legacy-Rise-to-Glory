-- Synthetic core integration assertions. Run in disposable PostgreSQL only.
BEGIN;
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000101';u uuid:='00000000-0000-0000-0000-000000000201'; q uuid:='00000000-0000-0000-0000-000000000102';a uuid:='00000000-0000-0000-0000-000000000301';v jsonb; n integer;
BEGIN
 INSERT INTO public.players(id,owner_user_id,player_type,country_code) VALUES(p,u,'human','GB'),(q,'00000000-0000-0000-0000-000000000202','human','GB');
 INSERT INTO public.player_career_finance_accounts VALUES(p,0),(q,0);
 INSERT INTO public.player_skills VALUES(p,60,now()),(q,60,now());
 IF private.tennis_recovery_issue_loan_v1(p,100,'disabled',0) THEN RAISE EXCEPTION 'Disabled gate failed';END IF;
 UPDATE private.tennis_financial_recovery_control_v1 SET enabled=true;
 -- Loan 1 and same obligation replay.
 IF NOT private.tennis_recovery_cover_v1(p,100,'salary:1',0) THEN RAISE EXCEPTION 'Loan 1 failed';END IF;
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>10000 THEN RAISE EXCEPTION 'Wrong loan cash';END IF;
 PERFORM public.post_career_finance_transaction_v1(p,-10000,'staff','weekly_salary','Expense','test','1','expense:1','{}',true,0);
 IF private.tennis_recovery_cover_v1(p,100,'salary:1',0) THEN RAISE EXCEPTION 'Retry minted another loan';END IF;
 IF NOT private.tennis_recovery_cover_v1(p,100,'salary:2',1) THEN RAISE EXCEPTION 'Loan 2 failed';END IF;
 PERFORM public.post_career_finance_transaction_v1(p,-10000,'staff','weekly_salary','Expense','test','2','expense:2','{}',true,1);
 IF NOT private.tennis_recovery_cover_v1(p,100,'salary:3',2) THEN RAISE EXCEPTION 'Loan 3 failed';END IF;
 IF EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p AND bankruptcy_day IS NOT NULL) THEN RAISE EXCEPTION 'Third loan itself triggered bankruptcy';END IF;
 PERFORM public.post_career_finance_transaction_v1(p,-10000,'staff','weekly_salary','Expense','test','3','expense:3','{}',true,2);
 INSERT INTO public.private_life_asset_catalog VALUES('home','apartment');
 INSERT INTO public.private_life_player_assets(id,player_id,catalog_code,purchase_absolute_day,purchase_price,acquisition_type) VALUES(a,p,'home',0,60000,'purchase');
 INSERT INTO public.player_lifestyle_state(player_id,active_residence_asset_id) VALUES(p,a);
 IF NOT private.tennis_recovery_cover_v1(p,100,'salary:4',3) THEN RAISE EXCEPTION 'Liquidation failed to fund fourth obligation';END IF;
 IF (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE player_id=p)<>3 THEN RAISE EXCEPTION 'Lifetime cap failed';END IF;
 IF (SELECT sold_price FROM public.private_life_player_assets WHERE id=a)<>48000 THEN RAISE EXCEPTION 'Wrong forced sale price';END IF;
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>10500 THEN RAISE EXCEPTION 'Debt settlement wrong';END IF;
 IF (SELECT morale FROM public.player_skills WHERE player_id=p)<>40 THEN RAISE EXCEPTION 'Wrong morale';END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p AND bankruptcy_day=3 AND renting_since_day=3 AND monthly_rent=1200) THEN RAISE EXCEPTION 'Rental state missing';END IF;
 PERFORM private.tennis_recovery_process_player_v1(p,31);
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>9300 THEN RAISE EXCEPTION 'Rent wrong';END IF;
 PERFORM private.tennis_recovery_process_player_v1(p,31);
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>9300 THEN RAISE EXCEPTION 'Duplicate rent';END IF;
 -- Second player repays one loan exactly, with no second payment on same day.
 IF NOT private.tennis_recovery_cover_v1(q,100,'salary:1',0) THEN RAISE EXCEPTION 'Second player loan failed';END IF;
 PERFORM public.post_career_finance_transaction_v1(q,2500,'prize_money','test','Prize','test','p','prize','{}',true,0);
 FOR n IN 1..5 LOOP
   PERFORM private.tennis_recovery_process_player_v1(q,n*7);
   PERFORM private.tennis_recovery_process_player_v1(q,n*7);
 END LOOP;
 IF (SELECT status FROM private.tennis_emergency_loans_v1 WHERE player_id=q AND loan_no=1)<>'repaid' THEN RAISE EXCEPTION 'Five installments failed';END IF;
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=q)<>0 THEN RAISE EXCEPTION 'Wrong repayment cash';END IF;
 IF EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE category='financial_recovery' AND is_taxable) THEN RAISE EXCEPTION 'Recovery taxed';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=q AND category='prize_money' AND is_taxable) THEN RAISE EXCEPTION 'Ordinary tax treatment changed';END IF;
 IF EXISTS(SELECT 1 FROM public.player_career_finance_accounts WHERE balance<0) THEN RAISE EXCEPTION 'Negative cash';END IF;
 PERFORM set_config('test.user_id',u::text,true);
 v:=public.get_my_financial_recovery_v1();
 IF (v->>'loans_used')::integer<>3 OR NOT (v->>'renting')::boolean THEN RAISE EXCEPTION 'Owner dashboard mismatch';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.user_notifications WHERE player_id=p AND notification_code='finance.recovery.loan_final') OR NOT EXISTS(SELECT 1 FROM public.user_notifications WHERE player_id=p AND notification_code='finance.recovery.bankruptcy') THEN RAISE EXCEPTION 'Notifications missing';END IF;
END $test$;
ROLLBACK;
