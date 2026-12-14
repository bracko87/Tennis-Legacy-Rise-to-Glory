-- Disposable fixture for exact original source; all writes rolled back.
begin;
alter table public.billing_transactions add column created_at timestamptz default now();
alter table public.players add column country_code text default 'DE', add column home_city text default 'Test City', add column world text default 'test', add column moderation_status text default 'approved', add column created_at timestamptz default now();
alter table control_center_private.tennis_premium_launch_control_v1 add column scheduled_at timestamptz default now()-interval '10 days';
update control_center_private.tennis_premium_launch_control_v1 set unpaused_at=now()-interval '10 days';
alter table public.tennis_premium_trials_v1 add column email_claim_hash text unique, add column launch_cohort boolean default false, add column welcome_dismissed_at timestamptz, add column expiry_dismissed_at timestamptz, add column started_notified_at timestamptz, add column reminder_notified_at timestamptz, add column expired_notified_at timestamptz;
create table public.tennis_premium_trial_claims_v1(email_claim_hash text primary key);
create table public.private_life_asset_catalog(code text, category text, active boolean, metadata jsonb, resale_discount_bps int, prestige int);
create table public.private_life_property_locations(code text, country_code text,country_name text,city text,apartment_base_price bigint,house_base_price bigint,annual_value_rate_bps int,marketplace_enabled boolean,active boolean,sort_order int,updated_at timestamptz);
create table public.private_life_property_catalog_availability(location_code text,catalog_code text,active boolean);
create table public.private_life_property_price_tiers(tier int,apartment_base_price bigint,house_base_price bigint,annual_value_rate_bps int);
create table public.private_life_player_assets(id uuid primary key,player_id uuid,catalog_code text,location_code text,acquisition_type text,purchase_absolute_day int,purchase_price bigint,annual_running_cost_override bigint,annual_value_rate_bps_override int,resale_discount_bps_override int,prestige_override int,trade_locked boolean,sold_absolute_day int,created_at timestamptz default now(),updated_at timestamptz);
create table public.countries(code text,name text);
create table public.player_premium_tournament_watches(player_id uuid,competition_id uuid,created_at timestamptz default now());
create table public.tournament_world_competitions(id uuid,tournament_edition_id uuid,world text,status text);
create table public.tournament_editions(id uuid,tournament_series_id uuid,status text,season_number int);
create table public.tournament_series(id uuid,name text,is_active boolean);
create table public.tournament_applications(player_id uuid,competition_id uuid,status text);
create table public.tournament_entries(player_id uuid,competition_id uuid,entry_status text);
create function public.get_game_clock_v1() returns table(game_total_seconds bigint) language sql as $$select 864000::bigint$$;
create function public.get_competition_window_v1(uuid) returns table(start_absolute_day int) language sql as $$select 20$$;
create function public.get_tournament_entry_timeline_v1(uuid) returns jsonb language sql as $$select '{"applications_open_game_second":0,"normal_close_game_second":999999}'::jsonb$$;
create function public.get_current_game_day_internal_v1() returns table(season int,month int,day int) language sql as $$select 1,1,1$$;
create function public.game_day_absolute_v1(int,int,int) returns int language sql as $$select 10$$;
create function public.process_private_life_running_costs_for_player_v1(uuid,int) returns jsonb language sql as $$select '{"events":1,"total_cost":5}'::jsonb$$;
create function public.private_life_country_property_baseline_v1(text) returns setof public.private_life_property_price_tiers language sql as $$select * from public.private_life_property_price_tiers$$;
insert into public.countries values('DE','Germany');
insert into public.private_life_asset_catalog values('apt_starter_city','apartment',true,'{}',0,0);
insert into public.private_life_property_locations(code,country_code,country_name,city,apartment_base_price,house_base_price,annual_value_rate_bps,marketplace_enabled,active,sort_order) values('test-city','DE','Germany','Test City',100,200,0,true,true,1);
insert into public.private_life_property_catalog_availability values('test-city','apt_starter_city',true);
insert into public.notification_catalog(code,category,label,reason,trigger_event,trigger_condition,trigger_mechanism,source_name,title_template,message_template,default_route,severity,default_in_app,default_email,default_push,is_user_configurable,is_active)
select code,'premium',code,'test','test','test','test','test','test','test','/game','info',true,false,false,false,true from unnest(array['premium.trial.started','premium.trial.expired','premium.trial.reminder','tournament.application.watch_open']) code;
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

CREATE OR REPLACE FUNCTION public.get_my_tennis_premium_trial_v1(p_action text DEFAULT 'status'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_player uuid;
  v_player_created_at timestamptz;
  v_launch_scheduled timestamptz;
  v_launch_actual timestamptz;
  v_reserve_for_launch boolean := false;
  v_start_anchor timestamptz;
  v_email text;
  v_email_hash text;
  v_trial public.tennis_premium_trials_v1%rowtype;
  v_paid_active boolean := false;
  v_paid_before boolean := false;
  v_claimed integer := 0;
  v_started boolean := false;
  v_now timestamptz := now();
  v_action text := coalesce(p_action,'status');
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if v_action not in ('status','dismiss_welcome','dismiss_expired') then
    raise exception 'Unsupported trial action';
  end if;

  select p.id,p.created_at into v_player,v_player_created_at from public.players p
  where p.owner_user_id=v_user and p.player_type='human'
  order by p.created_at limit 1;
  if v_player is null then return jsonb_build_object('state','not_ready'); end if;

  -- Serialize all status / creation calls for this account.
  perform pg_advisory_xact_lock(hashtext('tennis_premium_trial:'||v_user::text));

  SELECT scheduled_at,unpaused_at INTO v_launch_scheduled,v_launch_actual
  FROM control_center_private.tennis_premium_launch_control_v1 WHERE id=true;
  IF v_launch_scheduled IS NULL THEN
    RAISE EXCEPTION 'Premium trial launch configuration missing';
  END IF;
  v_reserve_for_launch := v_launch_actual IS NULL;
  select * into v_trial from public.tennis_premium_trials_v1 where user_id=v_user;

  select exists(
    select 1 from public.premium_memberships m
    where m.user_id=v_user and m.plan_code='premium' and m.status='active'
      and (m.current_period_end is null or m.current_period_end>v_now)
  ) into v_paid_active;

  -- A Stripe purchaser, even after cancellation, should not be offered a new trial.
  select exists (
    select 1 from public.billing_transactions b
    where b.user_id=v_user and b.kind='premium_invoice' and b.status='paid'
  ) into v_paid_before;

  if v_trial.user_id is null and not v_paid_active and not v_paid_before then
    select u.email into v_email from auth.users u where u.id=v_user;
    -- Current verified account email; no raw address is persisted.
    v_email_hash := md5(lower(trim(coalesce(nullif(v_email,''),v_user::text))));
    insert into public.tennis_premium_trial_claims_v1(email_claim_hash)
      values(v_email_hash) on conflict do nothing;
    get diagnostics v_claimed = row_count;
    -- During the one-time prelaunch restart, an older email claim may remain
    -- after its historical player/trial was removed. Restore this launch
    -- cohort's reserved trial only if no CURRENT trial owns the email hash.
    -- After launch, retain strict one-trial-per-email enforcement.
    if v_claimed=1 or (
      v_reserve_for_launch and not exists (
        select 1 from public.tennis_premium_trials_v1 current_trial
        where current_trial.email_claim_hash=v_email_hash
      )
    ) then
      -- Prelaunch players share the ACTUAL first-unpause timestamp.
      -- Players created after the release begin on their own first entry.
      v_start_anchor := CASE
        WHEN v_reserve_for_launch THEN v_launch_scheduled
        WHEN v_player_created_at < v_launch_actual THEN v_launch_actual
        ELSE v_now END;
      insert into public.tennis_premium_trials_v1(
        user_id,email_claim_hash,started_at,expires_at,
        reserved_for_launch,launch_cohort)
      values(v_user,v_email_hash,v_start_anchor,v_start_anchor+interval '7 days',
        v_reserve_for_launch,
        v_reserve_for_launch OR v_player_created_at < v_launch_actual)
      on conflict do nothing returning * into v_trial;
      v_started := v_trial.user_id is not null and not v_reserve_for_launch;
    end if;
  end if;

  -- A restored test account may have a reserved trial but no character at
  -- the launch moment. Start it on first game entry after creating a player.
  IF v_trial.user_id IS NOT NULL AND v_trial.reserved_for_launch
    AND NOT v_reserve_for_launch AND NOT v_paid_active AND NOT v_paid_before THEN
    v_start_anchor := CASE WHEN v_player_created_at <= v_launch_actual
      THEN v_launch_actual ELSE v_now END;
    UPDATE public.tennis_premium_trials_v1
    SET started_at=v_start_anchor,expires_at=v_start_anchor+interval '7 days',
      reserved_for_launch=false,
      launch_cohort=(v_player_created_at <= v_launch_actual),
      welcome_dismissed_at=NULL,expiry_dismissed_at=NULL,
      started_notified_at=NULL,reminder_notified_at=NULL,expired_notified_at=NULL
    WHERE user_id=v_user AND reserved_for_launch
    RETURNING * INTO v_trial;
    v_started:=true;
  END IF;

  if v_trial.user_id is null then
    return jsonb_build_object('state',case when v_paid_active then 'subscribed' else 'ineligible' end,
      'is_premium',v_paid_active,'show_welcome',false,'show_expired',false);
  end if;

  -- Reserved trials grant preview access, but spend NO days while the
  -- initial game clock remains paused. Do not emit started/expiry notices.
  IF v_trial.reserved_for_launch THEN
    IF v_paid_active OR v_paid_before THEN
      RETURN jsonb_build_object(
        'state',CASE WHEN v_paid_active THEN 'subscribed' ELSE 'ineligible' END,
        'is_premium',v_paid_active,'show_welcome',false,'show_expired',false);
    END IF;
    IF NOT v_reserve_for_launch THEN
      RAISE EXCEPTION 'Launch entitlement not activated after game unpause';
    END IF;
    RETURN jsonb_build_object(
      'state','pending_launch','is_premium',true,'trial_started',false,
      'launch_scheduled_at',v_launch_scheduled,
      'started_at',null,'expires_at',null,'seconds_left',604800,
      'show_welcome',false,'show_expired',false);
  END IF;

  if v_action='dismiss_welcome' then
    update public.tennis_premium_trials_v1
      set welcome_dismissed_at=coalesce(welcome_dismissed_at,v_now)
      where user_id=v_user;
  elsif v_action='dismiss_expired' and v_trial.expires_at<=v_now then
    update public.tennis_premium_trials_v1
      set expiry_dismissed_at=coalesce(expiry_dismissed_at,v_now)
      where user_id=v_user;
  end if;

  select * into v_trial from public.tennis_premium_trials_v1 where user_id=v_user;

  -- A subsequent paid upgrade wins over trial expiry, including pop-ups.
  if v_paid_active or v_paid_before then
    return jsonb_build_object(
      'state',case when v_paid_active then 'subscribed' else 'ineligible' end,
      'is_premium',v_paid_active,
      'show_welcome',false,'show_expired',false,
      'started_at',v_trial.started_at,'expires_at',v_trial.expires_at);
  end if;

  if v_trial.started_notified_at is null then
    perform public.emit_notification_v1(
      v_user,v_player,'premium.trial.started',
      'Your 7-day Premium trial has started',
      'Welcome! Explore Private Life and ranking protection. No card or payment is needed.',
      '/game/pro-packages',jsonb_build_object('trial_started_at',v_trial.started_at),
      case when v_trial.launch_cohort
        then 'tennis_premium_trial_started_launch_2026:'||v_user::text
        else 'tennis_premium_trial_started:'||v_user::text end
    );
    update public.tennis_premium_trials_v1
      set started_notified_at=v_now where user_id=v_user;
  end if;

  if v_trial.expires_at<=v_now and v_trial.expired_notified_at is null then
    perform public.emit_notification_v1(
      v_user,v_player,'premium.trial.expired',
      'Your free Premium trial has ended',
      'You can keep playing for free. Private Life and ranking-protection actions are locked until you subscribe. Your career is safe.',
      '/game/pro-packages',jsonb_build_object('trial_expires_at',v_trial.expires_at),
      'tennis_premium_trial_expired:'||v_user::text
    );
    update public.tennis_premium_trials_v1 set expired_notified_at=v_now
      where user_id=v_user;
  elsif v_trial.expires_at>v_now and v_trial.expires_at<=v_now+interval '24 hours'
    and v_trial.reminder_notified_at is null then
    perform public.emit_notification_v1(
      v_user,v_player,'premium.trial.reminder',
      'Your Premium trial ends within 24 hours',
      'You still have Premium access. You can continue for free afterwards or explore plans. There is no automatic charge.',
      '/game/pro-packages',jsonb_build_object('trial_expires_at',v_trial.expires_at),
      'tennis_premium_trial_reminder:'||v_user::text
    );
    update public.tennis_premium_trials_v1 set reminder_notified_at=v_now
      where user_id=v_user;
  end if;

  return jsonb_build_object(
    'state',case when v_trial.expires_at>v_now then 'active' else 'expired' end,
    'trial_started',v_started,
    'is_premium',v_trial.expires_at>v_now,
    'started_at',v_trial.started_at,'expires_at',v_trial.expires_at,
    'seconds_left',greatest(0,ceil(extract(epoch from v_trial.expires_at-v_now))),
    'show_welcome',v_trial.welcome_dismissed_at is null and v_trial.expires_at>v_now,
    'show_expired',v_trial.expiry_dismissed_at is null and v_trial.expires_at<=v_now
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_premium_tournament_watch_openings_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_now bigint;v_attempts integer:=0;v_sent integer:=0;
  v_open bigint;v_close bigint;v_timeline jsonb;v_id uuid;
  r record;
begin
  select game_total_seconds into v_now from public.get_game_clock_v1();
  for r in
    select tw.player_id,tw.competition_id,p.owner_user_id,ts.name,e.season_number
    from public.player_premium_tournament_watches tw
    join public.players p on p.id=tw.player_id and p.player_type='human'
      and p.owner_user_id is not null and p.moderation_status<>'rejected'
    join public.tournament_world_competitions wc on wc.id=tw.competition_id
      and wc.world=p.world and wc.status<>'canceled'
    join public.tournament_editions e on e.id=wc.tournament_edition_id and e.status<>'canceled'
    join public.tournament_series ts on ts.id=e.tournament_series_id and ts.is_active
    join lateral public.get_competition_window_v1(tw.competition_id) win on true
    where e.season_number=floor(v_now/(366*86400))::integer+1
      -- Only tournaments near their normal application period: prevents older
      -- and distant starred events from starving due reminders in the batch.
      and win.start_absolute_day between floor(v_now/86400)::integer+6
        and floor(v_now/86400)::integer+29
      and (exists(select 1 from public.premium_memberships pm
        where pm.user_id=p.owner_user_id and pm.plan_code='premium' and pm.status='active'
          and (pm.current_period_end is null or pm.current_period_end>now()))
        or exists(select 1 from public.tennis_premium_trials_v1 tr
          where tr.user_id=p.owner_user_id and tr.expires_at>now()))
      and not exists(select 1 from public.tournament_applications a
        where a.player_id=tw.player_id and a.competition_id=tw.competition_id
          and a.status in('applied','accepted_main_draw','accepted_qualification'))
      and not exists(select 1 from public.tournament_entries te
        where te.player_id=tw.player_id and te.competition_id=tw.competition_id
          and te.entry_status='active')
      and not exists(select 1 from public.user_notifications n
        where n.user_id=p.owner_user_id
          and n.event_key='premium-watch-open:'||tw.player_id::text||':'||tw.competition_id::text)
    order by tw.created_at
    limit 1500
  loop
    v_timeline:=public.get_tournament_entry_timeline_v1(r.competition_id);
    v_open:=(v_timeline->>'applications_open_game_second')::bigint;
    v_close:=(v_timeline->>'normal_close_game_second')::bigint;
    if v_now>=v_open and v_now<v_close then
      v_attempts:=v_attempts+1;
      v_id:=public.emit_notification_v1(
        r.owner_user_id,r.player_id,'tournament.application.watch_open',
        'Tournament applications open · '||r.name,
        'The application window is open for '||r.name||'. Apply before it closes.',
        '/game/tournaments/'||r.competition_id::text,
        jsonb_build_object(
          'competition_id',r.competition_id,'tournament_name',r.name,
          'season',r.season_number,'application_open_day',floor(v_open/86400),
          'application_close_day',floor(v_close/86400),
          'action_url','/game/tournaments/'||r.competition_id::text
        ),
        'premium-watch-open:'||r.player_id::text||':'||r.competition_id::text
      );
      if v_id is not null then v_sent:=v_sent+1; end if;
    end if;
  end loop;
  return jsonb_build_object('checked_open',v_attempts,'notifications_sent',v_sent);
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_private_life_running_costs_to_current_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  d record;
  p record;
  v_abs integer;
  v_result jsonb;
  v_players integer:=0;
  v_events integer:=0;
  v_total bigint:=0;
begin
  select * into d from public.get_current_game_day_internal_v1();
  v_abs:=public.game_day_absolute_v1(d.season,d.month,d.day);

  for p in
    select distinct pl.id
    from public.players pl
    left join public.premium_memberships pm on pm.user_id=pl.owner_user_id
    join public.private_life_player_assets a on a.player_id=pl.id
    where pl.player_type='human'
      and pl.owner_user_id is not null
      and (
        (pm.plan_code='premium' and pm.status='active'
          and (pm.current_period_end is null or pm.current_period_end>now()))
        or exists (
          select 1 from public.tennis_premium_trials_v1 tr
          where tr.user_id=pl.owner_user_id and tr.expires_at>now()
        )
      )
  loop
    v_players:=v_players+1;
    v_result:=public.process_private_life_running_costs_for_player_v1(p.id,v_abs);
    v_events:=v_events+coalesce((v_result->>'events')::integer,0);
    v_total:=v_total+coalesce((v_result->>'total_cost')::bigint,0);
  end loop;

  return jsonb_build_object(
    'status','completed',
    'current_absolute_day',v_abs,
    'players_processed',v_players,
    'cost_events',v_events,
    'total_cost',v_total
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.has_active_premium_v1()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.premium_memberships pm
    where pm.user_id=auth.uid() and pm.plan_code='premium'
      and pm.status='active'
      and (pm.current_period_end is null or pm.current_period_end>now())
  ) or exists (
    select 1 from public.tennis_premium_trials_v1 t
    where t.user_id=auth.uid()
      and not exists(
        select 1 from public.billing_transactions b
        where b.user_id=t.user_id and b.kind='premium_invoice' and b.status='paid'
      )
      and (
        (t.reserved_for_launch and exists (
          select 1 from control_center_private.tennis_premium_launch_control_v1 lc
          where lc.id=true and lc.unpaused_at is null
        ))
        or (not t.reserved_for_launch and t.expires_at>now())
      )
  );
$function$;
revoke all on function public.has_active_premium_v1(),public.get_my_tennis_premium_trial_v1(text) from public,anon;
grant execute on function public.has_active_premium_v1(),public.get_my_tennis_premium_trial_v1(text) to authenticated,service_role;
revoke all on function public.ensure_private_life_starter_home_v1(uuid),public.process_premium_tournament_watch_openings_v1(),public.process_private_life_running_costs_to_current_v1() from public,anon,authenticated;
grant execute on function public.ensure_private_life_starter_home_v1(uuid),public.process_premium_tournament_watch_openings_v1(),public.process_private_life_running_costs_to_current_v1() to service_role;
-- Apply the exact generated release candidate atomically on a clean disposable schema.
\ir ../docs/tennis-vote-release-candidate.sql
\ir tennis-vote-configured-roster-smoke.sql
DO $acl$ BEGIN
 IF has_function_privilege('authenticated','public.ensure_private_life_starter_home_v1(uuid)','EXECUTE') OR has_function_privilege('authenticated','public.process_premium_tournament_watch_openings_v1()','EXECUTE') OR has_function_privilege('authenticated','public.process_private_life_running_costs_to_current_v1()','EXECUTE') THEN RAISE EXCEPTION 'existing ACL changed'; END IF;
END $acl$;
insert into public.tennis_vote_accounts_v1(user_id) values ('00000000-0000-4000-8000-000000000001'),('00000000-0000-4000-8000-000000000004');
insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) select user_id,current_date from public.tennis_vote_accounts_v1;
-- Existing paid account 2 and trial account 4 retain access; earned-only 1 gains it; free 5 stays locked.
do $$
declare u uuid; p uuid; result uuid; expected boolean;
begin
 for u in select id from auth.users where id in ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000004','00000000-0000-4000-8000-000000000005') loop
  select id into p from public.players where owner_user_id=u;
  expected:=u<>'00000000-0000-4000-8000-000000000005';
  result:=public.ensure_private_life_starter_home_v1(p);
  if (result is not null) is distinct from expected then raise exception 'starter home access mismatch for %',u; end if;
 end loop;
 if (public.process_private_life_running_costs_to_current_v1()->>'players_processed')::int<>3 then raise exception 'running cost access mismatch'; end if;
end $$;
insert into public.tournament_series values('10000000-0000-4000-8000-000000000001','Test open',true);
insert into public.tournament_editions values('10000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001','open',1);
insert into public.tournament_world_competitions values('10000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000002','test','open');
insert into public.player_premium_tournament_watches(player_id,competition_id) select id,'10000000-0000-4000-8000-000000000003' from public.players;
do $$ begin
 if (public.process_premium_tournament_watch_openings_v1()->>'notifications_sent')::int<>3 then raise exception 'watch access mismatch'; end if;
 if (public.process_premium_tournament_watch_openings_v1()->>'notifications_sent')::int<>0 then raise exception 'watch duplicate'; end if;
end $$;
-- Expired trial + queued voucher: activate before evaluating original expiry notice.
update public.tennis_premium_trials_v1 set started_at=now()-interval '8 days',expires_at=now()-interval '1 day',started_notified_at=now() where user_id='00000000-0000-4000-8000-000000000004';
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000004',true);
do $$ declare v jsonb;begin
 v:=public.get_my_tennis_premium_trial_v1('status');
 if v->>'state'<>'expired' or v->>'show_expired'<>'false' or not public.has_active_premium_v1() then raise exception 'earned handoff incorrect %',v; end if;
 if exists(select 1 from public.user_notifications where notification_code='premium.trial.expired') then raise exception 'false locked notice'; end if;
end $$;
-- Without an earned award the original expired trial notice and popup remain.
insert into public.tennis_premium_trials_v1(user_id,started_at,expires_at,started_notified_at) values('00000000-0000-4000-8000-000000000005',now()-interval '8 days',now()-interval '1 day',now());
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000005',true);
do $$ declare v jsonb;begin
 v:=public.get_my_tennis_premium_trial_v1('status');
 if v->>'show_expired'<>'true' or public.has_active_premium_v1() then raise exception 'original expiry changed %',v; end if;
 if (select count(*) from public.user_notifications where notification_code='premium.trial.expired')<>1 then raise exception 'original notice missing'; end if;
end $$;
-- Final integrated candidate: verify the private history and cursor exist and
-- the generated maintenance/reconciliation paths work, not only individual files.
do $integrated$
begin
 if to_regclass('tennis_vote_private.trial_coverage_events_v1') is null
 or to_regclass('tennis_vote_private.membership_coverage_events_v1') is null
 or to_regprocedure('tennis_vote_private.prune_coverage_history_v1(integer)') is null then raise exception 'consolidated history components missing';end if;
 if has_table_privilege('authenticated','tennis_vote_private.trial_coverage_events_v1','SELECT')
 or has_table_privilege('authenticated','tennis_vote_private.membership_coverage_events_v1','SELECT')
 or has_function_privilege('authenticated','tennis_vote_private.prune_coverage_history_v1(integer)','EXECUTE') then raise exception 'coverage history access leaked';end if;
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000004' and remaining_seconds=864000 and active_since is not null and accounted_through is not null) then raise exception 'integrated trial handoff lost earned time';end if;
end
$integrated$;
set local role service_role;
select public.tennis_vote_maintenance_v1(200);
select tennis_vote_private.prune_coverage_history_v1(200);
reset role;

-- Manual self-confirmation is explicitly allowed per provider, never external proof.
update public.tennis_vote_rollout_v1 set enabled=true;
update public.tennis_vote_providers_v1 set enabled=true,policy_evidence='synthetic local fixture only' where required;
set local role service_role;
do $manual$ declare u uuid:='00000000-0000-4000-8000-000000000005'; r jsonb;
begin
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 if r->>'status'<>'disabled' then raise exception 'missing manual permission did not fail closed';end if;
end $manual$;
reset role;
update public.tennis_vote_providers_v1 set self_claim_allowed=true where required;
set local role service_role;
do $manual$ declare u uuid:='00000000-0000-4000-8000-000000000005'; k uuid; r jsonb;
begin
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 if r->>'enrolled'<>'true' then raise exception 'manual enroll failed';end if;
 r:=public.tennis_vote_action_v1(u,'start','browsergameradar');k:=(r->>'token')::uuid;
 r:=public.tennis_vote_action_v1(u,'claim','browsergameradar',k,true);
 if r->>'status'<>'too_early' then raise exception 'early manual claim allowed';end if;
 update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
 r:=public.tennis_vote_action_v1(u,'claim','browsergameradar',k,true);
 if r->>'status'<>'self_confirmed' then raise exception 'manual claim failed %',r;end if;
 r:=public.tennis_vote_action_v1(u,'claim','browsergameradar',k,true);
 if r->>'status'<>'duplicate' then raise exception 'manual duplicate allowed';end if;
 if not exists(select 1 from public.tennis_vote_events_v1 where user_id=u and provider='browsergameradar' and confirmation_method='self_confirmed') then raise exception 'manual receipt mislabeled';end if;
end $manual$;
-- Complete a genuine server-side weekly settlement from the synthetic milestone.
do $reward$
declare u uuid:='00000000-0000-4000-8000-000000000005'; other_user uuid:='00000000-0000-4000-8000-000000000006'; p text; k uuid; r jsonb; receipt uuid; prior bigint;
begin
 if exists(select 1 from tennis_vote_private.reward_receipts_v1 where user_id=u) then raise exception 'unpaid daily claim created receipt';end if;
 select coalesce((select coins_balance from public.user_wallets where user_id=u),0) into prior;
 update public.tennis_vote_accounts_v1 set cycle=6,streak=6,pending_coins=6,last_completed=(clock_timestamp() at time zone 'UTC')::date-1 where user_id=u;
 for p in select provider from public.tennis_vote_providers_v1 where required and provider<>'browsergameradar' order by provider loop
  r:=public.tennis_vote_action_v1(u,'start',p); k:=(r->>'token')::uuid;
  update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
  r:=public.tennis_vote_action_v1(u,'claim',p,k,true);
 end loop;
 if (r->>'paid')::int<>10 or jsonb_array_length(r->'rewardReceipts')<>1 or (r->'rewardReceipts'->0->>'amount')::int<>10 or (r->'rewardReceipts'->0->>'balanceAfter')::bigint<>prior+10 then raise exception 'weekly popup mismatch %',r;end if;
 if (select coins_balance from public.user_wallets where user_id=u)<>prior+10 or not exists(select 1 from public.coin_ledger where user_id=u and reference_id=r->'rewardReceipts'->0->>'reference' and amount=10 and balance_after=prior+10) then raise exception 'receipt without committed ledger path';end if;
 receipt:=(r->'rewardReceipts'->0->>'id')::uuid;
 r:=public.tennis_vote_action_v1(u,'status');
 if (r->'rewardReceipts'->0->>'id')::uuid is distinct from receipt then raise exception 'lost response recovery failed';end if;
 r:=public.tennis_vote_action_v1(other_user,'reward_ack',null,receipt);
 if r->>'status'<>'invalid_receipt' then raise exception 'cross-account acknowledgment';end if;
 r:=public.tennis_vote_action_v1(u,'reward_ack',null,receipt);
 if r->>'status'<>'ok' or jsonb_array_length(r->'rewardReceipts')<>0 then raise exception 'ack failed';end if;
 r:=public.tennis_vote_action_v1(u,'reward_ack',null,receipt);
 if r->>'status'<>'ok' or (select coins_balance from public.user_wallets where user_id=u)<>prior+10 then raise exception 'duplicate ack changed wallet';end if;
end $reward$;
-- The normal 30-day payout is the remaining 5 Coins after four weekly credits.
-- Force a rollback of the final claim and prove all three writes roll back,
-- then perform the same claim successfully and inspect the actual receipt.
do $monthly$
declare u uuid:='00000000-0000-4000-8000-000000000006'; p text; k uuid; r jsonb; prior bigint; receipt uuid; final_provider text;
begin
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 if r->>'enrolled'<>'true' then raise exception 'monthly fixture enroll failed';end if;
 select coalesce((select coins_balance from public.user_wallets where user_id=u),0) into prior;
 update public.tennis_vote_accounts_v1 set cycle=1,streak=29,pending_coins=0,monthly_paid=40,last_completed=(clock_timestamp() at time zone 'UTC')::date-1 where user_id=u;
 for p in select provider from public.tennis_vote_providers_v1 where required order by provider loop
  r:=public.tennis_vote_action_v1(u,'start',p); k:=(r->>'token')::uuid;
  update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
  final_provider:=p;
  if p<>'webgamejp' then
   r:=public.tennis_vote_action_v1(u,'claim',p,k,true);
   if (r->>'paid')::int<>0 or jsonb_array_length(r->'rewardReceipts')<>0 then raise exception 'premature reward popup';end if;
  end if;
 end loop;
 if final_provider<>'webgamejp' then raise exception 'monthly fixture provider ordering changed';end if;
 begin
  r:=public.tennis_vote_action_v1(u,'claim',final_provider,k,true);
  if (r->>'paid')::int<>5 or jsonb_array_length(r->'rewardReceipts')<>1 then raise exception 'monthly settlement missing';end if;
  raise exception using errcode='P0099',message='synthetic rollback';
 exception when sqlstate 'P0099' then null;
 end;
 if coalesce((select coins_balance from public.user_wallets where user_id=u),0)<>prior
 or exists(select 1 from public.coin_ledger where user_id=u and reference_id like 'tennis-vote:v1:%')
 or exists(select 1 from tennis_vote_private.reward_receipts_v1 where user_id=u)
 or exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id=u) then raise exception 'rolled-back credit, Premium or receipt survived';end if;
 r:=public.tennis_vote_action_v1(u,'claim',final_provider,k,true);
 if (r->>'paid')::int<>5 or (r->'rewardReceipts'->0->>'amount')::int<>5 or (r->'rewardReceipts'->0->>'balanceAfter')::bigint<>prior+5 then raise exception 'monthly credit receipt mismatch %',r;end if;
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id=u and days=10) then raise exception 'monthly Premium missing';end if;
 if (select count(*) from public.coin_ledger where user_id=u and reference_id like 'tennis-vote:v1:%')<>1 then raise exception 'monthly duplicate ledger';end if;
 receipt:=(r->'rewardReceipts'->0->>'id')::uuid;
 r:=public.tennis_vote_action_v1(u,'claim',final_provider,k,true);
 if r->>'status'<>'duplicate' or (select coins_balance from public.user_wallets where user_id=u)<>prior+5 then raise exception 'duplicate monthly payment';end if;
 r:=public.tennis_vote_action_v1(u,'status');
 if jsonb_array_length(r->'rewardReceipts')<>1 or (r->'rewardReceipts'->0->>'id')::uuid is distinct from receipt then raise exception 'monthly popup not recoverable';end if;
end $monthly$;
reset role;
do $acl$ begin
 if has_table_privilege('authenticated','tennis_vote_private.reward_receipts_v1','SELECT') or has_function_privilege('authenticated','tennis_vote_private.pending_reward_receipts_v1(uuid)','EXECUTE') then raise exception 'receipt access leaked';end if;
end $acl$;
rollback;
