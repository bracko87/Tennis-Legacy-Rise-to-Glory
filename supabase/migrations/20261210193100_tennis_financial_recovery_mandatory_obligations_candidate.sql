-- Candidate integration of mandatory obligations. Never invent cash or treat a debt as a posted expense.
CREATE TABLE IF NOT EXISTS private.tennis_mandatory_obligations_v1 (
 player_id uuid NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
 obligation_key text NOT NULL,
 amount bigint NOT NULL CHECK(amount>0),
 category text NOT NULL, subcategory text NOT NULL, description text NOT NULL,
 source_type text NOT NULL, source_id text NOT NULL, due_day integer NOT NULL,
 metadata jsonb NOT NULL DEFAULT '{}',
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','posted','cancelled')),
 finance_transaction_id uuid REFERENCES public.career_finance_transactions(id) ON DELETE SET NULL,
 paid_day integer,
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(player_id,obligation_key)
);
ALTER TABLE private.tennis_mandatory_obligations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_mandatory_obligations_v1 FROM PUBLIC,anon,authenticated;
-- A tax period is assessed even if unpaid; do not manufacture a settlement date.
ALTER TABLE public.career_tax_periods ALTER COLUMN settled_absolute_day DROP NOT NULL;

CREATE OR REPLACE FUNCTION private.tennis_recovery_charge_mandatory_v1(
 p_player_id uuid,p_amount bigint,p_category text,p_subcategory text,p_description text,p_source_type text,p_source_id text,p_idempotency_key text,p_metadata jsonb DEFAULT '{}',p_require_funds boolean DEFAULT true,p_game_absolute_day integer DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_due integer; v_day integer; v_balance bigint; v_post jsonb; v_claim private.tennis_mandatory_obligations_v1%ROWTYPE; v_tx public.career_finance_transactions%ROWTYPE;
BEGIN
 IF NOT (SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id) THEN
   RETURN public.post_career_finance_transaction_v1(p_player_id,p_amount,p_category,p_subcategory,p_description,p_source_type,p_source_id,p_idempotency_key,p_metadata,p_require_funds,p_game_absolute_day);
 END IF;
 IF p_amount>=0 OR p_idempotency_key IS NULL OR NOT (
   (p_category='travel' AND p_source_type='travel_leg') OR
   (p_category='hotel' AND p_subcategory='tournament_hotel' AND p_source_type='tournament') OR
   (p_category='tax' AND p_subcategory='monthly_income_tax' AND p_source_type='career_tax') OR
   (p_category='private_life' AND p_subcategory='monthly_costs' AND p_source_type='private_life_monthly_costs') OR
   (p_category='private_life' AND p_subcategory='relocation' AND p_source_type='private_life_asset')
 ) THEN RAISE EXCEPTION 'Unsupported mandatory obligation'; END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO v_day FROM public.get_current_game_day_internal_v1() d;
 v_due:=coalesce(p_game_absolute_day,v_day);
 PERFORM public.ensure_player_career_finance_v1(p_player_id);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player_id FOR UPDATE;
 SELECT * INTO v_tx FROM public.career_finance_transactions WHERE player_id=p_player_id AND idempotency_key=p_idempotency_key;
 IF FOUND THEN RETURN jsonb_build_object('status','already_posted','transaction_id',v_tx.id,'amount',v_tx.amount,'balance',v_balance); END IF;
 INSERT INTO private.tennis_mandatory_obligations_v1(player_id,obligation_key,amount,category,subcategory,description,source_type,source_id,due_day,metadata)
 VALUES(p_player_id,p_idempotency_key,-p_amount,p_category,p_subcategory,p_description,p_source_type,p_source_id,v_due,coalesce(p_metadata,'{}'))
 ON CONFLICT DO NOTHING;
 SELECT * INTO STRICT v_claim FROM private.tennis_mandatory_obligations_v1 WHERE player_id=p_player_id AND obligation_key=p_idempotency_key FOR UPDATE;
 IF v_claim.status='cancelled' THEN RETURN jsonb_build_object('status','cancelled','transaction_id',null); END IF;
 IF v_claim.amount<>-p_amount OR v_claim.category<>p_category OR v_claim.source_type<>p_source_type THEN RAISE EXCEPTION 'Mandatory obligation changed after assessment'; END IF;
 IF NOT private.tennis_recovery_cover_v1(p_player_id,v_claim.amount,p_idempotency_key,v_day) THEN
   RETURN jsonb_build_object('status','pending','transaction_id',null,'amount',p_amount,'obligation_key',p_idempotency_key);
 END IF;
 v_post:=public.post_career_finance_transaction_v1(p_player_id,-v_claim.amount,v_claim.category,v_claim.subcategory,v_claim.description,v_claim.source_type,v_claim.source_id,v_claim.obligation_key,v_claim.metadata||jsonb_build_object('original_due_day',v_claim.due_day,'taxable',false),true,v_day);
 UPDATE private.tennis_mandatory_obligations_v1 SET status='posted',finance_transaction_id=(v_post->>'transaction_id')::uuid,paid_day=v_day WHERE player_id=p_player_id AND obligation_key=p_idempotency_key;
 RETURN v_post;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_charge_mandatory_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,integer) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION private.tennis_recovery_settle_obligations_v1(p_player uuid,p_day integer)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE r record; v_result jsonb; v_n integer:=0; v_tx uuid;
BEGIN
 FOR r IN SELECT * FROM private.tennis_mandatory_obligations_v1 WHERE player_id=p_player AND status='pending' ORDER BY due_day,obligation_key LOOP
   v_result:=private.tennis_recovery_charge_mandatory_v1(r.player_id,-r.amount,r.category,r.subcategory,r.description,r.source_type,r.source_id,r.obligation_key,r.metadata,true,r.due_day);
   IF v_result->>'status' NOT IN ('posted','already_posted') THEN CONTINUE; END IF;
   v_tx:=(v_result->>'transaction_id')::uuid;
   IF r.source_type='career_tax' THEN
     UPDATE public.career_tax_periods SET transaction_id=v_tx,settled_absolute_day=p_day WHERE player_id=p_player AND season=(r.metadata->>'tax_period_season')::integer AND month=(r.metadata->>'tax_period_month')::integer AND transaction_id IS NULL;
   ELSIF r.source_type='private_life_monthly_costs' THEN
     UPDATE public.private_life_asset_events SET finance_transaction_id=v_tx,metadata=metadata||jsonb_build_object('settlement_status','posted')
     WHERE player_id=p_player AND event_type='running_cost' AND event_key='running_cost:'||(r.metadata->>'season')||':'||(r.metadata->>'month') AND finance_transaction_id IS NULL;
   END IF;
   PERFORM private.tennis_recovery_notify_v1(p_player,'debt_recovery','obligation-paid:'||r.obligation_key,jsonb_build_object('amount',r.amount,'remaining_debt',0));
   v_n:=v_n+1;
 END LOOP;
 RETURN v_n;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_settle_obligations_v1(uuid,integer) FROM PUBLIC,anon,authenticated;

-- Cancel only never-paid claims when a tournament is cancelled. Paid charges remain
-- eligible for the existing refund routine. Cancellation is safe to replay.
CREATE OR REPLACE FUNCTION private.tennis_recovery_cancel_tournament_claims_v1(p_player uuid,p_competition uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_count integer;
BEGIN
 PERFORM 1 FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 UPDATE private.tennis_mandatory_obligations_v1 o SET status='cancelled'
 WHERE o.player_id=p_player AND o.status='pending'
   AND (o.source_id=p_competition::text OR o.metadata->>'competition_id'=p_competition::text OR
      (o.source_type='travel_leg' AND EXISTS(SELECT 1 FROM public.player_travel_legs l WHERE l.player_id=p_player AND l.id::text=o.source_id AND (l.source_reference_id=p_competition::text OR l.destination_reference_id=p_competition::text))))
   AND NOT EXISTS(SELECT 1 FROM public.career_finance_transactions t WHERE t.player_id=p_player AND t.idempotency_key=o.obligation_key);
 GET DIAGNOSTICS v_count=ROW_COUNT;
 RETURN v_count;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_cancel_tournament_claims_v1(uuid,uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION private.tennis_recovery_cancel_unused_leg_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
BEGIN
 IF OLD.status='planned' AND (TG_OP='DELETE' OR NEW.status='cancelled') THEN
   UPDATE private.tennis_mandatory_obligations_v1 o SET status='cancelled'
   WHERE o.player_id=OLD.player_id AND o.source_type='travel_leg' AND o.source_id=OLD.id::text AND o.status='pending'
     AND NOT EXISTS(SELECT 1 FROM public.career_finance_transactions t WHERE t.player_id=OLD.player_id AND t.idempotency_key=o.obligation_key);
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_cancel_unused_leg_v1() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS trg_tennis_recovery_cancel_unused_leg_v1 ON public.player_travel_legs;
CREATE TRIGGER trg_tennis_recovery_cancel_unused_leg_v1 AFTER UPDATE OF status OR DELETE ON public.player_travel_legs FOR EACH ROW EXECUTE FUNCTION private.tennis_recovery_cancel_unused_leg_v1();

DO $refund$
DECLARE v_def text;
BEGIN
 v_def:=pg_get_functiondef('public.refund_tournament_cancellation_costs_v1(uuid,uuid,text)'::regprocedure);
 IF strpos(v_def,'begin'||chr(10)||'  for r in')=0 THEN RAISE EXCEPTION 'Refund integration anchor changed'; END IF;
 v_def:=replace(v_def,'begin'||chr(10)||'  for r in','begin'||chr(10)||'  perform private.tennis_recovery_cancel_tournament_claims_v1(p_player_id,p_competition_id);'||chr(10)||'  for r in');
 EXECUTE v_def;
END $refund$;

-- Patch only known scheduled mandatory expense callers; voluntary purchases and contract
-- offers continue to use normal funds checks and never borrow automatically.
DO $adapt$
DECLARE v_def text; v_name regprocedure;
BEGIN
 FOREACH v_name IN ARRAY ARRAY[
  'public.process_travel_leg_v1(uuid)'::regprocedure,
  'public.post_tournament_hotel_night_v1(uuid,uuid,integer)'::regprocedure,
  'public.process_due_career_tax_v1(uuid,integer)'::regprocedure,
  'public.process_private_life_running_costs_for_player_v1(uuid,integer)'::regprocedure,
  'public.process_due_lifestyle_moves_v1()'::regprocedure
 ] LOOP
   v_def:=pg_get_functiondef(v_name);
   IF strpos(v_def,'public.post_career_finance_transaction_v1(')=0 THEN RAISE EXCEPTION 'Mandatory caller changed: %',v_name; END IF;
   v_def:=replace(v_def,'public.post_career_finance_transaction_v1(','private.tennis_recovery_charge_mandatory_v1(');
   IF v_name='public.process_due_career_tax_v1(uuid,integer)'::regprocedure THEN
     IF strpos(v_def,'r.due_abs,v_through,v_tx)')=0 THEN RAISE EXCEPTION 'Tax settlement anchor changed'; END IF;
     v_def:=replace(v_def,'r.due_abs,v_through,v_tx)','r.due_abs,case when v_tax=0 or v_tx is not null then v_through else null end,v_tx)');
     v_def:=replace(v_def,'v_total:=v_total+v_tax;','v_total:=v_total+case when v_tx is not null then v_tax else 0 end;');
   ELSIF v_name='public.process_private_life_running_costs_for_player_v1(uuid,integer)'::regprocedure THEN
     IF strpos(v_def,'perform public.emit_notification_v1(')=0 OR strpos(v_def,'v_all_events:=v_all_events+v_count;')=0 THEN RAISE EXCEPTION 'Running cost notification anchor changed'; END IF;
     v_def:=replace(v_def,'''aggregated_finance_transaction'',true','''aggregated_finance_transaction'',true,''settlement_status'',case when v_tx is null then ''pending'' else ''posted'' end');
     v_def:=replace(v_def,'perform public.emit_notification_v1(','if v_tx is not null then perform public.emit_notification_v1(');
     v_def:=replace(v_def,'v_all_events:=v_all_events+v_count;','end if; v_all_events:=v_all_events+v_count;');
     v_def:=replace(v_def,'v_all_total:=v_all_total+v_total;','v_all_total:=v_all_total+case when v_tx is not null then v_total else 0 end;');
   ELSIF v_name='public.process_due_lifestyle_moves_v1()'::regprocedure THEN
     -- Bankruptcy during a relocation may have sold the planned new home.
     v_def:=replace(v_def,'update public.player_lifestyle_state set active_residence_asset_id=x.pending_residence_asset_id,','if not exists(select 1 from public.private_life_player_assets where id=x.pending_residence_asset_id and sold_absolute_day is null) then continue; end if;
 update public.player_lifestyle_state set active_residence_asset_id=x.pending_residence_asset_id,');
   END IF;
   EXECUTE v_def;
 END LOOP;
 -- Collect pending obligations before debt recovery and expose them to the Finance UI.
 v_def:=pg_get_functiondef('private.tennis_recovery_process_player_v1(uuid,integer)'::regprocedure);
 IF strpos(v_def,'SELECT * INTO v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;')=0 THEN RAISE EXCEPTION 'Recovery worker changed'; END IF;
 v_def:=replace(v_def,'SELECT * INTO v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;','PERFORM private.tennis_recovery_settle_obligations_v1(p_player,p_day);
 SELECT * INTO v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;');
 v_def:=replace(v_def,'IF NOT EXISTS(SELECT 1 FROM public.staff_financial_events WHERE player_id=p_player AND status=''pending'')','IF NOT EXISTS(SELECT 1 FROM private.tennis_mandatory_obligations_v1 WHERE player_id=p_player AND status=''pending'') AND NOT EXISTS(SELECT 1 FROM public.staff_financial_events WHERE player_id=p_player AND status=''pending'')');
 EXECUTE v_def;
 -- Include all pending mandatory charges in the owner-scoped recovery balance.
 v_def:=pg_get_functiondef('public.get_my_financial_recovery_v1()'::regprocedure);
 IF strpos(v_def,'''pending_rent'',v_rent')=0 THEN RAISE EXCEPTION 'Financial status RPC changed'; END IF;
 v_def:=replace(v_def,'''pending_rent'',v_rent','''pending_rent'',v_rent,''pending_obligations'',(SELECT coalesce(sum(amount),0) FROM private.tennis_mandatory_obligations_v1 WHERE player_id=v_player AND status=''pending'')');
 EXECUTE v_def;
 -- Prevent a premium trial from granting a replacement starter residence after bankruptcy.
 v_def:=pg_get_functiondef('public.ensure_private_life_starter_home_v1(uuid)'::regprocedure);
 IF strpos(v_def,'select id,owner_user_id,player_type,country_code,home_city')=0 THEN RAISE EXCEPTION 'Starter home function changed'; END IF;
 v_def:=replace(v_def,'select id,owner_user_id,player_type,country_code,home_city','if exists(select 1 from private.tennis_financial_recovery_state_v1 where player_id=p_player_id and bankruptcy_day is not null) then return null; end if;
  select id,owner_user_id,player_type,country_code,home_city');
 EXECUTE v_def;
 -- Property purchases are blocked while bankruptcy obligations remain outstanding.
 v_def:=pg_get_functiondef('public.buy_private_life_asset_v2(text,text)'::regprocedure);
 IF strpos(v_def,'v_location_priced:=coalesce')=0 THEN RAISE EXCEPTION 'Property purchase function changed'; END IF;
 v_def:=replace(v_def,'v_location_priced:=coalesce','if v_asset.category in (''apartment'',''house_villa'') and exists(select 1 from private.tennis_financial_recovery_state_v1 r where r.player_id=v_player and r.bankruptcy_day is not null and (r.residual_debt>0 or exists(select 1 from private.tennis_mandatory_obligations_v1 o where o.player_id=v_player and o.status=''pending'') or exists(select 1 from public.staff_financial_events e where e.player_id=v_player and e.status=''pending'') or exists(select 1 from private.tennis_recovery_rent_periods_v1 t where t.player_id=v_player and t.status=''pending''))) then raise exception ''FINANCIAL_RECOVERY_DEBT_OUTSTANDING''; end if;
  v_location_priced:=coalesce');
 EXECUTE v_def;
END $adapt$;


-- Serialize legacy reconciliation and recheck idempotency after the account lock.
DO $finance_lock$
DECLARE v_def text;
BEGIN
 v_def:=pg_get_functiondef('public.post_career_finance_transaction_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,integer)'::regprocedure);
 IF strpos(v_def,'select * into a from public.player_career_finance_accounts where player_id=p_player_id for update;')=0 THEN RAISE EXCEPTION 'Ledger account lock anchor changed'; END IF;
 v_def:=replace(v_def,'select * into a from public.player_career_finance_accounts where player_id=p_player_id for update;','select * into a from public.player_career_finance_accounts where player_id=p_player_id for update;
  select * into t from public.career_finance_transactions where player_id=p_player_id and idempotency_key=p_idempotency_key;
  if t.id is not null then return jsonb_build_object(''status'',''already_posted'',''transaction_id'',t.id,''amount'',t.amount,''balance'',a.balance); end if;');
 EXECUTE v_def;
 v_def:=pg_get_functiondef('public.reconcile_career_finance_running_balances_v1(uuid)'::regprocedure);
 IF strpos(v_def,'with ordered as (')=0 THEN RAISE EXCEPTION 'Ledger reconciliation anchor changed'; END IF;
 v_def:=replace(v_def,'with ordered as (','perform 1 from public.player_career_finance_accounts where player_id=p_player_id for update;
  with ordered as (');
 EXECUTE v_def;
END $finance_lock$;
