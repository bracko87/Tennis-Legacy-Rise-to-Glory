-- Synthetic PostgreSQL contract fixture. Never run on production.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA private;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('test.user_id',true),'')::uuid$$;
CREATE TABLE public.players(id uuid PRIMARY KEY, owner_user_id uuid, player_type text, created_at timestamptz DEFAULT now(), country_code text);
CREATE TABLE public.player_career_finance_accounts(player_id uuid PRIMARY KEY REFERENCES public.players(id),balance bigint NOT NULL CHECK(balance>=0));
CREATE TABLE public.career_finance_transactions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),player_id uuid REFERENCES public.players(id),category text NOT NULL,subcategory text NOT NULL,amount bigint NOT NULL,balance_before bigint NOT NULL,balance_after bigint NOT NULL,source_type text,source_id text,idempotency_key text NOT NULL,metadata jsonb NOT NULL DEFAULT '{}',is_taxable boolean NOT NULL,game_absolute_day integer NOT NULL,UNIQUE(player_id,idempotency_key));
CREATE TABLE public.career_taxable_categories(category text PRIMARY KEY,label text,is_active boolean NOT NULL);
INSERT INTO public.career_taxable_categories VALUES('prize_money','Prize money',true),('sponsorship','Sponsorship',true);
CREATE TABLE public.notification_catalog(code text PRIMARY KEY,category text,label text,reason text,trigger_event text,trigger_condition text,trigger_mechanism text,source_name text,title_template text,message_template text,default_route text,severity text,default_in_app boolean,default_email boolean,default_push boolean,is_user_configurable boolean,is_active boolean);
CREATE TABLE public.user_notifications(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid,player_id uuid,notification_code text,title text,message text,route text,payload jsonb,event_key text,UNIQUE(user_id,event_key));
CREATE FUNCTION public.emit_notification_v1(p_user_id uuid,p_player_id uuid,p_notification_code text,p_title text,p_message text,p_route text,p_payload jsonb,p_event_key text) RETURNS uuid LANGUAGE plpgsql AS $$DECLARE v_id uuid;BEGIN INSERT INTO public.user_notifications(user_id,player_id,notification_code,title,message,route,payload,event_key) VALUES(p_user_id,p_player_id,p_notification_code,p_title,p_message,p_route,p_payload,p_event_key) ON CONFLICT DO NOTHING RETURNING id INTO v_id;RETURN v_id;END$$;
CREATE FUNCTION public.ensure_player_career_finance_v1(p_player uuid) RETURNS jsonb LANGUAGE plpgsql AS $$BEGIN IF NOT EXISTS(SELECT 1 FROM public.players WHERE id=p_player AND player_type='human' AND owner_user_id IS NOT NULL) THEN RAISE EXCEPTION 'Invalid player';END IF;INSERT INTO public.player_career_finance_accounts VALUES(p_player,0) ON CONFLICT DO NOTHING;RETURN '{}'::jsonb;END$$;
CREATE FUNCTION public.post_career_finance_transaction_v1(p_player_id uuid,p_amount bigint,p_category text,p_subcategory text,p_description text,p_source_type text,p_source_id text,p_idempotency_key text,p_metadata jsonb DEFAULT '{}',p_require_funds boolean DEFAULT true,p_game_absolute_day integer DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$DECLARE a bigint;t public.career_finance_transactions%ROWTYPE;BEGIN PERFORM public.ensure_player_career_finance_v1(p_player_id);SELECT balance INTO a FROM public.player_career_finance_accounts WHERE player_id=p_player_id FOR UPDATE;SELECT * INTO t FROM public.career_finance_transactions WHERE player_id=p_player_id AND idempotency_key=p_idempotency_key;IF FOUND THEN RETURN jsonb_build_object('status','already_posted','transaction_id',t.id,'balance',a);END IF;IF p_amount=0 OR a+p_amount<0 THEN RAISE EXCEPTION 'Invalid cash transaction';END IF;UPDATE public.player_career_finance_accounts SET balance=a+p_amount WHERE player_id=p_player_id;INSERT INTO public.career_finance_transactions(player_id,category,subcategory,amount,balance_before,balance_after,source_type,source_id,idempotency_key,metadata,is_taxable,game_absolute_day) VALUES(p_player_id,p_category,p_subcategory,p_amount,a,a+p_amount,p_source_type,p_source_id,p_idempotency_key,p_metadata,p_amount>0 AND (coalesce((p_metadata->>'taxable')::boolean,false) OR EXISTS(SELECT 1 FROM public.career_taxable_categories WHERE category=p_category AND is_active)),coalesce(p_game_absolute_day,0)) RETURNING * INTO t;RETURN jsonb_build_object('status','posted','transaction_id',t.id,'balance',t.balance_after);END$$;
CREATE FUNCTION public.get_current_game_day_internal_v1() RETURNS TABLE(season integer,month smallint,day smallint) LANGUAGE sql AS $$SELECT 1,1::smallint,coalesce(nullif(current_setting('test.game_day',true),'')::integer+1,1)::smallint$$;
CREATE FUNCTION public.game_day_absolute_v1(s integer,m smallint,d smallint) RETURNS integer LANGUAGE sql IMMUTABLE AS $$SELECT (s-1)*366+(m-1)*31+d-1$$;
CREATE FUNCTION public.absolute_game_day_v1(d integer) RETURNS TABLE(season integer,month integer,day integer) LANGUAGE sql IMMUTABLE AS $$SELECT 1,d/31+1,d%31+1$$;
CREATE TABLE public.staff_members(id uuid PRIMARY KEY,first_name text,last_name text,status text,current_player_id uuid);
CREATE TABLE public.player_staff_contracts(id uuid PRIMARY KEY,player_id uuid,staff_id uuid,start_absolute_day integer,end_absolute_day integer,weekly_salary integer,status text,terminated_at timestamptz,updated_at timestamptz DEFAULT now());
CREATE TABLE public.staff_financial_events(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),player_id uuid,contract_id uuid,event_type text,amount integer CHECK(amount>=0),status text CHECK(status IN('pending','posted')),game_absolute_day integer,posted_at timestamptz,UNIQUE(contract_id,event_type,game_absolute_day));
CREATE TABLE public.player_lifestyle_state(player_id uuid PRIMARY KEY,active_residence_asset_id uuid,pending_residence_asset_id uuid,pending_effective_absolute_day integer,preferred_travel_mode text,updated_at timestamptz);
CREATE TABLE public.private_life_asset_catalog(code text PRIMARY KEY,category text);
CREATE TABLE public.private_life_player_assets(id uuid PRIMARY KEY,player_id uuid,catalog_code text,purchase_absolute_day integer,purchase_price bigint,acquisition_type text,sold_absolute_day integer,sold_price bigint,sale_transaction_id uuid,updated_at timestamptz);
CREATE TABLE public.private_life_asset_sale_listings(id uuid PRIMARY KEY,player_id uuid,status text,cancelled_at timestamptz,updated_at timestamptz);
CREATE TABLE public.private_life_investment_positions(player_id uuid,instrument_code text,quantity numeric,cost_basis bigint,PRIMARY KEY(player_id,instrument_code));
CREATE TABLE public.private_life_investment_quotes(instrument_code text PRIMARY KEY,price numeric,quote_as_of timestamptz);
CREATE TABLE public.private_life_investment_trades(player_id uuid,instrument_code text,side text,quantity numeric,unit_price numeric,gross_amount bigint,realized_pnl bigint,finance_transaction_id uuid,game_absolute_day integer,quote_as_of timestamptz,request_key text,metadata jsonb);
CREATE TABLE public.player_skills(player_id uuid PRIMARY KEY,morale integer,updated_at timestamptz);
CREATE FUNCTION public.private_life_owned_asset_market_value_v2(p_asset uuid,p_day integer) RETURNS bigint LANGUAGE sql AS $$SELECT purchase_price FROM public.private_life_player_assets WHERE id=p_asset$$;
CREATE FUNCTION public.private_life_country_property_baseline_v1(p_country text) RETURNS TABLE(apartment_base_price bigint) LANGUAGE sql AS $$SELECT 120000::bigint$$;
CREATE TABLE public.system_incidents(dedupe_key text PRIMARY KEY,status text);
CREATE FUNCTION public.raise_system_incident_v1(p_process_key text,p_severity text,p_title text,p_message text,p_dedupe_key text,p_details jsonb) RETURNS uuid LANGUAGE plpgsql AS $$BEGIN INSERT INTO public.system_incidents VALUES(p_dedupe_key,'open') ON CONFLICT(dedupe_key) DO UPDATE SET status='open';RETURN gen_random_uuid();END$$;
CREATE FUNCTION public.resolve_system_incident_by_dedupe_v1(p_dedupe_key text,p_note text) RETURNS boolean LANGUAGE plpgsql AS $$BEGIN UPDATE public.system_incidents SET status='resolved' WHERE dedupe_key=p_dedupe_key;RETURN FOUND;END$$;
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
$function$
;
