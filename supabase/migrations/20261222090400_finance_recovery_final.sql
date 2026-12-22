-- Production-verified finance recovery definitions, 2026-12-22.
-- Does not change activation flag or run financial transactions.
CREATE OR REPLACE FUNCTION private.tennis_finance_hourly_monitored_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    r jsonb;
BEGIN
    IF (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0
        OR (SELECT is_paused FROM public.game_clock WHERE id=1)
    THEN
        RETURN jsonb_build_object('status','paused');
    END IF;

    r:=public.process_human_finance_to_current_day_v1(NULL);

    IF r->>'status'='partial_failure' THEN
        PERFORM public.raise_system_incident_v1(
            'cron:process-human-finance-hourly-v1',
            'critical',
            'Player finance processing incomplete',
            'One or more player finance accounts could not be processed. Other accounts were processed independently.',
            'finance:player-partial-failure-v1',
            r
        );
    ELSIF r->>'status'='processed' THEN
        PERFORM public.resolve_system_incident_by_dedupe_v1(
            'finance:player-partial-failure-v1',
            'All player finance accounts processed successfully.'
        );
    ELSE
        RAISE EXCEPTION 'Unexpected finance result: %',r;
    END IF;

    RETURN r;
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_hotel_recovery_issue_v1(p_player uuid, p_required bigint, p_key text, p_day integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_bankruptcy_v1(p_player uuid, p_day integer, p_monthly_rent bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_collect_claims_v1(p_player uuid, p_day integer)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE b bigint; c record; paid bigint; total bigint:=0;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN 0; END IF;
 SELECT balance INTO STRICT b FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 FOR c IN SELECT * FROM private.tennis_recovery_debt_claims_v1 WHERE player_id=p_player AND remaining>0 ORDER BY created_day,claim_key FOR UPDATE LOOP
  -- Preserve one month's rent in cash.
  paid:=least(greatest(b-500,0),c.remaining);
  IF paid<=0 THEN EXIT; END IF;
  PERFORM private.tennis_recovery_post_v1(p_player,-paid,'bankruptcy_debt_recovery','claim:'||c.claim_key||':'||c.remaining,p_day,jsonb_build_object('claim_key',c.claim_key));
  UPDATE private.tennis_recovery_debt_claims_v1 SET remaining=remaining-paid WHERE player_id=p_player AND claim_key=c.claim_key;
  b:=b-paid; total:=total+paid;
 END LOOP;
 RETURN total;
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_global_tick_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_hotel_claim_v1(p_player uuid, p_key text, p_amount bigint, p_day integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE b bigint; c record;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN NULL; END IF;
 IF p_amount<=0 OR p_key NOT LIKE 'tournament-hotel:%' OR p_day IS NULL THEN RAISE EXCEPTION 'Invalid hotel claim'; END IF;
 SELECT balance INTO STRICT b FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player AND bankruptcy_day IS NOT NULL) THEN RETURN NULL; END IF;
 SELECT * INTO c FROM private.tennis_recovery_debt_claims_v1 WHERE player_id=p_player AND claim_key=p_key;
 IF FOUND THEN RETURN jsonb_build_object('status','deferred_debt','amount',-c.amount,'remaining',c.remaining,'balance',b); END IF;
 IF b>=p_amount THEN RETURN NULL; END IF;
 INSERT INTO private.tennis_recovery_debt_claims_v1(player_id,claim_key,amount,remaining,created_day) VALUES(p_player,p_key,p_amount,p_amount,p_day);
 RETURN jsonb_build_object('status','deferred_debt','amount',-p_amount,'remaining',p_amount,'balance',b);
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_rent_tick_v1(p_player uuid, p_day integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 v_paid:=least(greatest(v_balance-s.monthly_rent,0),s.residual_debt);
 IF v_paid>0 THEN
  PERFORM private.tennis_recovery_post_v1(p_player,-v_paid,'bankruptcy_debt_recovery','residual:'||s.residual_debt,p_day,jsonb_build_object('remaining_before',s.residual_debt));
  UPDATE private.tennis_financial_recovery_state_v1 SET residual_debt=residual_debt-v_paid,updated_at=now() WHERE player_id=p_player;
 END IF;
 RETURN jsonb_build_object('status','processed','rent_periods_paid',v_count,'debt_paid',v_paid);
END $function$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_worker_v1(p_monthly_rent bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    PERFORM private.tennis_recovery_collect_claims_v1(p.player_id,v_day);
    PERFORM private.tennis_recovery_rent_tick_v1(p.player_id,v_day);
    v_rent:=v_rent+1;
   END IF;
  EXCEPTION WHEN OTHERS THEN
   failures:=failures||jsonb_build_array(jsonb_build_object('player_id',p.player_id,'error',SQLERRM));
   RAISE WARNING 'Financial recovery failed for %: %',p.player_id,SQLERRM;
  END;
 END LOOP;
 RETURN jsonb_build_object('status',CASE WHEN jsonb_array_length(failures)=0 THEN 'processed' ELSE 'partial_failure' END,'repayments',r,'bankruptcies',v_bankrupt,'rental_accounts',v_rent,'failed_players',failures);
END $function$;

CREATE OR REPLACE FUNCTION public.post_career_finance_transaction_v1(p_player_id uuid, p_amount bigint, p_category text, p_subcategory text, p_description text, p_source_type text, p_source_id text, p_idempotency_key text, p_metadata jsonb DEFAULT '{}'::jsonb, p_require_funds boolean DEFAULT true, p_game_absolute_day integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a public.player_career_finance_accounts%rowtype; t public.career_finance_transactions%rowtype; v_abs integer; gd record; v_after bigint; v_taxable boolean:=false;
begin
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'Finance idempotency key is required.'; end if;
  if p_amount=0 then raise exception 'Finance transaction amount cannot be zero.'; end if;
  select * into t from public.career_finance_transactions where player_id=p_player_id and idempotency_key=p_idempotency_key;
  if t.id is not null then return jsonb_build_object('status','already_posted','transaction_id',t.id,'amount',t.amount,'balance',t.balance_after); end if;
  perform public.ensure_player_career_finance_v1(p_player_id);
  select * into a from public.player_career_finance_accounts where player_id=p_player_id for update;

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
  if p_require_funds and p_amount<0 and a.balance+p_amount<0 then raise exception 'Insufficient career funds. Available: $%, required: $%.',a.balance,abs(p_amount); end if;
  v_after:=a.balance+p_amount;
  select coalesce((p_metadata->>'taxable')::boolean,false) or exists(
    select 1 from public.career_taxable_categories c where c.category=lower(p_category) and c.is_active
  ) into v_taxable;
  v_taxable:=v_taxable and p_amount>0;
  v_abs:=coalesce(p_game_absolute_day,public.game_day_absolute_v1(d.season,d.month,d.day)) from public.get_current_game_day_internal_v1() d;
  select * into gd from public.absolute_game_day_v1(v_abs);
  update public.player_career_finance_accounts set balance=v_after,is_live=true,currency='USD',updated_at=now() where player_id=p_player_id;
  insert into public.career_finance_transactions(player_id,game_absolute_day,season,month,day,category,subcategory,amount,balance_before,balance_after,description,source_type,source_id,idempotency_key,metadata,is_taxable)
  values(p_player_id,v_abs,gd.season,gd.month,gd.day,lower(p_category),lower(p_subcategory),p_amount,a.balance,v_after,p_description,p_source_type,p_source_id,p_idempotency_key,coalesce(p_metadata,'{}'::jsonb),v_taxable) returning * into t;
  return jsonb_build_object('status','posted','transaction_id',t.id,'amount',t.amount,'balance_before',t.balance_before,'balance',t.balance_after,'is_taxable',t.is_taxable);
end; $function$;

CREATE OR REPLACE FUNCTION public.post_tournament_hotel_night_v1(p_player_id uuid, p_competition_id uuid, p_absolute_day integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_plan public.player_tournament_preparation_plans%rowtype;
  v_city text;
  v_country text;
  v_tier text:='Standard';
  v_staff_count integer:=0;
  v_party integer:=1;
  v_base integer;
  v_label text;
  q jsonb;
  v_total integer; v_claim jsonb;
begin
  if not exists(select 1 from public.players where id=p_player_id and player_type='human' and owner_user_id is not null) then
    return jsonb_build_object('status','skipped','reason','not_human_player');
  end if;

  select * into v_plan from public.player_tournament_preparation_plans
  where player_id=p_player_id and competition_id=p_competition_id;
  if found then
    v_tier:=v_plan.hotel_tier;
    v_staff_count:=coalesce(cardinality(v_plan.selected_staff_contract_ids),0);
  end if;
  v_party:=1+v_staff_count;

  select ts.city,ts.country_code into v_city,v_country
  from public.tournament_world_competitions wc
  join public.tournament_editions te on te.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=te.tournament_series_id
  where wc.id=p_competition_id;
  if v_city is null then return jsonb_build_object('status','skipped','reason','tournament_not_found'); end if;

  select base_nightly_cost,label into v_base,v_label
  from public.travel_stay_tiers where tier_name=v_tier;
  q:=public.quote_accommodation_v1(v_city,v_country,v_base,1,v_party,'night');
  v_total:=(q->>'total')::integer;


  IF NOT EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=p_player_id AND idempotency_key=format('tournament-hotel:%s:%s',p_competition_id,p_absolute_day)) THEN
   v_claim:=private.tennis_recovery_hotel_claim_v1(p_player_id,format('tournament-hotel:%s:%s',p_competition_id,p_absolute_day),v_total,p_absolute_day);
   IF v_claim IS NOT NULL THEN RETURN v_claim; END IF;
  END IF;
  return public.post_career_finance_transaction_v1(
    p_player_id,-v_total,'hotel','tournament_hotel',
    format('%s — %s (%s traveller%s)',v_label,v_city,v_party,case when v_party=1 then '' else 's' end),
    'tournament',p_competition_id::text,
    format('tournament-hotel:%s:%s',p_competition_id,p_absolute_day),
    jsonb_build_object('competition_id',p_competition_id,'city',v_city,'country_code',v_country,'hotel_tier',v_tier,'party_size',v_party,'quote',q),
    false,p_absolute_day
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_human_finance_to_current_day_v1(p_player_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  gd record;
  v_abs integer;
  p record;
  v_from integer;
  v_day integer;
  v_players integer:=0;
  v_days integer:=0;
  v_travel jsonb;
  v_tax jsonb;
  v_hotel jsonb;
  v_sponsors jsonb;
  v_reconcile jsonb; v_failed jsonb := '[]'::jsonb; v_days_before integer;
begin
  select * into gd from public.get_current_game_day_internal_v1();
  v_abs:=public.game_day_absolute_v1(gd.season,gd.month,gd.day);

  for p in
    select pl.id
    from public.players pl
    where pl.player_type='human'
      and pl.owner_user_id is not null
      and (p_player_id is null or pl.id=p_player_id)
    order by pl.created_at,pl.id
  loop
    v_days_before := v_days;
        BEGIN
        perform public.ensure_player_career_finance_v1(p.id);

    v_travel:=public.process_due_travel_legs_v1(p.id,v_abs);
    v_tax:=public.process_due_career_tax_v1(p.id,v_abs);
    v_sponsors:=public.process_player_sponsor_payments_v1(p.id,v_abs);

    select coalesce(
      a.processed_through_absolute_day+1,
      (select min(t.game_absolute_day)
       from public.career_finance_transactions t
       where t.player_id=p.id and t.idempotency_key='career-opening-balance'),
      v_abs
    ) into v_from
    from public.player_career_finance_accounts a
    where a.player_id=p.id;

    if v_from<=v_abs then
      for v_day in select generate_series(v_from,v_abs)
      loop
        v_hotel:=public.process_tournament_hotel_day_v1(p.id,v_day);
        v_days:=v_days+1;
      end loop;
    else
      v_hotel:=public.process_tournament_hotel_day_v1(p.id,v_abs);
    end if;

    update public.player_career_finance_accounts
    set processed_through_absolute_day=v_abs,updated_at=now()
    where player_id=p.id;

    v_reconcile:=public.reconcile_career_finance_running_balances_v1(p.id);
    v_players:=v_players+1;
        EXCEPTION WHEN OTHERS THEN
            v_days := v_days_before;
            v_failed := v_failed || jsonb_build_array(
                jsonb_build_object(
                    'player_id',p.id,
                    'sqlstate',SQLSTATE,
                    'error',SQLERRM
                )
            );
            RAISE WARNING 'Finance processing failed for player %: %',p.id,SQLERRM;
        END;
  end loop;

  return jsonb_build_object(
    'status',case when jsonb_array_length(v_failed)=0 then 'processed' else 'partial_failure' end,'failed_players',v_failed,'through_absolute_day',v_abs,'players',v_players,'hotel_days_checked',v_days
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_staff_weekly_salary_events_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_abs integer; c record; v_balance bigint; v_created integer:=0; v_posted integer:=0; v_pending integer:=0; v_fin jsonb; v_key text; v_rows integer;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN
    RETURN jsonb_build_object('status','already_running','salary_events_created',0,'posted',0,'pending',0);
  END IF;
  SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO v_abs FROM public.get_current_game_day_internal_v1() d;
  FOR c IN
    SELECT pc.id contract_id,pc.player_id,pc.weekly_salary,s.first_name,s.last_name,days.due_day
    FROM public.player_staff_contracts pc JOIN public.staff_members s ON s.id=pc.staff_id
    CROSS JOIN LATERAL generate_series(pc.start_absolute_day+6,least(v_abs,pc.end_absolute_day),7) days(due_day)
    WHERE pc.status IN ('active','expired')
      AND NOT EXISTS (SELECT 1 FROM public.staff_financial_events e WHERE e.contract_id=pc.id AND e.event_type='weekly_salary' AND e.game_absolute_day=days.due_day AND e.status='posted')
    ORDER BY pc.player_id,days.due_day,pc.id
  LOOP
    INSERT INTO public.staff_financial_events(player_id,contract_id,event_type,amount,status,game_absolute_day)
    VALUES(c.player_id,c.contract_id,'weekly_salary',c.weekly_salary,'pending',c.due_day)
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_rows=ROW_COUNT; v_created:=v_created+v_rows;
    PERFORM public.ensure_player_career_finance_v1(c.player_id);
    SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=c.player_id FOR UPDATE;
    v_key:=format('staff-salary:%s:%s',c.contract_id,c.due_day);
    IF EXISTS (SELECT 1 FROM public.career_finance_transactions WHERE player_id=c.player_id AND idempotency_key=v_key) THEN
      UPDATE public.staff_financial_events SET status='posted',posted_at=coalesce(posted_at,now())
      WHERE contract_id=c.contract_id AND event_type='weekly_salary' AND game_absolute_day=c.due_day AND status='pending';
      GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;
      CONTINUE;
    END IF;

    -- Do not issue a loan for a later salary while an older salary is pending.
    IF v_balance<c.weekly_salary AND NOT EXISTS (
      SELECT 1 FROM public.staff_financial_events e WHERE e.player_id=c.player_id AND e.event_type='weekly_salary'
        AND e.status='pending' AND (e.game_absolute_day,e.contract_id)<(c.due_day,c.contract_id)
    ) THEN
      IF private.tennis_hotel_recovery_issue_v1(c.player_id,c.weekly_salary,v_key,c.due_day) THEN
        SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=c.player_id FOR UPDATE;
      END IF;
    END IF;
    IF v_balance<c.weekly_salary OR EXISTS (
      SELECT 1 FROM public.staff_financial_events e WHERE e.player_id=c.player_id AND e.event_type='weekly_salary'
        AND e.status='pending' AND (e.game_absolute_day,e.contract_id)<(c.due_day,c.contract_id)
    ) THEN
      v_pending:=v_pending+1;
      CONTINUE;
    END IF;
    v_fin:=public.post_career_finance_transaction_v1(c.player_id,-c.weekly_salary,'staff','weekly_salary',
      format('%s %s — weekly salary',c.first_name,c.last_name),'staff_contract',c.contract_id::text,v_key,
      jsonb_build_object('contract_id',c.contract_id),true,c.due_day);
    IF v_fin->>'status' NOT IN ('posted','already_posted') THEN RAISE EXCEPTION 'Unexpected salary ledger status'; END IF;
    UPDATE public.staff_financial_events SET status='posted',posted_at=now()
    WHERE contract_id=c.contract_id AND event_type='weekly_salary' AND game_absolute_day=c.due_day AND status='pending';
    GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;
  END LOOP;
  RETURN jsonb_build_object('status','processed','current_absolute_day',v_abs,'salary_events_created',v_created,'posted',v_posted,'pending',v_pending);
END;
$function$;

REVOKE ALL ON FUNCTION private.tennis_finance_hourly_monitored_v1() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_hotel_recovery_issue_v1(uuid,bigint,text,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_recovery_bankruptcy_v1(uuid,integer,bigint) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_recovery_collect_claims_v1(uuid,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_recovery_global_tick_v1() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_recovery_hotel_claim_v1(uuid,text,bigint,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_recovery_rent_tick_v1(uuid,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.tennis_recovery_worker_v1(bigint) FROM PUBLIC, anon, authenticated;

-- Preserve existing cron schedules and active state; update commands only.
UPDATE cron.job SET command='SELECT private.tennis_finance_hourly_monitored_v1();' WHERE jobname='process-human-finance-hourly-v1';
UPDATE cron.job SET command='SELECT private.tennis_recovery_worker_v1(500);' WHERE jobname='tennis-financial-recovery-pilot-v1';
