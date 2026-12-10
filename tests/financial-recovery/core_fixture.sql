-- Synthetic PostgreSQL contract fixture. Never run on production.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA private;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('test.user_id',true),'')::uuid$$;
CREATE TABLE public.players(id uuid PRIMARY KEY, owner_user_id uuid, player_type text, created_at timestamptz DEFAULT now(), country_code text);
CREATE TABLE public.player_career_finance_accounts(player_id uuid PRIMARY KEY REFERENCES public.players(id),balance bigint NOT NULL CHECK(balance>=0),is_live boolean DEFAULT true,currency text DEFAULT 'USD',updated_at timestamptz DEFAULT now());
CREATE TABLE public.career_finance_transactions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),player_id uuid REFERENCES public.players(id),category text NOT NULL,subcategory text NOT NULL,amount bigint NOT NULL,balance_before bigint NOT NULL,balance_after bigint NOT NULL,source_type text,source_id text,idempotency_key text NOT NULL,metadata jsonb NOT NULL DEFAULT '{}',is_taxable boolean NOT NULL,game_absolute_day integer NOT NULL,season integer,month smallint,day smallint,description text,created_at timestamptz DEFAULT now(),UNIQUE(player_id,idempotency_key));
CREATE TABLE public.career_taxable_categories(category text PRIMARY KEY,label text,is_active boolean NOT NULL);
INSERT INTO public.career_taxable_categories VALUES('prize_money','Prize money',true),('sponsorship','Sponsorship',true);
CREATE TABLE public.notification_catalog(code text PRIMARY KEY,category text,label text,reason text,trigger_event text,trigger_condition text,trigger_mechanism text,source_name text,title_template text,message_template text,default_route text,severity text,default_in_app boolean,default_email boolean,default_push boolean,is_user_configurable boolean,is_active boolean);
CREATE TABLE public.user_notifications(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid,player_id uuid,notification_code text,title text,message text,route text,payload jsonb,event_key text,UNIQUE(user_id,event_key));
CREATE FUNCTION public.emit_notification_v1(p_user_id uuid,p_player_id uuid,p_notification_code text,p_title text,p_message text,p_route text,p_payload jsonb,p_event_key text) RETURNS uuid LANGUAGE plpgsql AS $$DECLARE v_id uuid;BEGIN INSERT INTO public.user_notifications(user_id,player_id,notification_code,title,message,route,payload,event_key) VALUES(p_user_id,p_player_id,p_notification_code,p_title,p_message,p_route,p_payload,p_event_key) ON CONFLICT DO NOTHING RETURNING id INTO v_id;RETURN v_id;END$$;
CREATE FUNCTION public.ensure_player_career_finance_v1(p_player uuid) RETURNS jsonb LANGUAGE plpgsql AS $$BEGIN IF NOT EXISTS(SELECT 1 FROM public.players WHERE id=p_player AND player_type='human' AND owner_user_id IS NOT NULL) THEN RAISE EXCEPTION 'Invalid player';END IF;INSERT INTO public.player_career_finance_accounts VALUES(p_player,0) ON CONFLICT DO NOTHING;RETURN '{}'::jsonb;END$$;
CREATE FUNCTION public.post_career_finance_transaction_v1(p_player_id uuid,p_amount bigint,p_category text,p_subcategory text,p_description text,p_source_type text,p_source_id text,p_idempotency_key text,p_metadata jsonb DEFAULT '{}',p_require_funds boolean DEFAULT true,p_game_absolute_day integer DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$DECLARE a bigint;t public.career_finance_transactions%ROWTYPE;BEGIN PERFORM public.ensure_player_career_finance_v1(p_player_id);SELECT balance INTO a FROM public.player_career_finance_accounts WHERE player_id=p_player_id FOR UPDATE;SELECT * INTO t FROM public.career_finance_transactions WHERE player_id=p_player_id AND idempotency_key=p_idempotency_key;IF FOUND THEN RETURN jsonb_build_object('status','already_posted','transaction_id',t.id,'balance',a);END IF;IF p_amount=0 OR a+p_amount<0 THEN RAISE EXCEPTION 'Invalid cash transaction';END IF;UPDATE public.player_career_finance_accounts SET balance=a+p_amount WHERE player_id=p_player_id;INSERT INTO public.career_finance_transactions(player_id,category,subcategory,amount,balance_before,balance_after,source_type,source_id,idempotency_key,metadata,is_taxable,game_absolute_day) VALUES(p_player_id,p_category,p_subcategory,p_amount,a,a+p_amount,p_source_type,p_source_id,p_idempotency_key,p_metadata,p_amount>0 AND (coalesce((p_metadata->>'taxable')::boolean,false) OR EXISTS(SELECT 1 FROM public.career_taxable_categories WHERE category=p_category AND is_active)),coalesce(p_game_absolute_day,0)) RETURNING * INTO t;RETURN jsonb_build_object('status','posted','transaction_id',t.id,'balance',t.balance_after);END$$;
CREATE FUNCTION public.get_current_game_day_internal_v1() RETURNS TABLE(season integer,month smallint,day smallint) LANGUAGE sql AS $$SELECT 1,(coalesce(nullif(current_setting('test.game_day',true),'')::integer,0)/31+1)::smallint,(coalesce(nullif(current_setting('test.game_day',true),'')::integer,0)%31+1)::smallint$$;
CREATE FUNCTION public.game_day_absolute_v1(s integer,m smallint,d smallint) RETURNS integer LANGUAGE sql IMMUTABLE AS $$SELECT (s-1)*366+(m-1)*31+d-1$$;
CREATE FUNCTION public.absolute_game_day_v1(d integer) RETURNS TABLE(season integer,month integer,day integer) LANGUAGE sql IMMUTABLE AS $$SELECT 1,d/31+1,d%31+1$$;
CREATE TABLE public.staff_members(id uuid PRIMARY KEY,first_name text,last_name text,status text,current_player_id uuid);
CREATE TABLE public.player_staff_contracts(id uuid PRIMARY KEY,player_id uuid,staff_id uuid,start_absolute_day integer,end_absolute_day integer,weekly_salary integer,status text,terminated_at timestamptz,updated_at timestamptz DEFAULT now());
CREATE TABLE public.staff_financial_events(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),player_id uuid,contract_id uuid,event_type text,amount integer CHECK(amount>=0),status text CHECK(status IN('pending','posted')),game_absolute_day integer,posted_at timestamptz,UNIQUE(contract_id,event_type,game_absolute_day));
CREATE TABLE public.player_lifestyle_state(player_id uuid PRIMARY KEY,active_residence_asset_id uuid,pending_residence_asset_id uuid,pending_effective_absolute_day integer,preferred_travel_mode text,updated_at timestamptz);
CREATE TABLE public.private_life_asset_catalog(code text PRIMARY KEY,category text,name text DEFAULT 'Test asset',annual_running_cost bigint DEFAULT 0);
CREATE TABLE public.private_life_player_assets(id uuid PRIMARY KEY,player_id uuid,catalog_code text,purchase_absolute_day integer,purchase_price bigint,acquisition_type text,sold_absolute_day integer,sold_price bigint,sale_transaction_id uuid,updated_at timestamptz,annual_running_cost_override bigint,created_at timestamptz DEFAULT now());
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

-- Isolated compatibility schema for mandatory expense and notification adapters.
CREATE TABLE auth.users(id uuid PRIMARY KEY,email text,email_confirmed_at timestamptz,is_anonymous boolean NOT NULL DEFAULT true);
CREATE TABLE public.user_language_preferences(user_id uuid PRIMARY KEY,locale text NOT NULL);
CREATE TABLE public.player_travel_legs(id uuid PRIMARY KEY,player_id uuid,source_reference_id text,destination_reference_id text,status text,departure_absolute_day integer,estimated_cost integer,purpose text,source_location_type text);
CREATE TABLE public.player_tournament_preparation_plans(player_id uuid,competition_id uuid);
CREATE TABLE public.player_location_state(player_id uuid PRIMARY KEY,location_type text);
CREATE TABLE public.private_life_property_locations(code text PRIMARY KEY);
CREATE TABLE public.career_tax_settings(id integer PRIMARY KEY,tax_rate numeric);
INSERT INTO public.career_tax_settings VALUES(1,0.18);
CREATE TABLE public.career_tax_periods(player_id uuid,season integer,month smallint,taxable_income bigint,tax_rate numeric,tax_amount bigint,due_absolute_day integer,settled_absolute_day integer NOT NULL,transaction_id uuid,UNIQUE(player_id,season,month));
CREATE TABLE public.private_life_asset_events(player_id uuid,player_asset_id uuid,event_type text,event_absolute_day integer,amount bigint,finance_transaction_id uuid,event_key text,title text,description text,metadata jsonb,UNIQUE(player_asset_id,event_key));
-- These are schema-compatible production routine bodies, with synthetic dependencies.
CREATE OR REPLACE FUNCTION public.buy_private_life_asset_v2(p_catalog_code text, p_location_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_player uuid; v_asset public.private_life_asset_catalog%rowtype; v_location public.private_life_property_locations%rowtype;
  v_owned_id uuid:=gen_random_uuid(); v_abs integer; gd record; v_fin jsonb; v_tx uuid;
  v_location_priced boolean:=false; v_rate_adjustment integer:=0;
  v_price bigint; v_running bigint; v_rate integer;
begin
  PERFORM public.assert_my_tennis_guest_access_v1();
  v_player:=public.private_life_current_player_v1();
  select * into v_asset from public.private_life_asset_catalog where code=p_catalog_code and active=true;
  if v_asset.code is null then raise exception 'Lifestyle asset not found.'; end if;
  v_location_priced:=coalesce((v_asset.metadata->>'location_priced')::boolean,false);
  if v_location_priced then
    if p_location_code is null or btrim(p_location_code)='' then raise exception 'Choose a property location.'; end if;
    select l.* into v_location
    from public.private_life_property_locations l
    where l.code=p_location_code and l.active=true
      and (
        l.marketplace_enabled=true
        or exists(
          select 1 from public.players p
          where p.id=v_player
            and upper(p.country_code)=upper(l.country_code)
            and lower(p.home_city)=lower(l.city)
        )
      );
    if v_location.code is null then raise exception 'Property location not found.'; end if;
    v_rate_adjustment:=coalesce((v_asset.metadata->>'value_rate_adjustment_bps')::integer,0);
    if v_asset.category not in ('apartment','house_villa') then raise exception 'Location pricing is only supported for property assets.'; end if;
    v_price:=public.private_life_property_effective_price_v1(v_asset.code,v_location.code);
    if coalesce(v_price,0)<=0 then raise exception 'Property price is unavailable.'; end if;
    v_rate:=greatest(-5000,least(5000,v_location.annual_value_rate_bps+v_rate_adjustment));
    if exists(select 1 from public.private_life_player_assets where player_id=v_player and catalog_code=v_asset.code and location_code=v_location.code and sold_absolute_day is null) then raise exception 'You already own this property type in this city.'; end if;
  else
    v_price:=v_asset.purchase_price; v_rate:=v_asset.annual_value_rate_bps;
    if exists(select 1 from public.private_life_player_assets where player_id=v_player and catalog_code=v_asset.code and location_code is null and sold_absolute_day is null) then raise exception 'You already own this asset.'; end if;
  end if;
  v_running:=public.private_life_monthly_ownership_cost_v1(v_asset.category,v_price)*12;
  select * into gd from public.get_current_game_day_internal_v1(); v_abs:=public.game_day_absolute_v1(gd.season,gd.month,gd.day);
  insert into public.private_life_player_assets(id,player_id,catalog_code,location_code,acquisition_type,purchase_absolute_day,purchase_price,annual_running_cost_override,annual_value_rate_bps_override,resale_discount_bps_override,prestige_override)
  values(v_owned_id,v_player,v_asset.code,case when v_location_priced then v_location.code else null end,'purchase',v_abs,v_price,v_running,case when v_location_priced then v_rate else null end,case when v_location_priced then v_asset.resale_discount_bps else null end,case when v_location_priced then v_asset.prestige else null end);
  v_fin:=public.post_career_finance_transaction_v1(v_player,-v_price,'private_life','purchase_'||v_asset.category,'Private Life purchase: '||v_asset.name||case when v_location_priced then ' · '||v_location.city else '' end,'private_life_asset',v_owned_id::text,'private-life-purchase:'||v_owned_id::text,jsonb_build_object('catalog_code',v_asset.code,'category',v_asset.category,'location_code',case when v_location_priced then v_location.code else null end,'city',case when v_location_priced then v_location.city else null end,'country_code',case when v_location_priced then v_location.country_code else null end,'prestige',v_asset.prestige,'annual_running_cost',v_running,'monthly_ownership_cost',v_running/12),true,v_abs);
  v_tx:=(v_fin->>'transaction_id')::uuid;
  update public.private_life_player_assets set purchase_transaction_id=v_tx,updated_at=now() where id=v_owned_id;
  return jsonb_build_object('status','purchased','owned_asset_id',v_owned_id,'catalog_code',v_asset.code,'name',v_asset.name,'location_code',case when v_location_priced then v_location.code else null end,'city',case when v_location_priced then v_location.city else null end,'price',v_price,'prestige',v_asset.prestige,'monthly_ownership_cost',v_running/12,'balance',v_fin->'balance');
end;
$function$;

CREATE OR REPLACE FUNCTION public.ensure_private_life_starter_home_v1(p_player_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_player record;
  v_existing record;
  v_location public.private_life_property_locations%rowtype;
  v_location_code text;
  v_country_name text;
  v_price bigint;
  v_owned_id uuid:=gen_random_uuid();
  v_is_premium boolean:=false;
  v_baseline record;
  v_starter public.private_life_asset_catalog%rowtype;
  v_multiplier integer:=10000;
  v_rate_adjustment integer:=0;
begin
  select id,owner_user_id,player_type,country_code,home_city
  into v_player
  from public.players
  where id=p_player_id;

  if v_player.id is null or v_player.home_city is null or btrim(v_player.home_city)='' then
    return null;
  end if;

  if v_player.player_type='human' then
    if v_player.owner_user_id is null then return null; end if;

    select exists(
      select 1
      from public.premium_memberships pm
      where pm.user_id=v_player.owner_user_id
        and pm.plan_code='premium'
        and pm.status='active'
        and (pm.current_period_end is null or pm.current_period_end>now())
    ) or exists (
      select 1 from public.tennis_premium_trials_v1 trial
      where trial.user_id=v_player.owner_user_id and trial.expires_at>now()
    ) into v_is_premium;

    if not v_is_premium then
      return null;
    end if;
  end if;

  select *
  into v_starter
  from public.private_life_asset_catalog c
  where c.code='apt_starter_city'
    and c.category='apartment'
    and c.active=true
  limit 1;

  if v_starter.code is null then
    raise exception 'Compact City Flat starter apartment is not active.';
  end if;

  v_multiplier:=coalesce((v_starter.metadata->>'price_multiplier_bps')::integer,10000);
  v_rate_adjustment:=coalesce((v_starter.metadata->>'value_rate_adjustment_bps')::integer,0);

  select coalesce(c.name,upper(coalesce(v_player.country_code,'XX')))
  into v_country_name
  from public.countries c
  where upper(c.code)=upper(coalesce(v_player.country_code,''))
  limit 1;
  v_country_name:=coalesce(v_country_name,upper(coalesce(v_player.country_code,'XX')));

  -- A standard starter home may only use a city that actually offers the
  -- Compact City Flat category. One-Bedroom-only cities do not qualify.
  select l.*
  into v_location
  from public.private_life_property_locations l
  join public.private_life_property_catalog_availability a
    on a.location_code=l.code
   and a.catalog_code='apt_starter_city'
   and a.active=true
  where l.active=true
    and l.marketplace_enabled=true
    and upper(l.country_code)=upper(coalesce(v_player.country_code,''))
    and lower(l.city)=lower(v_player.home_city)
  order by l.sort_order,l.code
  limit 1;

  if v_location.code is null then
    -- Reuse existing private starter locations after a career reset.
    -- All players share the same unique (country_code,city) location row.
    -- This never changes the storefront's property catalog availability.
    select l.*
    into v_location
    from public.private_life_property_locations l
    where l.active=true
      and l.marketplace_enabled=false
      and upper(l.country_code)=upper(coalesce(v_player.country_code,''))
      and lower(l.city)=lower(v_player.home_city)
    order by case
      when l.code='starter_home_'||replace(p_player_id::text,'-','') then 0
      when l.code='home_'||replace(p_player_id::text,'-','') then 1
      else 2 end, l.sort_order,l.code
    limit 1;

    if v_location.code is null then
      -- A marketplace city may lack an entry-level flat offering. Reuse
      -- its city location for this private starter asset without adding
      -- any new publicly purchasable property listings.
      select l.* into v_location
      from public.private_life_property_locations l
      where upper(l.country_code)=upper(coalesce(v_player.country_code,''))
        and lower(l.city)=lower(v_player.home_city)
      order by l.active desc,l.sort_order,l.code
      limit 1;
    end if;

    if v_location.code is null then
      select *
      into v_baseline
      from public.private_life_country_property_baseline_v1(v_player.country_code);

      if v_baseline.tier is null then
        select *
        into v_baseline
        from public.private_life_property_price_tiers
        where tier=4;
      end if;

      v_location_code:='starter_home_'||replace(p_player_id::text,'-','');

      insert into public.private_life_property_locations(
        code,country_code,country_name,city,apartment_base_price,house_base_price,
        annual_value_rate_bps,marketplace_enabled,active,sort_order
      ) values(
        v_location_code,
        upper(coalesce(v_player.country_code,'XX')),
        v_country_name,
        v_player.home_city,
        v_baseline.apartment_base_price,
        v_baseline.house_base_price,
        v_baseline.annual_value_rate_bps,
        false,true,9999
      )
      -- A concurrent signup can create the same city first. Do not
      -- overwrite marketplace flags or prices when that happens.
      on conflict do nothing;

      select *
      into v_location
      from public.private_life_property_locations
      where upper(country_code)=upper(coalesce(v_player.country_code,''))
        and lower(city)=lower(v_player.home_city)
      order by active desc,sort_order,code
      limit 1;
      if v_location.code is null then
        raise exception 'Selected starter home location is unavailable.';
      end if;
    elsif v_location.code in (
      'starter_home_'||replace(p_player_id::text,'-',''),
      'home_'||replace(p_player_id::text,'-','')
    ) then
      -- Reprice only a private location created for this player.
      -- Never mutate a reused city belonging to another player.
      select *
      into v_baseline
      from public.private_life_country_property_baseline_v1(v_player.country_code);

      if v_baseline.tier is not null then
        update public.private_life_property_locations
        set country_name=v_country_name,
            apartment_base_price=v_baseline.apartment_base_price,
            house_base_price=v_baseline.house_base_price,
            annual_value_rate_bps=v_baseline.annual_value_rate_bps,
            marketplace_enabled=false,
            updated_at=now()
        where code=v_location.code
        returning * into v_location;
      end if;
    end if;
  end if;

  select o.id,o.sold_absolute_day,o.catalog_code,o.location_code,o.purchase_price
  into v_existing
  from public.private_life_player_assets o
  where o.player_id=p_player_id
    and o.acquisition_type='starter_home'
  order by o.created_at
  limit 1;

  v_price:=greatest(1,round(v_location.apartment_base_price::numeric*v_multiplier::numeric/10000)::bigint);

  if v_existing.id is not null then
    if v_existing.sold_absolute_day is null
       and (
         v_existing.catalog_code is distinct from v_starter.code
         or v_existing.location_code is distinct from v_location.code
       ) then
      update public.private_life_player_assets
      set catalog_code=v_starter.code,
          location_code=v_location.code,
          purchase_price=v_price,
          annual_running_cost_override=0,
          annual_value_rate_bps_override=greatest(-5000,least(5000,v_location.annual_value_rate_bps+v_rate_adjustment)),
          resale_discount_bps_override=v_starter.resale_discount_bps,
          prestige_override=v_starter.prestige,
          trade_locked=false,
          updated_at=now()
      where id=v_existing.id;
    end if;
    return v_existing.id;
  end if;

  insert into public.private_life_player_assets(
    id,player_id,catalog_code,location_code,acquisition_type,purchase_absolute_day,purchase_price,
    annual_running_cost_override,annual_value_rate_bps_override,resale_discount_bps_override,
    prestige_override,trade_locked
  ) values(
    v_owned_id,p_player_id,v_starter.code,v_location.code,'starter_home',0,v_price,
    0,greatest(-5000,least(5000,v_location.annual_value_rate_bps+v_rate_adjustment)),
    v_starter.resale_discount_bps,v_starter.prestige,false
  );

  return v_owned_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.lifestyle_prevent_active_home_sale_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
 if old.sold_absolute_day is null and new.sold_absolute_day is not null and exists (
   select 1 from public.player_lifestyle_state s where s.player_id=old.player_id
   and (s.active_residence_asset_id=old.id or s.pending_residence_asset_id=old.id)
 ) then raise exception 'Change your Home Base before selling this residence.'; end if;
 return new;
end; $function$;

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
  v_total integer;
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

CREATE OR REPLACE FUNCTION public.process_due_career_tax_v1(p_player_id uuid, p_through_absolute_day integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_through integer; v_opening integer; v_rate numeric(6,4); v_count integer:=0; v_total bigint:=0;
  curgd record; r record; v_income bigint; v_tax bigint; v_post jsonb; v_tx uuid;
begin
  if not exists(select 1 from public.players p where p.id=p_player_id and p.player_type='human' and p.owner_user_id is not null) then return jsonb_build_object('status','skipped','reason','not_human_player'); end if;
  select tax_rate into v_rate from public.career_tax_settings where id=1;
  v_through:=coalesce(p_through_absolute_day,public.game_day_absolute_v1(d.season,d.month,d.day)) from public.get_current_game_day_internal_v1() d;
  select min(game_absolute_day) into v_opening from public.career_finance_transactions where player_id=p_player_id;
  if v_opening is null then perform public.ensure_player_career_finance_v1(p_player_id); select min(game_absolute_day) into v_opening from public.career_finance_transactions where player_id=p_player_id; end if;
  select * into curgd from public.absolute_game_day_v1(v_through);
  for r in
    select s.season::integer as season,m.month::smallint as month,
      public.game_day_absolute_v1(
        (case when m.month=12 then s.season+1 else s.season end)::integer,
        (case when m.month=12 then 1 else m.month+1 end)::smallint,
        1::smallint
      ) due_abs
    from generate_series(1,curgd.season::integer) s(season)
    cross join generate_series(1,12) m(month)
    where public.game_day_absolute_v1(
        (case when m.month=12 then s.season+1 else s.season end)::integer,
        (case when m.month=12 then 1 else m.month+1 end)::smallint,
        1::smallint
      )<=v_through
      and public.game_day_absolute_v1(
        (case when m.month=12 then s.season+1 else s.season end)::integer,
        (case when m.month=12 then 1 else m.month+1 end)::smallint,
        1::smallint
      )>v_opening
    order by s.season,m.month
  loop
    if not exists(select 1 from public.career_tax_periods p where p.player_id=p_player_id and p.season=r.season and p.month=r.month) then
      select coalesce(sum(amount),0) into v_income from public.career_finance_transactions
      where player_id=p_player_id and season=r.season and month=r.month and amount>0 and is_taxable;
      v_tax:=round(v_income*v_rate)::bigint;
      v_tx:=null;
      if v_tax>0 then
        v_post:=public.post_career_finance_transaction_v1(p_player_id,-v_tax,'tax','monthly_income_tax',format('Monthly income tax — Season %s, %s',r.season,to_char(make_date(2000,r.month,1),'FMMonth')),'career_tax',format('%s-%s',r.season,r.month),format('monthly-tax:%s:%s',r.season,r.month),jsonb_build_object('taxable_income',v_income,'tax_rate',v_rate,'tax_period_season',r.season,'tax_period_month',r.month),false,r.due_abs);
        v_tx:=(v_post->>'transaction_id')::uuid;
      end if;
      insert into public.career_tax_periods(player_id,season,month,taxable_income,tax_rate,tax_amount,due_absolute_day,settled_absolute_day,transaction_id)
      values(p_player_id,r.season,r.month,v_income,v_rate,v_tax,r.due_abs,v_through,v_tx)
      on conflict(player_id,season,month) do nothing;
      v_count:=v_count+1; v_total:=v_total+v_tax;
    end if;
  end loop;
  return jsonb_build_object('status','processed','periods_settled',v_count,'tax_posted',v_total,'through_absolute_day',v_through,'tax_rate',v_rate);
end; $function$;

CREATE OR REPLACE FUNCTION public.process_due_lifestyle_moves_v1()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare x record; v_current integer; v_state public.player_location_state%rowtype; v_home jsonb; v_coord jsonb; v_leg uuid; v_count integer:=0;
begin
 select public.game_day_absolute_v1(season,month,day) into v_current from public.get_current_game_day_internal_v1();
 for x in select s.player_id,s.pending_residence_asset_id,a.location_code,l.city,l.country_code,s.pending_effective_absolute_day
 from public.player_lifestyle_state s
 join public.private_life_player_assets a on a.id=s.pending_residence_asset_id and a.sold_absolute_day is null
 join public.private_life_property_locations l on l.code=a.location_code
 where s.pending_effective_absolute_day<=v_current
 for update of s skip locked
 loop
 select * into v_state from public.player_location_state where player_id=x.player_id;
 if v_state.location_type<>'home' or exists(
   select 1 from public.player_daily_activity d where d.player_id=x.player_id
   and public.game_day_absolute_v1(d.season,d.month,d.day)=v_current and d.activity_type<>'home'
 ) then continue; end if;
 v_coord:=public.resolve_location_coordinates_v1(x.city,x.country_code,null,null);
 -- Reuse the real travel / fatigue / finance engine to charge the relocation journey.
 v_leg:=public.insert_planned_travel_leg_v1(x.player_id,'other','home',v_state.current_city,v_state.current_country_code,
 v_state.current_latitude,v_state.current_longitude,null,'home',x.city,x.country_code,
 nullif(v_coord->>'latitude','')::double precision,nullif(v_coord->>'longitude','')::double precision,null,
 v_current,v_current,true);
 if v_leg is not null then perform public.process_travel_leg_v1(v_leg); end if;
 perform public.post_career_finance_transaction_v1(x.player_id,-5000,'private_life','relocation',
 'Private Life residence relocation','private_life_asset',x.pending_residence_asset_id::text,
 'lifestyle-move:'||x.player_id::text||':'||x.pending_effective_absolute_day::text,
 jsonb_build_object('city',x.city,'country_code',x.country_code),false,v_current);
 update public.player_lifestyle_state set active_residence_asset_id=x.pending_residence_asset_id,
 pending_residence_asset_id=null,pending_effective_absolute_day=null,
 last_relocation_absolute_day=v_current,updated_at=now() where player_id=x.player_id;
 perform public.rebuild_player_travel_plan_v1(x.player_id);
 v_count:=v_count+1;
 end loop;
 return v_count;
end; $function$;

CREATE OR REPLACE FUNCTION public.process_private_life_running_costs_for_player_v1(p_player_id uuid, p_through_absolute_day integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid;
  m record;
  r record;
  v_total bigint;
  v_count integer;
  v_all_events integer := 0;
  v_all_total bigint := 0;
  v_breakdown jsonb;
  v_fin jsonb;
  v_tx uuid;
  v_month_name text;
begin
  select owner_user_id into v_user_id from public.players where id=p_player_id;
  if v_user_id is null then
    return jsonb_build_object('status','skipped','reason','player_not_found_or_not_human','events',0,'total_cost',0);
  end if;

  for m in
    select distinct due.absolute_day,due.season,due.month
    from public.private_life_player_assets o
    join public.private_life_asset_catalog c on c.code=o.catalog_code
    cross join lateral (
      select gs::integer as absolute_day,gd.season,gd.month
      from generate_series(
        o.purchase_absolute_day+1,
        least(p_through_absolute_day,coalesce(o.sold_absolute_day-1,p_through_absolute_day))
      ) gs
      cross join lateral public.absolute_game_day_v1(gs::integer) gd
      where gd.day=1
    ) due
    where o.player_id=p_player_id
      and coalesce(o.annual_running_cost_override,c.annual_running_cost)>0
      and o.purchase_absolute_day<p_through_absolute_day
      and not exists (
        select 1 from public.private_life_asset_events e
        where e.player_asset_id=o.id
          and e.event_key='running_cost:'||due.season::text||':'||due.month::text
      )
    order by due.absolute_day
  loop
    select
      coalesce(sum(greatest(1,round(coalesce(o.annual_running_cost_override,c.annual_running_cost)::numeric/12)::bigint)),0)::bigint,
      count(*)::integer,
      coalesce(jsonb_agg(jsonb_build_object(
        'player_asset_id',o.id,
        'catalog_code',o.catalog_code,
        'category',c.category,
        'name',c.name,
        'monthly_cost',greatest(1,round(coalesce(o.annual_running_cost_override,c.annual_running_cost)::numeric/12)::bigint)
      ) order by o.created_at,o.id),'[]'::jsonb)
    into v_total,v_count,v_breakdown
    from public.private_life_player_assets o
    join public.private_life_asset_catalog c on c.code=o.catalog_code
    where o.player_id=p_player_id
      and coalesce(o.annual_running_cost_override,c.annual_running_cost)>0
      and o.purchase_absolute_day<m.absolute_day
      and (o.sold_absolute_day is null or o.sold_absolute_day>m.absolute_day)
      and not exists (
        select 1 from public.private_life_asset_events e
        where e.player_asset_id=o.id
          and e.event_key='running_cost:'||m.season::text||':'||m.month::text
      );

    if v_total<=0 or v_count<=0 then
      continue;
    end if;

    v_month_name:=to_char(make_date(2000,m.month,1),'FMMonth');
    v_fin:=public.post_career_finance_transaction_v1(
      p_player_id,
      -v_total,
      'private_life',
      'monthly_costs',
      'Private Life monthly costs · '||v_month_name,
      'private_life_monthly_costs',
      p_player_id::text||':'||m.season::text||':'||m.month::text,
      'private-life-monthly-costs:'||p_player_id::text||':'||m.season::text||':'||m.month::text,
      jsonb_build_object(
        'season',m.season,
        'month',m.month,
        'month_name',v_month_name,
        'total_cost',v_total,
        'asset_count',v_count,
        'breakdown',v_breakdown
      ),
      true,
      m.absolute_day
    );
    v_tx:=(v_fin->>'transaction_id')::uuid;

    for r in
      select o.id as player_asset_id,o.catalog_code,c.category,c.name,
             coalesce(o.annual_running_cost_override,c.annual_running_cost) as annual_running_cost,
             greatest(1,round(coalesce(o.annual_running_cost_override,c.annual_running_cost)::numeric/12)::bigint) as monthly_cost
      from public.private_life_player_assets o
      join public.private_life_asset_catalog c on c.code=o.catalog_code
      where o.player_id=p_player_id
        and coalesce(o.annual_running_cost_override,c.annual_running_cost)>0
        and o.purchase_absolute_day<m.absolute_day
        and (o.sold_absolute_day is null or o.sold_absolute_day>m.absolute_day)
        and not exists (
          select 1 from public.private_life_asset_events e
          where e.player_asset_id=o.id
            and e.event_key='running_cost:'||m.season::text||':'||m.month::text
        )
      order by o.created_at,o.id
    loop
      insert into public.private_life_asset_events(
        player_id,player_asset_id,event_type,event_absolute_day,amount,finance_transaction_id,event_key,title,description,metadata
      ) values(
        p_player_id,r.player_asset_id,'running_cost',m.absolute_day,-r.monthly_cost,v_tx,
        'running_cost:'||m.season::text||':'||m.month::text,
        'Monthly Private Life cost',
        v_month_name||' living / maintenance cost for '||r.name||'.',
        jsonb_build_object(
          'catalog_code',r.catalog_code,
          'category',r.category,
          'season',m.season,
          'month',m.month,
          'annual_running_cost',r.annual_running_cost,
          'monthly_cost',r.monthly_cost,
          'aggregated_finance_transaction',true
        )
      ) on conflict(player_asset_id,event_key) do nothing;
    end loop;

    perform public.emit_notification_v1(
      v_user_id,
      p_player_id,
      'player.private_life.running_costs',
      'Private Life monthly costs',
      '$'||to_char(v_total,'FM999G999G999G990')||' was deducted from your Finance balance for '||v_month_name||' living and maintenance costs.',
      '/game/private-life',
      jsonb_build_object(
        'total_cost',v_total,
        'asset_count',v_count,
        'season',m.season,
        'month',m.month,
        'month_name',v_month_name,
        'finance_transaction_id',v_tx,
        'breakdown',v_breakdown
      ),
      'private-life-monthly-costs:'||p_player_id::text||':'||m.season::text||':'||m.month::text
    );

    v_all_events:=v_all_events+v_count;
    v_all_total:=v_all_total+v_total;
  end loop;

  return jsonb_build_object(
    'status','processed',
    'events',v_all_events,
    'total_cost',v_all_total,
    'through_absolute_day',p_through_absolute_day
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_travel_leg_v1(p_leg_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l public.player_travel_legs%rowtype;
  v_before smallint; v_after smallint; gd record; v_owner uuid; v_finance jsonb:='{}'::jsonb; v_hotel jsonb:='{}'::jsonb;
  v_human boolean:=false; v_comp uuid;
  v_baseline_gross integer; v_baseline_net integer; v_gross integer; v_recovery integer; v_net integer;
  v_jet jsonb:=jsonb_build_object('active',false,'reduction_bps',0,'reduction_percent',0); v_reduction integer:=0; v_jet_applies boolean:=false;
  v_fallback_staff integer:=0;v_fallback_class text:='Economy';v_fallback_comp uuid;v_fallback_fare integer:=0;
begin
  select * into l from public.player_travel_legs where id=p_leg_id for update;
  if l.id is null then raise exception 'Travel leg not found.'; end if;
  if l.status='completed' then return jsonb_build_object('status','already_processed','travel_leg_id',l.id); end if;
  if l.status='cancelled' then return jsonb_build_object('status','cancelled','travel_leg_id',l.id); end if;

  select owner_user_id,(player_type='human' and owner_user_id is not null) into v_owner,v_human from public.players where id=l.player_id;
  -- Revalidate ownership before charging; a sold jet cannot provide travel or fatigue benefits.
  if l.jet_asset_id is not null and not exists(
    select 1 from public.private_life_player_assets o where o.id=l.jet_asset_id and o.player_id=l.player_id and o.sold_absolute_day is null
  ) then
    if l.destination_location_type='tournament' and coalesce(l.destination_reference_id,'')~*'^[0-9a-f-]{36}$' then
      v_fallback_comp:=l.destination_reference_id::uuid;
    elsif l.source_location_type='tournament' and coalesce(l.source_reference_id,'')~*'^[0-9a-f-]{36}$' then
      v_fallback_comp:=l.source_reference_id::uuid;
    end if;
    if v_fallback_comp is not null then
      select coalesce(array_length(selected_staff_contract_ids,1),0),coalesce(staff_travel_class,'Economy')
      into v_fallback_staff,v_fallback_class from public.player_tournament_preparation_plans
      where player_id=l.player_id and competition_id=v_fallback_comp;
      if coalesce(v_fallback_staff,0)>0 then
        v_fallback_fare:=(public.quote_travel_v2(l.source_city,l.source_country_code,
          l.source_latitude,l.source_longitude,l.destination_city,l.destination_country_code,
          l.destination_latitude,l.destination_longitude,coalesce(v_fallback_class,'Economy'),'one_way')->>'cost')::integer;
      end if;
    end if;
    update public.player_travel_legs
    set travel_mode='commercial',jet_asset_id=null,jet_quote=null,
      estimated_cost=greatest(0,round(coalesce(base_estimated_cost,estimated_cost,0)*coalesce(price_multiplier,1))::integer)
        +coalesce(v_fallback_staff,0)*coalesce(v_fallback_fare,0)
    where id=l.id;
    select * into l from public.player_travel_legs where id=p_leg_id;
  end if;
    if v_human and coalesce(l.estimated_cost,0)>0 and coalesce(l.purpose,'')<>'training_camp' and coalesce(l.source_location_type,'')<>'training_camp' then
    v_finance:=public.post_career_finance_transaction_v1(l.player_id,-l.estimated_cost,'travel',coalesce(l.purpose,'travel'),
      format('%s → %s · %s',coalesce(l.source_city,l.source_country_code),coalesce(l.destination_city,l.destination_country_code),coalesce(l.travel_class,'Economy')),
      'travel_leg',l.id::text,'travel-leg:'||l.id::text,
      jsonb_build_object('distance_km',l.distance_km,'travel_class',l.travel_class,'purpose',l.purpose,'source_city',l.source_city,'destination_city',l.destination_city),false,l.departure_absolute_day);
  end if;


  v_baseline_gross:=greatest(1,round(coalesce(l.base_arrival_fatigue,l.gross_arrival_fatigue,l.arrival_fatigue,1)::numeric*coalesce(l.fatigue_multiplier,1))::integer);
  v_baseline_net:=greatest(1,v_baseline_gross-3);
  v_gross:=v_baseline_gross;
  v_net:=v_baseline_net;
  v_recovery:=greatest(0,v_gross-v_net);

  v_jet_applies:=l.jet_asset_id is not null and l.travel_mode='private_jet';
  if v_jet_applies then
    v_jet:=l.jet_quote;
    v_reduction:=least(5000,greatest(0,coalesce((v_jet->>'reduction_bps')::integer,0)));
    v_gross:=greatest(1,round(v_baseline_gross::numeric*(10000-v_reduction)/10000)::integer);
    v_net:=greatest(1,round(v_baseline_net::numeric*(10000-v_reduction)/10000)::integer);
    v_recovery:=greatest(0,v_gross-v_net);
  end if;

  select fatigue into v_before from public.player_skills where player_id=l.player_id for update;
  v_after:=least(100,coalesce(v_before,0)+v_net)::smallint;
  update public.player_skills set fatigue=v_after,updated_at=now() where player_id=l.player_id;
  update public.player_location_state set current_city=l.destination_city,current_country_code=l.destination_country_code,current_continent=l.destination_continent,current_latitude=l.destination_latitude,current_longitude=l.destination_longitude,location_type=l.destination_location_type,source_reference_id=l.destination_reference_id,location_since_absolute_day=l.arrival_absolute_day,updated_at=now() where player_id=l.player_id;
  update public.player_travel_legs set gross_arrival_fatigue=v_gross::smallint,travel_day_recovery=v_recovery::smallint,arrival_fatigue=v_net::smallint,status='completed',processed_at=now(),updated_at=now() where id=l.id;

  if v_jet_applies then
    insert into public.player_private_jet_positions(owned_asset_id,player_id,city,country_code)
    values(l.jet_asset_id,l.player_id,l.destination_city,l.destination_country_code)
    on conflict(owned_asset_id) do update set city=excluded.city,country_code=excluded.country_code,updated_at=now();
  end if;
  select * into gd from public.absolute_game_day_v1(l.departure_absolute_day);
  update public.player_daily_activity set effects_applied_at=coalesce(effects_applied_at,now()),effect_summary=coalesce(effect_summary,'{}'::jsonb)||jsonb_build_object(
    'travel_leg_id',l.id,'from',jsonb_build_object('city',l.source_city,'country_code',l.source_country_code),'to',jsonb_build_object('city',l.destination_city,'country_code',l.destination_country_code),
    'distance_km',l.distance_km,'gross_travel_fatigue',v_gross,'travel_day_recovery',v_recovery,'fatigue_before',v_before,'fatigue_after',v_after,'fatigue_change',v_after-v_before,
    'private_jet',v_jet,'baseline_net_travel_fatigue',v_baseline_net,'finance',v_finance),updated_at=now()
  where player_id=l.player_id and season=gd.season and month=gd.month and day=gd.day and source='travel_plan' and reference_id=l.id::text;

  if v_human and coalesce(l.destination_location_type,'')='tournament' and l.destination_reference_id is not null then
    begin
      v_comp:=l.destination_reference_id::uuid;
      v_hotel:=public.post_tournament_hotel_night_v1(l.player_id,v_comp,l.arrival_absolute_day);
    exception when invalid_text_representation then
      v_hotel:=jsonb_build_object('status','skipped','reason','invalid_tournament_reference');
    end;
  end if;

  perform public.emit_notification_v1(v_owner,l.player_id,'travel.arrived','Travel completed',
    case when coalesce((v_jet->>'active')::boolean,false) then
      format('You arrived in %s by private jet. Travel fatigue was reduced by %s%%: +%s fatigue instead of +%s.',coalesce(l.destination_city,l.destination_country_code),coalesce(v_jet->>'reduction_percent','90'),v_net,v_baseline_net)
    else
      format('You arrived in %s. Gross travel fatigue: +%s. Travel-day rest: -%s. Net fatigue: +%s.',coalesce(l.destination_city,l.destination_country_code),v_gross,v_recovery,v_net)
    end,
    '/game/schedule',jsonb_build_object('travel_leg_id',l.id,'destination_city',l.destination_city,'destination_country_code',l.destination_country_code,'distance_km',l.distance_km,'gross_travel_fatigue',v_gross,'travel_day_recovery',v_recovery,'fatigue_change',v_net,'baseline_net_travel_fatigue',v_baseline_net,'private_jet',v_jet,'finance',v_finance),'travel-arrived:'||l.id::text);

  return jsonb_build_object('status','completed','travel_leg_id',l.id,'distance_km',l.distance_km,'estimated_cost',l.estimated_cost,
    'gross_travel_fatigue',v_gross,'travel_day_recovery',v_recovery,'net_travel_fatigue',v_net,'baseline_net_travel_fatigue',v_baseline_net,
    'private_jet',v_jet,'fatigue_before',v_before,'fatigue_after',v_after,'destination_city',l.destination_city,'destination_country_code',l.destination_country_code,'finance',v_finance,'arrival_hotel',v_hotel);
end;
$function$;

CREATE OR REPLACE FUNCTION public.reconcile_career_finance_running_balances_v1(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_balance bigint;
  v_rows integer:=0;
begin
  if not exists(select 1 from public.players p where p.id=p_player_id and p.player_type='human' and p.owner_user_id is not null) then
    raise exception 'Human player not found.';
  end if;

  with ordered as (
    select
      t.id,
      t.amount,
      coalesce(sum(t.amount) over(
        partition by t.player_id
        order by t.game_absolute_day,t.created_at,t.id
        rows between unbounded preceding and current row
      ),0)::bigint as running_after
    from public.career_finance_transactions t
    where t.player_id=p_player_id
  )
  update public.career_finance_transactions t
  set balance_after=o.running_after,
      balance_before=o.running_after-o.amount
  from ordered o
  where t.id=o.id
    and (t.balance_after is distinct from o.running_after
      or t.balance_before is distinct from o.running_after-o.amount);

  get diagnostics v_rows=row_count;

  select coalesce(sum(t.amount),0)::bigint into v_balance
  from public.career_finance_transactions t
  where t.player_id=p_player_id;

  update public.player_career_finance_accounts
  set balance=v_balance,updated_at=now()
  where player_id=p_player_id;

  return jsonb_build_object('status','reconciled','player_id',p_player_id,'rows_updated',v_rows,'balance',v_balance);
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_private_life_asset_lifecycle_event_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if tg_op='INSERT' then
    insert into public.private_life_asset_events(
      player_id,player_asset_id,event_type,event_absolute_day,amount,event_key,title,description,metadata
    ) values (
      new.player_id,new.id,'purchase',new.purchase_absolute_day,-new.purchase_price,
      'purchase',
      'Asset purchased',
      'Purchased '||(select name from public.private_life_asset_catalog where code=new.catalog_code)||'.',
      jsonb_build_object('catalog_code',new.catalog_code,'purchase_price',new.purchase_price)
    ) on conflict(player_asset_id,event_key) do nothing;
  elsif tg_op='UPDATE' and old.sold_absolute_day is null and new.sold_absolute_day is not null then
    insert into public.private_life_asset_events(
      player_id,player_asset_id,event_type,event_absolute_day,amount,finance_transaction_id,event_key,title,description,metadata
    ) values (
      new.player_id,new.id,'sale',new.sold_absolute_day,coalesce(new.sold_price,0),new.sale_transaction_id,
      'sale',
      'Asset sold',
      'Sold '||(select name from public.private_life_asset_catalog where code=new.catalog_code)||'.',
      jsonb_build_object('catalog_code',new.catalog_code,'purchase_price',new.purchase_price,'sale_price',new.sold_price,'gain_loss',coalesce(new.sold_price,0)-new.purchase_price)
    ) on conflict(player_asset_id,event_key) do nothing;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.refund_tournament_cancellation_costs_v1(p_player_id uuid, p_competition_id uuid, p_reason_code text DEFAULT 'tournament_canceled'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
  v_result jsonb;
  v_total bigint:=0;
  v_count integer:=0;
begin
  for r in
    select distinct t.id,t.amount,t.description,t.game_absolute_day
    from public.career_finance_transactions t
    where t.player_id=p_player_id
      and t.amount<0
      and (
        t.source_id=p_competition_id::text
        or t.metadata->>'competition_id'=p_competition_id::text
        or (
          t.source_type='travel_leg'
          and exists(
            select 1
            from public.player_travel_legs l
            where l.player_id=p_player_id
              and l.id::text=t.source_id
              and (
                l.destination_reference_id=p_competition_id::text
                or l.source_reference_id=p_competition_id::text
              )
          )
        )
      )
      and not exists(
        select 1
        from public.career_finance_transactions refund
        where refund.player_id=p_player_id
          and refund.idempotency_key='tournament-cancel-refund:'||p_competition_id::text||':'||t.id::text
      )
    order by t.game_absolute_day,t.id
  loop
    v_result:=public.post_career_finance_transaction_v1(
      p_player_id,
      -r.amount,
      'refund',
      'tournament_cancellation',
      format('Tournament cancellation refund — %s',r.description),
      'tournament_cancellation',
      p_competition_id::text,
      'tournament-cancel-refund:'||p_competition_id::text||':'||r.id::text,
      jsonb_build_object(
        'competition_id',p_competition_id,
        'original_transaction_id',r.id,
        'reason_code',p_reason_code,
        'original_amount',r.amount
      ),
      false,
      null
    );
    v_total:=v_total+(-r.amount);
    v_count:=v_count+1;
  end loop;

  return jsonb_build_object(
    'status','processed',
    'refunded_amount',v_total,
    'refunded_transactions',v_count
  );
end;
$function$;
CREATE TRIGGER test_active_home_sale BEFORE UPDATE OF sold_absolute_day ON public.private_life_player_assets FOR EACH ROW EXECUTE FUNCTION public.lifestyle_prevent_active_home_sale_v1();
CREATE TRIGGER test_asset_lifecycle AFTER INSERT OR UPDATE ON public.private_life_player_assets FOR EACH ROW EXECUTE FUNCTION public.record_private_life_asset_lifecycle_event_v1();
