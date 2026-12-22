-- Disabled installation only; do not activate until integration checks pass.
BEGIN;
DO $guard$ BEGIN IF (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) IS DISTINCT FROM false THEN RAISE EXCEPTION 'Recovery must be disabled'; END IF; END $guard$;
-- supabase/migrations/20261222090100_finance_hotel_recovery_candidate.sql
-- Review only: mandatory hotel loan adapter. Keep disabled until repayment worker is ready.
CREATE OR REPLACE FUNCTION private.tennis_hotel_recovery_issue_v1(p_player uuid,p_required bigint,p_key text,p_day integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_n integer; v_issue_day integer; v_state private.tennis_financial_recovery_state_v1%ROWTYPE;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN false; END IF;
 IF p_required<=0 OR p_key IS NULL OR (p_key NOT LIKE 'tournament-hotel:%' AND p_key NOT LIKE 'staff-salary:%') OR p_day IS NULL THEN RAISE EXCEPTION 'Invalid mandatory obligation'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.players WHERE id=p_player AND player_type='human' AND owner_user_id IS NOT NULL) THEN RETURN false; END IF;
 PERFORM public.ensure_player_career_finance_v1(p_player);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF v_balance>=p_required THEN RETURN true; END IF;
 INSERT INTO private.tennis_financial_recovery_state_v1(player_id) VALUES(p_player) ON CONFLICT DO NOTHING;
 SELECT * INTO STRICT v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF v_state.bankruptcy_day IS NOT NULL OR p_required-v_balance>10000 THEN RETURN false; END IF;
 SELECT coalesce(max(loan_no),0) INTO v_n FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 IF v_n>=3 OR EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND obligation_key=p_key) THEN RETURN false; END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_issue_day FROM public.get_current_game_day_internal_v1() d;
 IF p_day>v_issue_day THEN RAISE EXCEPTION 'Future hotel obligation'; END IF;
 v_n:=v_n+1;
 INSERT INTO private.tennis_emergency_loans_v1(player_id,loan_no,issued_day,obligation_key) VALUES(p_player,v_n,v_issue_day,p_key);
 PERFORM private.tennis_recovery_post_v1(p_player,10000,'emergency_loan_issued','loan:'||v_n,v_issue_day,jsonb_build_object('loan_no',v_n,'principal',10000,'interest',2500,'total',12500));
 PERFORM private.tennis_recovery_pilot_notify_v1(p_player,'loan_issued','loan:'||v_n,jsonb_build_object('loan_no',v_n,'remaining',3-v_n));
 IF v_n=3 THEN PERFORM private.tennis_recovery_notify_v1(p_player,'loan_final','final-loan:'||v_n,jsonb_build_object('loan_no',v_n)); END IF;
 RETURN true;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_hotel_recovery_issue_v1(uuid,bigint,text,integer) FROM PUBLIC,anon,authenticated;
-- Intentionally no activation or integration into public debit path in this migration.


-- supabase/migrations/20261222090200_finance_hotel_recovery_integration.sql
-- Integrate hotel recovery under the existing global activation flag.
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('public.post_career_finance_transaction_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,integer)'::regprocedure) INTO d;
 IF position('private.tennis_hotel_recovery_issue_v1' in d)>0 THEN RETURN; END IF;
 revised:=replace(d,'  if p_require_funds and p_amount<0 and a.balance+p_amount<0 then', $patch$
  -- Recheck after acquiring the account lock, including concurrent retries.
  select * into t from public.career_finance_transactions where player_id=p_player_id and idempotency_key=p_idempotency_key;
  if t.id is not null then return jsonb_build_object('status','already_posted','transaction_id',t.id,'amount',t.amount,'balance',t.balance_after); end if;
  if p_amount<0 and a.balance+p_amount<0 and p_category='hotel' and p_subcategory='tournament_hotel' and p_source_type='tournament' and not p_require_funds then
    if private.tennis_hotel_recovery_issue_v1(p_player_id,abs(p_amount),p_idempotency_key,
       coalesce(p_game_absolute_day,(select public.game_day_absolute_v1(d.season,d.month,d.day) from public.get_current_game_day_internal_v1() d))) then
      select * into strict a from public.player_career_finance_accounts where player_id=p_player_id for update;
    end if;
    if a.balance+p_amount<0 then raise exception 'Mandatory hotel expense remains outstanding: %',p_idempotency_key; end if;
  end if;
  if p_require_funds and p_amount<0 and a.balance+p_amount<0 then$patch$);
 IF revised=d OR position('private.tennis_hotel_recovery_issue_v1' in revised)=0 THEN RAISE EXCEPTION 'Finance posting source mismatch'; END IF;
 EXECUTE revised;
END $migration$;


-- supabase/migrations/20261222090300_finance_global_repayment_candidate.sql
-- Global repayment worker; inactive until global recovery is explicitly enabled.
CREATE OR REPLACE FUNCTION private.tennis_recovery_global_tick_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE p record; l record; v_day integer; v_balance bigint; v_due integer; v_key text; v_principal bigint; v_interest bigint; v_remaining bigint; v_paid integer:=0; v_failed jsonb:='[]'; v_before integer;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN RETURN jsonb_build_object('status','busy'); END IF;
 IF EXISTS(SELECT 1 FROM public.game_clock WHERE id=1 AND is_paused) OR (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0 THEN RETURN jsonb_build_object('status','paused'); END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_day FROM public.get_current_game_day_internal_v1() d;
 FOR p IN SELECT DISTINCT player_id FROM private.tennis_emergency_loans_v1 WHERE status='active' ORDER BY player_id LOOP
  v_before:=v_paid;
  BEGIN
   SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p.player_id FOR UPDATE;
   FOR l IN SELECT * FROM private.tennis_emergency_loans_v1 WHERE player_id=p.player_id AND status='active' ORDER BY loan_no FOR UPDATE LOOP
    v_due:=greatest(l.issued_day+(l.installments_paid+1)*7,coalesce(l.last_installment_day+7,l.issued_day+7));
    IF v_day<v_due THEN CONTINUE; END IF;
    v_key:='installment:'||l.loan_no||':'||(l.installments_paid+1);
    v_principal:=least(2000,l.principal_remaining); v_interest:=least(500,l.interest_remaining);
    IF v_balance<v_principal+v_interest THEN
     PERFORM private.tennis_recovery_pilot_notify_v1(p.player_id,'missed_repayment','missed:'||v_key,jsonb_build_object('loan_no',l.loan_no,'amount',v_principal+v_interest));
     CONTINUE;
    END IF;
    IF v_principal>0 THEN PERFORM private.tennis_recovery_post_v1(p.player_id,-v_principal,'emergency_loan_repayment',v_key||':principal',v_day,jsonb_build_object('loan_no',l.loan_no)); END IF;
    IF v_interest>0 THEN PERFORM private.tennis_recovery_post_v1(p.player_id,-v_interest,'emergency_loan_interest',v_key||':interest',v_day,jsonb_build_object('loan_no',l.loan_no)); END IF;
    v_remaining:=l.principal_remaining+l.interest_remaining-v_principal-v_interest;
    UPDATE private.tennis_emergency_loans_v1 SET principal_remaining=principal_remaining-v_principal,interest_remaining=interest_remaining-v_interest,installments_paid=installments_paid+1,last_installment_day=v_day,status=CASE WHEN v_remaining=0 THEN 'repaid' ELSE 'active' END WHERE player_id=p.player_id AND loan_no=l.loan_no;
    UPDATE private.tennis_financial_recovery_state_v1 SET last_repayment_day=v_day,updated_at=now() WHERE player_id=p.player_id;
    PERFORM private.tennis_recovery_pilot_notify_v1(p.player_id,'repayment',v_key,jsonb_build_object('loan_no',l.loan_no,'amount',v_principal+v_interest,'remaining_debt',v_remaining));
    IF v_remaining=0 THEN PERFORM private.tennis_recovery_pilot_notify_v1(p.player_id,'loan_repaid','repaid:'||l.loan_no,jsonb_build_object('loan_no',l.loan_no)); END IF;
    v_balance:=v_balance-v_principal-v_interest; v_paid:=v_paid+1;
   END LOOP;
  EXCEPTION WHEN OTHERS THEN
   v_paid:=v_before;
   v_failed:=v_failed||jsonb_build_array(jsonb_build_object('player_id',p.player_id,'error',SQLERRM));
   RAISE WARNING 'Recovery repayment failed for %: %',p.player_id,SQLERRM;
  END;
 END LOOP;
 RETURN jsonb_build_object('status',CASE WHEN jsonb_array_length(v_failed)=0 THEN 'processed' ELSE 'partial_failure' END,'installments_paid',v_paid,'failed_players',v_failed);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_global_tick_v1() FROM PUBLIC,anon,authenticated;
-- Scheduling and activation deliberately deferred until verification.


-- tests/finance_salary_integration_candidate.sql
-- Review candidate. Apply only after mandatory recovery adapter exists.
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('public.process_staff_weekly_salary_events_v1()'::regprocedure) INTO STRICT d;
 IF position('private.tennis_hotel_recovery_issue_v1' in d)>0 THEN RETURN; END IF;
 revised:=replace(d,'    IF v_balance<c.weekly_salary OR EXISTS (', $patch$
    -- Do not issue a loan for a later salary while an older salary is pending.
    IF v_balance<c.weekly_salary AND NOT EXISTS (
      SELECT 1 FROM public.staff_financial_events e WHERE e.player_id=c.player_id AND e.event_type='weekly_salary'
        AND e.status='pending' AND (e.game_absolute_day,e.contract_id)<(c.due_day,c.contract_id)
    ) THEN
      IF private.tennis_hotel_recovery_issue_v1(c.player_id,c.weekly_salary,v_key,c.due_day) THEN
        SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=c.player_id FOR UPDATE;
      END IF;
    END IF;
    IF v_balance<c.weekly_salary OR EXISTS ($patch$);
 IF revised=d THEN RAISE EXCEPTION 'Salary processor source mismatch'; END IF;
 EXECUTE revised;
END $migration$;


-- tests/finance_bankruptcy_candidate.sql
-- Review only. No activation or scheduling.
CREATE OR REPLACE FUNCTION private.tennis_recovery_bankruptcy_v1(p_player uuid,p_day integer,p_monthly_rent bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE a record; s record; v_balance bigint; v_debt bigint; v_paid bigint; v_price bigint; v_tx uuid;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 IF p_monthly_rent<=0 THEN RAISE EXCEPTION 'Invalid rent'; END IF;
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 SELECT * INTO STRICT s FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF s.bankruptcy_day IS NOT NULL THEN RETURN jsonb_build_object('status','already_bankrupt'); END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND loan_no=3 AND status='active' AND p_day>=greatest(issued_day+(installments_paid+1)*7,coalesce(last_installment_day+7,issued_day+7)) AND v_balance<least(2000,principal_remaining)+least(500,interest_remaining)) THEN RETURN jsonb_build_object('status','not_eligible'); END IF;
 -- Fail closed on locked property or pending sale; never bypass existing sale protections.
 IF EXISTS(SELECT 1 FROM public.private_life_player_assets pa JOIN public.private_life_asset_catalog c ON c.code=pa.catalog_code WHERE pa.player_id=p_player AND pa.sold_absolute_day IS NULL AND c.category IN ('apartment','house_villa') AND pa.trade_locked) OR EXISTS(SELECT 1 FROM public.private_life_asset_sale_listings WHERE player_id=p_player AND status='pending') THEN RAISE EXCEPTION 'Bankruptcy requires resolution of locked assets or pending sales'; END IF;
 UPDATE private.tennis_financial_recovery_state_v1 SET bankruptcy_day=p_day,renting_since_day=p_day,monthly_rent=p_monthly_rent,updated_at=now() WHERE player_id=p_player;
 UPDATE public.player_lifestyle_state SET active_residence_asset_id=NULL,pending_residence_asset_id=NULL,pending_effective_absolute_day=NULL,last_relocation_absolute_day=p_day,updated_at=now() WHERE player_id=p_player;
 FOR a IN SELECT x.id FROM public.private_life_player_assets x JOIN public.private_life_asset_catalog c ON c.code=x.catalog_code WHERE x.player_id=p_player AND x.sold_absolute_day IS NULL AND c.category IN ('apartment','house_villa') ORDER BY x.id FOR UPDATE OF x LOOP
   v_price:=public.private_life_owned_asset_market_value_v2(a.id,p_day);
   IF v_price IS NULL OR v_price<=0 THEN RAISE EXCEPTION 'Invalid property valuation'; END IF;
   v_tx:=private.tennis_recovery_post_v1(p_player,v_price,'bankruptcy_property_sale','property:'||a.id,p_day,jsonb_build_object('asset_id',a.id));
   UPDATE public.private_life_player_assets SET sold_absolute_day=p_day,sold_price=v_price,sale_transaction_id=v_tx WHERE id=a.id;
 END LOOP;
 SELECT coalesce(sum(principal_remaining+interest_remaining),0) INTO v_debt FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND status='active';
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
 v_paid:=least(v_balance,v_debt);
 IF v_paid>0 THEN PERFORM private.tennis_recovery_post_v1(p_player,-v_paid,'bankruptcy_debt_settlement','bankruptcy-settlement',p_day,jsonb_build_object('debt',v_debt)); END IF;
 UPDATE private.tennis_emergency_loans_v1 SET status='liquidated' WHERE player_id=p_player AND status='active';
 UPDATE private.tennis_financial_recovery_state_v1 SET residual_debt=v_debt-v_paid,updated_at=now() WHERE player_id=p_player;
 PERFORM private.tennis_recovery_notify_v1(p_player,'bankruptcy','bankruptcy',jsonb_build_object('residual_debt',v_debt-v_paid,'monthly_rent',p_monthly_rent));
 RETURN jsonb_build_object('status','bankrupt','debt_paid',v_paid,'residual_debt',v_debt-v_paid);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_bankruptcy_v1(uuid,integer,bigint) FROM PUBLIC,anon,authenticated;


-- tests/finance_rent_candidate.sql
-- Review only. Thirty in-game days per rental period, first payment after 30 days.
CREATE OR REPLACE FUNCTION private.tennis_recovery_rent_tick_v1(p_player uuid,p_day integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE s record; r record; v_balance bigint; v_paid bigint; v_count integer:=0;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 SELECT * INTO STRICT s FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF s.renting_since_day IS NULL OR s.monthly_rent<=0 THEN RETURN jsonb_build_object('status','not_renting'); END IF;
 INSERT INTO private.tennis_recovery_rent_periods_v1(player_id,due_day,amount,status)
 SELECT p_player,d,s.monthly_rent,'pending' FROM generate_series(s.renting_since_day+30,p_day,30) d ON CONFLICT DO NOTHING;
 FOR r IN SELECT * FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=p_player AND status='pending' AND due_day<=p_day ORDER BY due_day FOR UPDATE LOOP
  IF v_balance<r.amount THEN RETURN jsonb_build_object('status','rent_pending','rent_periods_paid',v_count); END IF;
  PERFORM private.tennis_recovery_post_v1(p_player,-r.amount,'monthly_apartment_rent','rent:'||r.due_day,p_day,jsonb_build_object('due_day',r.due_day));
  UPDATE private.tennis_recovery_rent_periods_v1 SET status='posted' WHERE player_id=p_player AND due_day=r.due_day;
  v_balance:=v_balance-r.amount; v_count:=v_count+1;
 END LOOP;
 v_paid:=least(v_balance,s.residual_debt);
 IF v_paid>0 THEN
  PERFORM private.tennis_recovery_post_v1(p_player,-v_paid,'bankruptcy_debt_recovery','residual:'||s.residual_debt,p_day,jsonb_build_object('remaining_before',s.residual_debt));
  UPDATE private.tennis_financial_recovery_state_v1 SET residual_debt=residual_debt-v_paid,updated_at=now() WHERE player_id=p_player;
 END IF;
 RETURN jsonb_build_object('status','processed','rent_periods_paid',v_count,'debt_paid',v_paid);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_rent_tick_v1(uuid,integer) FROM PUBLIC,anon,authenticated;


-- tests/finance_worker_candidate.sql
-- Review only. Rent must be explicitly configured before activation.
CREATE OR REPLACE FUNCTION private.tennis_recovery_worker_v1(p_monthly_rent bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE p record; v_day integer; r jsonb; failures jsonb:='[]'; v_bankrupt integer:=0; v_rent integer:=0;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN private.tennis_recovery_pilot_tick_v1(); END IF;
 IF p_monthly_rent IS NULL OR p_monthly_rent<=0 THEN RAISE EXCEPTION 'Monthly rent must be configured'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN RETURN jsonb_build_object('status','busy'); END IF;
 IF EXISTS(SELECT 1 FROM public.game_clock WHERE id=1 AND is_paused) OR (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0 THEN RETURN jsonb_build_object('status','paused'); END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_day FROM public.get_current_game_day_internal_v1() d;
 r:=private.tennis_recovery_global_tick_v1();
 IF r->>'status' NOT IN ('processed','partial_failure') THEN RETURN r; END IF;
 failures:=coalesce(r->'failed_players','[]'::jsonb);
 FOR p IN SELECT player_id FROM private.tennis_financial_recovery_state_v1 ORDER BY player_id LOOP
  BEGIN
   IF EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p.player_id AND bankruptcy_day IS NULL) THEN
    IF (private.tennis_recovery_bankruptcy_v1(p.player_id,v_day,p_monthly_rent)->>'status')='bankrupt' THEN v_bankrupt:=v_bankrupt+1; END IF;
   END IF;
   IF EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p.player_id AND renting_since_day IS NOT NULL) THEN
    PERFORM private.tennis_recovery_rent_tick_v1(p.player_id,v_day);
    v_rent:=v_rent+1;
   END IF;
  EXCEPTION WHEN OTHERS THEN
   failures:=failures||jsonb_build_array(jsonb_build_object('player_id',p.player_id,'error',SQLERRM));
   RAISE WARNING 'Financial recovery failed for %: %',p.player_id,SQLERRM;
  END;
 END LOOP;
 RETURN jsonb_build_object('status',CASE WHEN jsonb_array_length(failures)=0 THEN 'processed' ELSE 'partial_failure' END,'repayments',r,'bankruptcies',v_bankrupt,'rental_accounts',v_rent,'failed_players',failures);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_worker_v1(bigint) FROM PUBLIC,anon,authenticated;

COMMIT;
