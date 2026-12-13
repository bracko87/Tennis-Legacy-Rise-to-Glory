-- Financial Recovery V1 candidate. Disabled by default; enable only in isolated test DB.
CREATE TABLE IF NOT EXISTS private.tennis_financial_recovery_control_v1 (
  id boolean PRIMARY KEY DEFAULT true CHECK(id), enabled boolean NOT NULL DEFAULT false
);
INSERT INTO private.tennis_financial_recovery_control_v1(id,enabled) VALUES(true,false) ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS private.tennis_financial_recovery_state_v1 (
  player_id uuid PRIMARY KEY REFERENCES public.players(id) ON DELETE CASCADE,
  bankruptcy_day integer, renting_since_day integer, monthly_rent bigint NOT NULL DEFAULT 0 CHECK(monthly_rent>=0),
  residual_debt bigint NOT NULL DEFAULT 0 CHECK(residual_debt>=0),
  last_repayment_day integer, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS private.tennis_emergency_loans_v1 (
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  loan_no smallint NOT NULL CHECK(loan_no BETWEEN 1 AND 3),
  issued_day integer NOT NULL,
  obligation_key text NOT NULL,
  principal_remaining bigint NOT NULL DEFAULT 10000 CHECK(principal_remaining BETWEEN 0 AND 10000),
  interest_remaining bigint NOT NULL DEFAULT 2500 CHECK(interest_remaining BETWEEN 0 AND 2500),
  installments_paid smallint NOT NULL DEFAULT 0 CHECK(installments_paid BETWEEN 0 AND 5),
  last_installment_day integer,
  status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','repaid','liquidated')),
  PRIMARY KEY(player_id,loan_no),
  UNIQUE(player_id,obligation_key,issued_day)
);
CREATE TABLE IF NOT EXISTS private.tennis_recovery_rent_periods_v1 (
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  due_day integer NOT NULL, amount bigint NOT NULL CHECK(amount>0), status text NOT NULL CHECK(status IN ('pending','posted')),
  PRIMARY KEY(player_id,due_day)
);
CREATE TABLE IF NOT EXISTS private.tennis_recovery_debt_claims_v1 (
  player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  claim_key text NOT NULL, amount bigint NOT NULL CHECK(amount>0), remaining bigint NOT NULL CHECK(remaining>=0 AND remaining<=amount),
  created_day integer NOT NULL, PRIMARY KEY(player_id,claim_key)
);
ALTER TABLE private.tennis_financial_recovery_control_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_financial_recovery_state_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_emergency_loans_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_recovery_rent_periods_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.tennis_recovery_debt_claims_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_financial_recovery_control_v1,private.tennis_financial_recovery_state_v1,private.tennis_emergency_loans_v1,private.tennis_recovery_rent_periods_v1,private.tennis_recovery_debt_claims_v1 FROM PUBLIC,anon,authenticated;

-- Dedicated non-taxable cash-flow category. Taxable prizes/sponsorship remain unchanged.
INSERT INTO public.career_taxable_categories(category,label,is_active)
VALUES('financial_recovery','Financial recovery',false) ON CONFLICT(category) DO UPDATE SET is_active=false;
DO $ddl$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.career_finance_transactions'::regclass AND conname='tennis_recovery_non_taxable_v1') THEN
   ALTER TABLE public.career_finance_transactions ADD CONSTRAINT tennis_recovery_non_taxable_v1 CHECK(category<>'financial_recovery' OR NOT is_taxable);
 END IF;
END $ddl$;

INSERT INTO public.notification_catalog(code,category,label,reason,trigger_event,trigger_condition,trigger_mechanism,source_name,title_template,message_template,default_route,severity,default_in_app,default_email,default_push,is_user_configurable,is_active)
SELECT 'finance.recovery.'||x.event,'finance',x.title,'Mandatory financial recovery information',x.event,'Financial recovery event','database','financial_recovery_v1',x.title,x.body,'/game/finance',x.severity,true,false,false,false,true
FROM (VALUES
 ('low_balance','Low balance','Your cash balance is low. Review upcoming expenses.','warning'),
 ('insufficient','Insufficient funds','A mandatory payment could not be covered. Review your finances.','warning'),
 ('loan_issued','Emergency loan issued','An emergency loan of $10,000 was issued. Total repayment: $12,500 in five weekly installments.','warning'),
 ('loan_final','Final emergency loan','Your third and final emergency loan has been issued. Further insufficient funds may cause bankruptcy.','error'),
 ('repayment','Emergency loan repayment','A weekly installment has been deducted.','info'),
 ('missed_repayment','Missed emergency loan repayment','A weekly installment remains unpaid.','warning'),
 ('loan_repaid','Emergency loan repaid','Your emergency loan has been fully repaid.','success'),
 ('bankruptcy','Bankruptcy declared','Your financial obligations could no longer be covered after three emergency loans.','error'),
 ('liquidation','Assets liquidated','Private assets were liquidated at 80% of market value to settle debt.','warning'),
 ('rental','Rental accommodation','You now live in a rented apartment. Monthly rent applies until you buy a home.','warning'),
 ('rent','Monthly rent paid','Your monthly rent has been deducted.','info'),
 ('rent_ended','Owned accommodation','You have purchased a home. Rental charges have ended.','success'),
 ('debt_recovery','Debt repayment','Outstanding bankruptcy debt was repaid from available funds.','info'),
 ('debt_cleared','Debt settled','All remaining bankruptcy debt has been settled.','success')
) x(event,title,body,severity)
ON CONFLICT(code) DO NOTHING;

CREATE OR REPLACE FUNCTION private.tennis_recovery_notify_v1(p_player uuid,p_event text,p_key text,p_payload jsonb DEFAULT '{}'::jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_user uuid; v_title text; v_message text;
BEGIN
 SELECT owner_user_id INTO v_user FROM public.players WHERE id=p_player AND player_type='human';
 IF v_user IS NULL THEN RETURN; END IF;
 SELECT title_template,message_template INTO STRICT v_title,v_message FROM public.notification_catalog WHERE code='finance.recovery.'||p_event AND is_active;
 PERFORM public.emit_notification_v1(v_user,p_player,'finance.recovery.'||p_event,v_title,v_message,'/game/finance',p_payload,'financial-recovery:'||p_player||':'||p_key);
END $f$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_post_v1(p_player uuid,p_amount bigint,p_code text,p_key text,p_day integer,p_payload jsonb DEFAULT '{}'::jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_tx jsonb;
BEGIN
 IF p_code NOT IN ('emergency_loan_issued','emergency_loan_repayment','emergency_loan_interest','bankruptcy_property_sale','bankruptcy_vehicle_sale','bankruptcy_asset_sale','bankruptcy_investment_sale','bankruptcy_debt_settlement','bankruptcy_salary_settlement','bankruptcy_debt_recovery','monthly_apartment_rent') THEN RAISE EXCEPTION 'Invalid financial recovery transaction code'; END IF;
 v_tx:=public.post_career_finance_transaction_v1(p_player,p_amount,'financial_recovery',p_code,p_code,'financial_recovery',p_key,'financial-recovery:'||p_key,coalesce(p_payload,'{}')||jsonb_build_object('taxable',false,'transaction_code',upper(p_code)),true,p_day);
 RETURN (v_tx->>'transaction_id')::uuid;
END $f$;

-- Lock the account before choosing loan number or computing funds. This prevents
-- concurrent salaries or finance jobs from issuing an extra loan.
CREATE OR REPLACE FUNCTION private.tennis_recovery_issue_loan_v1(p_player uuid,p_required bigint,p_key text,p_day integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_n integer; v_state private.tennis_financial_recovery_state_v1%ROWTYPE;
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN false; END IF;
 IF p_required<=0 OR p_key IS NULL OR btrim(p_key)='' THEN RAISE EXCEPTION 'Invalid recovery obligation'; END IF;
 PERFORM public.ensure_player_career_finance_v1(p_player);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF v_balance>=p_required THEN RETURN true; END IF;
 INSERT INTO private.tennis_financial_recovery_state_v1(player_id) VALUES(p_player) ON CONFLICT DO NOTHING;
 SELECT * INTO STRICT v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF v_state.bankruptcy_day IS NOT NULL THEN RETURN false; END IF;
 SELECT count(*) INTO v_n FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 PERFORM private.tennis_recovery_notify_v1(p_player,'insufficient','insufficient:'||p_key,jsonb_build_object('required',p_required,'balance',v_balance));
 IF v_n>=3 OR EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND obligation_key=p_key AND issued_day=p_day) THEN RETURN false; END IF;
 v_n:=v_n+1;
 INSERT INTO private.tennis_emergency_loans_v1(player_id,loan_no,issued_day,obligation_key) VALUES(p_player,v_n,p_day,p_key);
 PERFORM private.tennis_recovery_post_v1(p_player,10000,'emergency_loan_issued','loan:'||v_n,p_day,jsonb_build_object('loan_no',v_n,'principal',10000,'interest',2500,'total',12500));
 PERFORM private.tennis_recovery_notify_v1(p_player,CASE WHEN v_n=3 THEN 'loan_final' ELSE 'loan_issued' END,'loan:'||v_n,jsonb_build_object('loan_no',v_n,'amount',10000,'total',12500,'installment',2500,'remaining',3-v_n));
 RETURN v_balance+10000>=p_required;
END $f$;

-- Asset liquidation is transactionally atomic. No optional purchase may call this.
-- Existing home-sale protection remains enabled; remove home references first.
CREATE OR REPLACE FUNCTION private.tennis_recovery_bankruptcy_v1(p_player uuid,p_day integer,p_obligation_key text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_n integer; v_state private.tennis_financial_recovery_state_v1%ROWTYPE; r record; v_value bigint; v_price bigint; v_tx uuid; v_total bigint:=0; v_debt bigint; v_pay bigint; v_rent bigint; v_code text; v_asset_count integer:=0;
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN false; END IF;
 PERFORM public.ensure_player_career_finance_v1(p_player);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 SELECT count(*) INTO v_n FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 IF v_n<>3 THEN RETURN false; END IF;
 SELECT * INTO STRICT v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF v_state.bankruptcy_day IS NOT NULL THEN RETURN false; END IF;
 -- Preserve all earned salary obligations, including those not yet processed.
 INSERT INTO public.staff_financial_events(player_id,contract_id,event_type,amount,status,game_absolute_day)
 SELECT c.player_id,c.id,'weekly_salary',c.weekly_salary,'pending',d.day
 FROM public.player_staff_contracts c CROSS JOIN LATERAL generate_series(c.start_absolute_day+6,least(p_day,c.end_absolute_day),7) d(day)
 WHERE c.player_id=p_player AND c.status IN ('active','expired') ON CONFLICT DO NOTHING;
 INSERT INTO public.player_lifestyle_state(player_id) VALUES(p_player) ON CONFLICT DO NOTHING;
 UPDATE public.player_lifestyle_state SET active_residence_asset_id=NULL,pending_residence_asset_id=NULL,pending_effective_absolute_day=NULL,preferred_travel_mode='cheapest',updated_at=now() WHERE player_id=p_player;
 UPDATE public.private_life_asset_sale_listings SET status='cancelled',cancelled_at=now(),updated_at=now() WHERE player_id=p_player AND status='pending';
 FOR r IN SELECT a.id,c.category FROM public.private_life_player_assets a JOIN public.private_life_asset_catalog c ON c.code=a.catalog_code WHERE a.player_id=p_player AND a.sold_absolute_day IS NULL ORDER BY a.id FOR UPDATE OF a LOOP
   v_value:=public.private_life_owned_asset_market_value_v2(r.id,p_day);
   IF v_value IS NULL OR v_value<=0 THEN RAISE EXCEPTION 'Missing liquidation valuation'; END IF;
   v_price:=greatest(1,floor(v_value::numeric*0.8)::bigint);
   v_code:=CASE WHEN r.category IN ('apartment','house_villa') THEN 'bankruptcy_property_sale' WHEN r.category='car' THEN 'bankruptcy_vehicle_sale' ELSE 'bankruptcy_asset_sale' END;
   v_tx:=private.tennis_recovery_post_v1(p_player,v_price,v_code,'asset:'||r.id,p_day,jsonb_build_object('asset_id',r.id,'market_value',v_value,'sale_price',v_price));
   UPDATE public.private_life_player_assets SET sold_absolute_day=p_day,sold_price=v_price,sale_transaction_id=v_tx,updated_at=now() WHERE id=r.id;
   v_total:=v_total+v_price; v_asset_count:=v_asset_count+1;
 END LOOP;
 FOR r IN SELECT p.instrument_code,p.quantity,p.cost_basis,q.price,q.quote_as_of FROM public.private_life_investment_positions p LEFT JOIN public.private_life_investment_quotes q USING(instrument_code) WHERE p.player_id=p_player AND p.quantity>0 ORDER BY p.instrument_code FOR UPDATE OF p LOOP
   IF r.price IS NULL OR r.price<=0 THEN RAISE EXCEPTION 'Missing investment liquidation quote'; END IF;
   v_price:=greatest(1,floor(r.quantity*r.price*0.8)::bigint);
   v_tx:=private.tennis_recovery_post_v1(p_player,v_price,'bankruptcy_investment_sale','investment:'||r.instrument_code||':'||p_day,p_day,jsonb_build_object('instrument_code',r.instrument_code,'quantity',r.quantity,'unit_price',r.price,'sale_price',v_price));
   INSERT INTO public.private_life_investment_trades(player_id,instrument_code,side,quantity,unit_price,gross_amount,realized_pnl,finance_transaction_id,game_absolute_day,quote_as_of,request_key,metadata)
   VALUES(p_player,r.instrument_code,'sell',r.quantity,r.price*0.8,v_price,v_price-r.cost_basis,v_tx,p_day,r.quote_as_of,'bankruptcy:'||r.instrument_code||':'||p_day,jsonb_build_object('forced_sale',true));
   DELETE FROM public.private_life_investment_positions WHERE player_id=p_player AND instrument_code=r.instrument_code;
   v_total:=v_total+v_price; v_asset_count:=v_asset_count+1;
 END LOOP;
 -- Loan liabilities become a separately tracked residual claim, never negative cash.
 SELECT coalesce(sum(principal_remaining+interest_remaining),0) INTO v_debt FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND status='active';
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
 v_pay:=least(v_balance,v_debt);
 IF v_pay>0 THEN PERFORM private.tennis_recovery_post_v1(p_player,-v_pay,'bankruptcy_debt_settlement','loan-settlement:'||p_day,p_day,jsonb_build_object('debt',v_debt)); END IF;
 IF v_debt>v_pay THEN INSERT INTO private.tennis_recovery_debt_claims_v1 VALUES(p_player,'loans:'||p_day,v_debt,v_debt-v_pay,p_day); END IF;
 UPDATE private.tennis_emergency_loans_v1 SET status='liquidated',principal_remaining=0,interest_remaining=0 WHERE player_id=p_player AND status='active';
 -- Pay earned salaries from any remaining liquidation proceeds. Never label an unpaid salary posted.
 FOR r IN SELECT e.contract_id,e.game_absolute_day,e.amount FROM public.staff_financial_events e
   WHERE e.player_id=p_player AND e.event_type='weekly_salary' AND e.status='pending'
   ORDER BY e.game_absolute_day,e.contract_id FOR UPDATE LOOP
   SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
   IF v_balance<r.amount THEN EXIT; END IF;
   PERFORM private.tennis_recovery_post_v1(p_player,-r.amount,'bankruptcy_salary_settlement',
     'salary:'||r.contract_id||':'||r.game_absolute_day,p_day,jsonb_build_object('contract_id',r.contract_id,'due_day',r.game_absolute_day));
   UPDATE public.staff_financial_events SET status='posted',posted_at=now()
   WHERE player_id=p_player AND contract_id=r.contract_id AND event_type='weekly_salary' AND game_absolute_day=r.game_absolute_day AND status='pending';
 END LOOP;
 -- Terminate contracts without a new penalty; earned wages remain outstanding.
 WITH ended AS (UPDATE public.player_staff_contracts SET status='terminated',terminated_at=now(),updated_at=now() WHERE player_id=p_player AND status='active' RETURNING staff_id)
 UPDATE public.staff_members s SET status='available',current_player_id=NULL FROM ended e WHERE s.id=e.staff_id AND s.current_player_id=p_player;
 UPDATE public.player_skills SET morale=greatest(1,morale-20),updated_at=now() WHERE player_id=p_player;
 SELECT greatest(600,round(coalesce(b.apartment_base_price,120000)::numeric*0.01)::bigint) INTO v_rent FROM public.players p LEFT JOIN LATERAL public.private_life_country_property_baseline_v1(p.country_code) b ON true WHERE p.id=p_player;
 UPDATE private.tennis_financial_recovery_state_v1 SET bankruptcy_day=p_day,renting_since_day=p_day,monthly_rent=coalesce(v_rent,1200),residual_debt=v_debt-v_pay,updated_at=now() WHERE player_id=p_player;
 PERFORM private.tennis_recovery_notify_v1(p_player,'bankruptcy','bankruptcy:'||p_day,jsonb_build_object('obligation_key',p_obligation_key));
 PERFORM private.tennis_recovery_notify_v1(p_player,'liquidation','liquidation:'||p_day,jsonb_build_object('proceeds',v_total,'asset_count',v_asset_count,'settled',v_pay,'remaining_debt',v_debt-v_pay));
 PERFORM private.tennis_recovery_notify_v1(p_player,'rental','rental:'||p_day,jsonb_build_object('monthly_rent',coalesce(v_rent,1200)));
 RETURN true;
END $f$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_cover_v1(p_player uuid,p_required bigint,p_key text,p_day integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_before integer; v_after integer;
BEGIN
 SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF coalesce(v_balance,0)>=p_required THEN RETURN true; END IF;
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN false; END IF;
 SELECT count(*) INTO v_before FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 IF private.tennis_recovery_issue_loan_v1(p_player,p_required,p_key,p_day) THEN RETURN true; END IF;
 SELECT count(*) INTO v_after FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 -- The third loan itself is not a bankruptcy trigger. A subsequent uncovered
 -- obligation, rather than a retry of the same loan-triggering obligation, is required.
 IF v_before=3 AND v_after=3 AND NOT EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND loan_no=3 AND obligation_key=p_key AND issued_day=p_day) THEN
   BEGIN
     PERFORM private.tennis_recovery_bankruptcy_v1(p_player,p_day,p_key);
     PERFORM public.resolve_system_incident_by_dedupe_v1('financial-recovery-liquidation:'||p_player,'Financial liquidation completed.');
   EXCEPTION WHEN OTHERS THEN
     -- Atomic subtransaction: leave assets, debt, and cash intact on a technical error.
     PERFORM public.raise_system_incident_v1('financial-recovery:v1','high','Financial liquidation could not be completed',SQLERRM,'financial-recovery-liquidation:'||p_player,jsonb_build_object('sqlstate',SQLSTATE,'player_id',p_player));
     RETURN false;
   END;
 END IF;
 SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
 RETURN coalesce(v_balance,0)>=p_required;
END $f$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_process_player_v1(p_player uuid,p_day integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE r record; v_state private.tennis_financial_recovery_state_v1%ROWTYPE; v_balance bigint; v_key text; v_due integer; v_pay bigint; v_principal bigint; v_interest bigint; v_remaining bigint; v_debt bigint; v_count integer:=0; v_rent bigint;
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 PERFORM public.ensure_player_career_finance_v1(p_player);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF v_balance<2500 THEN PERFORM private.tennis_recovery_notify_v1(p_player,'low_balance','low:'||(p_day/7),jsonb_build_object('balance',v_balance)); END IF;
 SELECT * INTO v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('status','healthy'); END IF;
 -- At most one installment per player per seven game days, oldest active loan first.
 FOR r IN SELECT * FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND status='active' ORDER BY loan_no LOOP
   v_due:=greatest(r.issued_day+(r.installments_paid+1)*7,coalesce(r.last_installment_day+7,r.issued_day+7),coalesce(v_state.last_repayment_day+7,r.issued_day+7));
   IF v_due>p_day THEN EXIT; END IF;
   v_key:='installment:'||r.loan_no||':'||(r.installments_paid+1);
   IF NOT private.tennis_recovery_cover_v1(p_player,2500,v_key,p_day) THEN
     IF EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND loan_no=r.loan_no AND status='active') THEN
       PERFORM private.tennis_recovery_notify_v1(p_player,'missed_repayment','missed:'||v_key,jsonb_build_object('loan_no',r.loan_no,'amount',2500));
     END IF;
     EXIT;
   END IF;
   IF NOT EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND loan_no=r.loan_no AND status='active') THEN CONTINUE; END IF;
   v_principal:=least(2000,r.principal_remaining); v_interest:=least(500,r.interest_remaining);
   IF v_principal>0 THEN PERFORM private.tennis_recovery_post_v1(p_player,-v_principal,'emergency_loan_repayment',v_key||':principal',p_day,jsonb_build_object('loan_no',r.loan_no)); END IF;
   IF v_interest>0 THEN PERFORM private.tennis_recovery_post_v1(p_player,-v_interest,'emergency_loan_interest',v_key||':interest',p_day,jsonb_build_object('loan_no',r.loan_no)); END IF;
   v_remaining:=r.principal_remaining+r.interest_remaining-v_principal-v_interest;
   UPDATE private.tennis_emergency_loans_v1 SET principal_remaining=principal_remaining-v_principal,interest_remaining=interest_remaining-v_interest,installments_paid=installments_paid+1,last_installment_day=p_day,status=CASE WHEN v_remaining=0 THEN 'repaid' ELSE 'active' END WHERE player_id=p_player AND loan_no=r.loan_no;
   UPDATE private.tennis_financial_recovery_state_v1 SET last_repayment_day=p_day,updated_at=now() WHERE player_id=p_player;
   PERFORM private.tennis_recovery_notify_v1(p_player,'repayment',v_key,jsonb_build_object('loan_no',r.loan_no,'amount',v_principal+v_interest,'remaining_debt',v_remaining));
   IF v_remaining=0 THEN PERFORM private.tennis_recovery_notify_v1(p_player,'loan_repaid','repaid:'||r.loan_no,jsonb_build_object('loan_no',r.loan_no)); END IF;
   v_count:=v_count+1;
   EXIT;
 END LOOP;
 SELECT * INTO STRICT v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player;
 IF v_state.renting_since_day IS NOT NULL THEN
   -- Stop rental accrual on purchase of an owned residence, not merely a premium trial.
   SELECT min(a.purchase_absolute_day) INTO v_due FROM public.private_life_player_assets a JOIN public.private_life_asset_catalog c ON c.code=a.catalog_code WHERE a.player_id=p_player AND a.sold_absolute_day IS NULL AND a.acquisition_type<>'starter_home' AND c.category IN ('apartment','house_villa') AND a.purchase_absolute_day>=v_state.renting_since_day;
   FOR r IN SELECT d.day FROM generate_series(v_state.renting_since_day+1,least(p_day,coalesce(v_due-1,p_day))) d(day) CROSS JOIN LATERAL public.absolute_game_day_v1(d.day) gd WHERE gd.day=1 LOOP
     INSERT INTO private.tennis_recovery_rent_periods_v1 VALUES(p_player,r.day,v_state.monthly_rent,'pending') ON CONFLICT DO NOTHING;
   END LOOP;
   IF v_due IS NOT NULL THEN
     UPDATE private.tennis_financial_recovery_state_v1 SET renting_since_day=NULL,monthly_rent=0,updated_at=now() WHERE player_id=p_player;
     PERFORM private.tennis_recovery_notify_v1(p_player,'rent_ended','rent-ended:'||v_due,'{}');
   END IF;
 END IF;
 FOR r IN SELECT * FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=p_player AND status='pending' ORDER BY due_day LOOP
   SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
   IF v_balance<r.amount THEN PERFORM private.tennis_recovery_notify_v1(p_player,'insufficient','rent-due:'||r.due_day,jsonb_build_object('required',r.amount,'balance',v_balance)); EXIT; END IF;
   PERFORM private.tennis_recovery_post_v1(p_player,-r.amount,'monthly_apartment_rent','rent:'||r.due_day,p_day,jsonb_build_object('due_day',r.due_day));
   UPDATE private.tennis_recovery_rent_periods_v1 SET status='posted' WHERE player_id=p_player AND due_day=r.due_day;
   PERFORM private.tennis_recovery_notify_v1(p_player,'rent','rent:'||r.due_day,jsonb_build_object('amount',r.amount));
 END LOOP;
 -- Recover residual loan debt from available cash above a small operating reserve.
 -- Pending salary/rent obligations take priority over residual unsecured debt.
 IF NOT EXISTS(SELECT 1 FROM public.staff_financial_events WHERE player_id=p_player AND status='pending')
 AND NOT EXISTS(SELECT 1 FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=p_player AND status='pending') THEN
   FOR r IN SELECT * FROM private.tennis_recovery_debt_claims_v1 WHERE player_id=p_player AND remaining>0 ORDER BY created_day,claim_key FOR UPDATE LOOP
     SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
     v_pay:=least(r.remaining,greatest(0,v_balance-2500));
     IF v_pay<=0 THEN EXIT; END IF;
     v_key:='debt:'||r.claim_key||':'||r.remaining;
     PERFORM private.tennis_recovery_post_v1(p_player,-v_pay,'bankruptcy_debt_recovery',v_key,p_day,jsonb_build_object('claim_key',r.claim_key,'remaining',r.remaining-v_pay));
     UPDATE private.tennis_recovery_debt_claims_v1 SET remaining=remaining-v_pay WHERE player_id=p_player AND claim_key=r.claim_key;
     PERFORM private.tennis_recovery_notify_v1(p_player,'debt_recovery',v_key,jsonb_build_object('amount',v_pay,'remaining_debt',r.remaining-v_pay));
   END LOOP;
   SELECT coalesce(sum(remaining),0) INTO v_debt FROM private.tennis_recovery_debt_claims_v1 WHERE player_id=p_player;
   IF v_state.residual_debt>0 AND v_debt=0 THEN PERFORM private.tennis_recovery_notify_v1(p_player,'debt_cleared','debt-cleared:'||v_state.bankruptcy_day,'{}'); END IF;
   UPDATE private.tennis_financial_recovery_state_v1 SET residual_debt=v_debt,updated_at=now() WHERE player_id=p_player;
 END IF;
 RETURN jsonb_build_object('status','processed','installments',v_count);
END $f$;

CREATE OR REPLACE FUNCTION private.tennis_recovery_process_all_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_day integer; r record; v_n integer:=0;
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis-financial-recovery-v1',0)) THEN RETURN jsonb_build_object('status','already_running'); END IF;
 SELECT public.game_day_absolute_v1(season,month,day) INTO v_day FROM public.get_current_game_day_internal_v1();
 FOR r IN SELECT p.id FROM public.players p WHERE p.player_type='human' AND p.owner_user_id IS NOT NULL ORDER BY p.id LOOP
   BEGIN
     PERFORM private.tennis_recovery_process_player_v1(r.id,v_day); v_n:=v_n+1;
     PERFORM public.resolve_system_incident_by_dedupe_v1('financial-recovery:'||r.id,'Financial recovery check completed.');
   EXCEPTION WHEN OTHERS THEN
     PERFORM public.raise_system_incident_v1('financial-recovery:v1','high','Financial recovery worker failed',SQLERRM,'financial-recovery:'||r.id,jsonb_build_object('sqlstate',SQLSTATE,'player_id',r.id));
   END;
 END LOOP;
 RETURN jsonb_build_object('status','processed','players',v_n);
END $f$;

-- Read-only dashboard, owner scoped. Guests use the authenticated role.
CREATE OR REPLACE FUNCTION public.get_my_financial_recovery_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_player uuid; v_state private.tennis_financial_recovery_state_v1%ROWTYPE; v_loans jsonb; v_count integer; v_debt bigint; v_salary bigint; v_rent bigint; v_balance bigint;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 SELECT id INTO v_player FROM public.players WHERE owner_user_id=auth.uid() AND player_type='human' ORDER BY created_at DESC LIMIT 1;
 IF v_player IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=v_player;
 SELECT count(*),coalesce(sum(principal_remaining+interest_remaining),0),coalesce(jsonb_agg(jsonb_build_object('number',loan_no,'status',status,'remaining',principal_remaining+interest_remaining,'issued_day',issued_day,'installments_paid',installments_paid) ORDER BY loan_no),'[]') INTO v_count,v_debt,v_loans FROM private.tennis_emergency_loans_v1 WHERE player_id=v_player;
 SELECT coalesce(sum(amount),0) INTO v_salary FROM public.staff_financial_events WHERE player_id=v_player AND status='pending' AND event_type='weekly_salary';
 SELECT coalesce(sum(amount),0) INTO v_rent FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=v_player AND status='pending';
 SELECT balance INTO v_balance FROM public.player_career_finance_accounts WHERE player_id=v_player;
 RETURN jsonb_build_object('enabled',(SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),'balance',coalesce(v_balance,0),'loans_used',v_count,'loans_remaining',3-v_count,'loan_debt',v_debt,'residual_debt',coalesce(v_state.residual_debt,0),'pending_salary',v_salary,'pending_rent',v_rent,'bankruptcy_day',v_state.bankruptcy_day,'renting',v_state.renting_since_day IS NOT NULL,'monthly_rent',coalesce(v_state.monthly_rent,0),'loans',v_loans);
END $f$;
REVOKE ALL ON FUNCTION public.get_my_financial_recovery_v1() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_my_financial_recovery_v1() TO authenticated,service_role;
REVOKE ALL ON FUNCTION private.tennis_recovery_notify_v1(uuid,text,text,jsonb),private.tennis_recovery_post_v1(uuid,bigint,text,text,integer,jsonb),private.tennis_recovery_issue_loan_v1(uuid,bigint,text,integer),private.tennis_recovery_bankruptcy_v1(uuid,integer,text),private.tennis_recovery_cover_v1(uuid,bigint,text,integer),private.tennis_recovery_process_player_v1(uuid,integer),private.tennis_recovery_process_all_v1() FROM PUBLIC,anon,authenticated;
-- Salary adapter intentionally remains off until the acceptance suite is passed.
DO $adapter$
DECLARE v_def text;
BEGIN
 v_def:=pg_get_functiondef('public.process_staff_weekly_salary_events_v1()'::regprocedure);
 IF position('IF v_balance<c.weekly_salary OR EXISTS (' IN v_def)=0 THEN RAISE EXCEPTION 'Expected salary safeguard missing'; END IF;
 v_def:=replace(v_def,'IF v_balance<c.weekly_salary OR EXISTS (','IF EXISTS(SELECT 1 FROM public.staff_financial_events e WHERE e.contract_id=c.contract_id AND e.event_type=''weekly_salary'' AND e.game_absolute_day=c.due_day AND e.status=''posted'') THEN CONTINUE; END IF;
    IF EXISTS(SELECT 1 FROM public.staff_financial_events e WHERE e.player_id=c.player_id AND e.event_type=''weekly_salary'' AND e.status=''pending'' AND (e.game_absolute_day,e.contract_id)<(c.due_day,c.contract_id)) THEN v_pending:=v_pending+1; CONTINUE; END IF;
    IF v_balance<c.weekly_salary THEN
      PERFORM private.tennis_recovery_cover_v1(c.player_id,c.weekly_salary,v_key,v_abs);
      SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=c.player_id FOR UPDATE;
      IF EXISTS(SELECT 1 FROM public.staff_financial_events e WHERE e.contract_id=c.contract_id AND e.event_type=''weekly_salary'' AND e.game_absolute_day=c.due_day AND e.status=''posted'') THEN CONTINUE; END IF;
    END IF;
    IF v_balance<c.weekly_salary OR EXISTS (');
 v_def:=replace(v_def,'WHERE pc.status IN (''active'',''expired'')','WHERE (pc.status IN (''active'',''expired'') OR EXISTS (SELECT 1 FROM public.staff_financial_events pending WHERE pending.contract_id=pc.id AND pending.event_type=''weekly_salary'' AND pending.game_absolute_day=days.due_day AND pending.status=''pending''))');
 -- Record overdue salary cash movements on the actual payment day, not the original due day.
 v_def:=replace(v_def,'jsonb_build_object(''contract_id'',c.contract_id),true,c.due_day)','jsonb_build_object(''contract_id'',c.contract_id,''original_due_day'',c.due_day),true,v_abs)');
 EXECUTE v_def;
END $adapter$;
-- Do not schedule destructive feature yet. Test worker manually in a disposable DB.
