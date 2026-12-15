-- Draft, opt-in championship scheduler. Do not enable until sandbox acceptance.
alter table public.national_team_competition_config
  add column if not exists balanced_knockout_enabled boolean not null default false;

create table public.national_team_knockout_draws (
  world text not null check (world in ('ATP','WTA')),
  season_number integer not null check (season_number>0),
  locked_game_day integer not null,
  primary key(world,season_number)
);

create table public.national_team_knockout_nodes (
  world text not null,
  season_number integer not null,
  round_no integer not null check (round_no between 1 and 5),
  match_no integer not null check (match_no>=1 and match_no<=32/(2^round_no)),
  home_association_id uuid references public.national_associations(id) on delete restrict,
  away_association_id uuid references public.national_associations(id) on delete restrict,
  fixture_id uuid unique references public.national_team_fixtures(id) on delete restrict,
  winner_association_id uuid references public.national_associations(id) on delete restrict,
  resolved boolean not null default false,
  primary key(world,season_number,round_no,match_no),
  foreign key(world,season_number) references public.national_team_knockout_draws(world,season_number) on delete cascade,
  check (home_association_id is null or away_association_id is null or home_association_id<>away_association_id),
  check (winner_association_id is null or
    (resolved and (winner_association_id is not distinct from home_association_id
      or winner_association_id is not distinct from away_association_id)))
);
alter table public.national_team_knockout_draws enable row level security;
alter table public.national_team_knockout_nodes enable row level security;
revoke all on public.national_team_knockout_draws,public.national_team_knockout_nodes from public,anon,authenticated;

-- Same seed order as src/lib/nationalKnockoutDraw.mjs.
create or replace function public.national_knockout_seed_order_v1(p_capacity integer)
returns integer[] language plpgsql immutable strict set search_path=public,pg_temp as $$
declare
  v_order integer[]:=array[1,2];
  v_next integer[];
  v_size integer:=4;
  i integer;
begin
  if p_capacity not in (2,4,8,16,32) then raise exception 'Unsupported knockout capacity'; end if;
  while v_size<=p_capacity loop
    v_next:=array[]::integer[];
    for i in 1..cardinality(v_order) loop
      if i%2=1 then v_next:=v_next||array[v_order[i],v_size+1-v_order[i]];
      else v_next:=v_next||array[v_size+1-v_order[i],v_order[i]]; end if;
    end loop;
    v_order:=v_next;
    v_size:=v_size*2;
  end loop;
  return v_order;
end;
$$;

-- True activation chronology, with deterministic fallback for older records.
-- Same ordering is used for bootstrap eligibility, browser projection and locked draw.
create or replace function public.national_team_activation_order_v1(p_world text)
returns table(association_id uuid, global_rank integer, region_code text)
language sql stable set search_path=public,pg_temp as $
  select a.id,row_number() over(order by a.activated_game_day,
    coalesce(ev.activated_at,a.created_at),a.id)::integer,a.region_code
  from public.national_associations a
  left join lateral (
    select min(e.created_at) as activated_at
    from public.national_association_events e
    where e.association_id=a.id and e.event_type='association_activated'
  ) ev on true
  where a.world=p_world and a.activated_game_day is not null
    and a.status in ('active','renewal_required')
$;
revoke all on function public.national_team_activation_order_v1(text) from public,anon,authenticated;

create or replace function public.national_team_bootstrap_division_v1(
  p_association_id uuid,
  p_display_season integer
)
returns uuid
language plpgsql
stable
security definer
set search_path=public,pg_temp
as $
declare
  cfg public.national_team_competition_config%rowtype;
  a public.national_associations%rowtype;
  v_global_rank integer;
  v_regional_rank integer;
  v_group integer;
  v_division uuid;
begin
  select * into cfg from public.national_team_competition_config where id=1;
  select * into a from public.national_associations where id=p_association_id;

  if not found or a.status not in ('active','renewal_required') then return null; end if;
  if p_display_season<>cfg.official_launch_season then return null; end if;

  select r.global_rank into v_global_rank
  from public.national_team_activation_order_v1(a.world) r where r.association_id=a.id;
  if v_global_rank is null then return null; end if;

  if v_global_rank<=32 then
    -- Once the launch draw is locked, a late activation must not become an
    -- unplayed Q1 entry and be wrongly relegated by season accounting.
    if exists(select 1 from public.national_team_knockout_draws
      where world=a.world and season_number=p_display_season)
      and not exists(select 1 from public.national_team_division_entries e
        where e.association_id=a.id and e.season_number=p_display_season)
    then return null; end if;
    select id into v_division
    from public.national_team_divisions
    where world=a.world and region_code='GLOBAL' and division_code='qualifier_r1' and is_active
    limit 1;
    return v_division;
  elsif v_global_rank<=64 then
    select id into v_division
    from public.national_team_divisions
    where world=a.world and region_code='GLOBAL' and division_code='world_group_i' and is_active
    limit 1;
    return v_division;
  elsif v_global_rank<=96 then
    select id into v_division
    from public.national_team_divisions
    where world=a.world and region_code='GLOBAL' and division_code='world_group_ii' and is_active
    limit 1;
    return v_division;
  end if;

  select count(*)::integer into v_regional_rank
  from public.national_team_activation_order_v1(a.world) r
  where r.region_code=a.region_code and r.global_rank>96 and r.global_rank<=v_global_rank;

  v_group:=greatest(1,ceil(v_regional_rank/8.0)::integer);

  select id into v_division
  from public.national_team_divisions
  where world=a.world
    and region_code=a.region_code
    and division_code='regional_group_'||v_group::text
    and is_active
  limit 1;

  if v_division is null then
    select id into v_division
    from public.national_team_divisions
    where world=a.world
      and region_code=a.region_code
      and is_active
    order by tier_level desc
    limit 1;
  end if;

  return v_division;
end;
$;
create or replace function public.prepare_national_team_division_entries_v1(p_season_number integer)
returns integer
language plpgsql
security definer
set search_path=public,pg_temp
as $
declare
  cfg public.national_team_competition_config%rowtype;
  a record;
  prev record;
  target_division uuid;
  target_tier integer;
  created_count integer:=0;
begin
  select * into cfg from public.national_team_competition_config where id=1;
  if p_season_number<cfg.official_launch_season then return 0; end if;

  for a in
    select na.*
    from public.national_associations na
    where na.activated_game_day is not null
      and na.status in ('active','renewal_required')
    order by na.activated_game_day,na.country_code
  loop
    if exists(
      select 1
      from public.national_team_division_entries e
      where e.association_id=a.id
        and e.season_number=p_season_number
        and e.status='active'
    ) then
      continue;
    end if;

    target_division:=null;

    if p_season_number=cfg.official_launch_season then
      perform public.ensure_national_team_regional_capacity_v1(a.world,a.region_code);
      target_division:=public.national_team_bootstrap_division_v1(a.id,p_season_number);
    else
      select e.division_id,e.sporting_outcome,d.tier_level,d.region_code
      into prev
      from public.national_team_division_entries e
      join public.national_team_divisions d on d.id=e.division_id
      where e.association_id=a.id
        and e.season_number=p_season_number-1
      order by e.created_at desc
      limit 1;

      if prev.division_id is null then
        perform public.ensure_national_team_regional_capacity_v1(a.world,a.region_code);

        select id into target_division
        from public.national_team_divisions
        where world=a.world
          and region_code=a.region_code
          and is_active
        order by tier_level desc
        limit 1;
      elsif prev.sporting_outcome='promoted' then
        if prev.region_code<>'GLOBAL' and prev.tier_level=6 then
          select id into target_division
          from public.national_team_divisions
          where world=a.world and region_code='GLOBAL' and tier_level=5 and is_active
          limit 1;
        else
          target_tier:=greatest(1,prev.tier_level-1);
          select id into target_division
          from public.national_team_divisions
          where world=a.world
            and region_code=prev.region_code
            and tier_level=target_tier
            and is_active
          limit 1;
        end if;
      elsif prev.sporting_outcome='relegated' then
        if prev.region_code='GLOBAL' and prev.tier_level=5 then
          select id into target_division
          from public.national_team_divisions
          where world=a.world and region_code=a.region_code and tier_level=6 and is_active
          limit 1;
        else
          target_tier:=prev.tier_level+1;
          select id into target_division
          from public.national_team_divisions
          where world=a.world
            and region_code=case when prev.region_code='GLOBAL' then 'GLOBAL' else a.region_code end
            and tier_level=target_tier
            and is_active
          limit 1;

          if target_division is null and prev.region_code<>'GLOBAL' then
            perform public.ensure_national_team_regional_capacity_v1(a.world,a.region_code);
            select id into target_division
            from public.national_team_divisions
            where world=a.world and region_code=a.region_code and is_active
            order by tier_level desc
            limit 1;
          end if;
        end if;
      else
        target_division:=prev.division_id;
      end if;
    end if;

    if target_division is not null then
      insert into public.national_team_division_entries(
        association_id,division_id,season_number,status,entry_reason
      )
      values(
        a.id,target_division,p_season_number,'active',
        case
          when p_season_number=cfg.official_launch_season then 'new_association'
          when prev.division_id is null then 'new_association'
          when prev.sporting_outcome='promoted' then 'promoted'
          when prev.sporting_outcome='relegated' then 'relegated'
          else 'retained'
        end
      )
      on conflict(association_id,season_number) do nothing;

      if found then created_count:=created_count+1; end if;
    end if;
  end loop;

  return created_count;
end;
$;
revoke all on function public.national_team_bootstrap_division_v1(uuid,integer) from public,anon,authenticated;
revoke all on function public.prepare_national_team_division_entries_v1(integer) from public,anon,authenticated;

create or replace function public.schedule_balanced_national_knockout_v1(p_window_id uuid)
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare
  w public.national_team_windows%rowtype;
  cfg public.national_team_competition_config%rowtype;
  n public.national_team_knockout_nodes%rowtype;
  f public.national_team_fixtures%rowtype;
  v_left public.national_team_knockout_nodes%rowtype;
  v_right public.national_team_knockout_nodes%rowtype;
  v_day integer:=public.national_team_current_abs_day_v1();
  v_seeds integer[]:=public.national_knockout_seed_order_v1(32);
  v_teams uuid[];
  v_home uuid;
  v_away uuid;
  v_round integer;
  v_match integer;
  v_division uuid;
  v_start integer;
  v_fixture uuid;
  v_host_association uuid;
  v_central_event_key text;
  v_prior_fixture uuid;
  v_team_id uuid;
  v_country text;
  v_city text;
  v_lat double precision;
  v_lon double precision;
  v_count integer:=0;
begin
  select * into w from public.national_team_windows where id=p_window_id;
  if not found then raise exception 'National-team window not found'; end if;
  select * into cfg from public.national_team_competition_config where id=1;
  if not cfg.balanced_knockout_enabled or w.season_number<>cfg.official_launch_season
    or w.window_mode='friendly_only' or w.window_number not in (1,3,4)
    or w.status in ('cancelled','completed') or v_day<w.announcement_absolute_day
    or v_day>w.end_absolute_day then return 0; end if;

  -- Serialize all championship rounds and retries for this world and season.
  perform pg_advisory_xact_lock(hashtext('national-balanced-'||w.world),w.season_number);
  if not exists(select 1 from public.national_team_knockout_draws
      where world=w.world and season_number=w.season_number) then
    if w.window_number<>1 or v_day>=w.start_absolute_day then return 0; end if;
    -- Never overwrite or reinterpret a pre-existing official draw.
    if exists(select 1 from public.national_team_fixtures x
      join public.national_team_windows xw on xw.id=x.window_id
      join public.national_team_divisions xd on xd.id=x.division_id
      where xw.world=w.world and xw.season_number=w.season_number
      and xd.division_code in ('qualifier_r1','qualifier_r2','final_8')) then
      raise exception 'Existing championship fixtures require explicit migration before enabling balanced draw';
    end if;
    perform public.prepare_national_team_division_entries_v1(w.season_number);
    select array_agg(a.id order by r.global_rank) into v_teams
    from public.national_team_division_entries e
    join public.national_associations a on a.id=e.association_id
    join public.national_team_divisions d on d.id=e.division_id
    join public.national_team_activation_order_v1(w.world) r on r.association_id=a.id
    where d.world=w.world and d.division_code='qualifier_r1'
      and e.season_number=w.season_number and e.status='active'
      and a.status in ('active','renewal_required');
    if coalesce(cardinality(v_teams),0)>32 then raise exception 'Championship draw exceeds 32 entrants'; end if;
    insert into public.national_team_knockout_draws values(w.world,w.season_number,v_day);
    for v_round in 1..5 loop
      for v_match in 1..(32/(2^v_round))::integer loop
        insert into public.national_team_knockout_nodes(world,season_number,round_no,match_no,home_association_id,away_association_id)
        values(w.world,w.season_number,v_round,v_match,
          case when v_round=1 then v_teams[v_seeds[v_match*2-1]] end,
          case when v_round=1 then v_teams[v_seeds[v_match*2]] end);
      end loop;
    end loop;
  end if;

  -- Resolve completed fixtures and byes in bracket order, then create only
  -- the fixtures for the appropriate competition window.
  for n in select * from public.national_team_knockout_nodes
      where world=w.world and season_number=w.season_number and not resolved
      order by round_no,match_no
  loop
    if n.fixture_id is not null then
      select * into f from public.national_team_fixtures where id=n.fixture_id;
      if f.status in ('completed','forfeit','cancelled') then
        update public.national_team_knockout_nodes
        set resolved=true,winner_association_id=f.winner_association_id
        where world=n.world and season_number=n.season_number and round_no=n.round_no and match_no=n.match_no;
      end if;
      continue;
    end if;
    if n.round_no=1 then
      v_home:=n.home_association_id; v_away:=n.away_association_id;
    else
      select * into v_left from public.national_team_knockout_nodes
        where world=n.world and season_number=n.season_number and round_no=n.round_no-1 and match_no=n.match_no*2-1;
      select * into v_right from public.national_team_knockout_nodes
        where world=n.world and season_number=n.season_number and round_no=n.round_no-1 and match_no=n.match_no*2;
      if not v_left.resolved or not v_right.resolved then continue; end if;
      v_home:=v_left.winner_association_id; v_away:=v_right.winner_association_id;
      update public.national_team_knockout_nodes set home_association_id=v_home,away_association_id=v_away
        where world=n.world and season_number=n.season_number and round_no=n.round_no and match_no=n.match_no;
    end if;
    -- A bye is not a played fixture and must not generate match statistics or fees.
    if v_home is null or v_away is null then
      update public.national_team_knockout_nodes set resolved=true,winner_association_id=coalesce(v_home,v_away)
        where world=n.world and season_number=n.season_number and round_no=n.round_no and match_no=n.match_no;
      continue;
    end if;
    if w.window_number<>(case when n.round_no=1 then 1 when n.round_no=2 then 3 else 4 end) then continue; end if;
    -- The window starts Monday. Regular ties/QF Tue-Wed; SF next Tue-Wed;
    -- final next Fri-Sat, all within the original two-week Final 8 window.
    v_start:=w.start_absolute_day+case when n.round_no=4 then 8 when n.round_no=5 then 11 else 1 end;
    -- Don't invent retroactive fixtures or create fixtures with already expired call-ups.
    if v_day>=v_start or public.current_game_second_v1()>=(v_start::bigint-1)*86400+18*3600
      or (n.round_no<=3 and v_day>least(w.callup_deadline_absolute_day,v_start-7)) then continue; end if;
    select id into strict v_division from public.national_team_divisions
      where world=w.world and region_code='GLOBAL' and is_active
      and division_code=case when n.round_no=1 then 'qualifier_r1' when n.round_no=2 then 'qualifier_r2' else 'final_8' end;
    -- Final 8 is one central event: persist the venue via its first fixture,
    -- and reuse it for every subsequent tie (including a cancelled first tie).
    v_host_association:=v_home;
    v_central_event_key:=null;
    v_city:=null; v_country:=null; v_lat:=null; v_lon:=null;
    if n.round_no>=3 then
      v_central_event_key:=format('national-final8:%s:%s',w.world,w.season_number);
      select * into f from public.national_team_fixtures
      where window_id=w.id and central_event_key=v_central_event_key order by created_at,id limit 1;
      if found then
        v_host_association:=f.host_association_id; v_city:=f.host_city;
        v_country:=f.host_country_code; v_lat:=f.host_latitude; v_lon:=f.host_longitude;
      else
        -- All qualifiers must be known before selecting a stable host.
        if exists(select 1 from public.national_team_knockout_nodes
          where world=w.world and season_number=w.season_number and round_no=2 and not resolved)
        then continue; end if;
        select winner_association_id into v_host_association
        from public.national_team_knockout_nodes
        where world=w.world and season_number=w.season_number and round_no=2
          and resolved and winner_association_id is not null order by match_no limit 1;
      end if;
    end if;
    if v_city is null then
      select country_code into strict v_country from public.national_associations where id=v_host_association;
      select h.city,h.latitude,h.longitude into v_city,v_lat,v_lon from public.player_home_city_options h
        where h.country_code=v_country and h.is_active order by h.sort_order,h.city limit 1;
      if v_city is null then
        select l.city,l.latitude,l.longitude into v_city,v_lat,v_lon from public.travel_locations l
          where l.country_code=v_country and l.is_active order by l.city limit 1;
      end if;
      if v_city is null then select name into v_city from public.countries where code=v_country; end if;
    end if;
    v_fixture:=public.create_national_team_fixture_v1(w.id,v_home,v_away,v_division,v_host_association,v_central_event_key,
      v_city,v_country,v_lat,v_lon,'hard','indoor',v_start,'five_match_standard');
    update public.national_team_fixtures set fixture_kind='official',
      window_tie_slot=case when n.round_no=4 then 2 when n.round_no=5 then 3 else 1 end,
      response_deadline_absolute_day=case when n.round_no>=4 then v_start-1 else response_deadline_absolute_day end,
      squad_deadline_absolute_day=case when n.round_no>=4 then v_start-1 else squad_deadline_absolute_day end,
      updated_at=now() where id=v_fixture;
    -- Carry only already accepted call-ups and nominated squad members from
    -- an earlier tie at this exact event. No new invitation is auto-accepted,
    -- and lineups remain independently editable/lockable for each fixture.
    if n.round_no>=4 then
      foreach v_team_id in array array[v_home,v_away] loop
        select x.id into v_prior_fixture from public.national_team_fixtures x
        where x.window_id=w.id and x.central_event_key=v_central_event_key
          and x.id<>v_fixture and x.tie_start_absolute_day<v_start
          and x.winner_association_id=v_team_id and x.status in ('completed','forfeit')
        order by x.tie_start_absolute_day desc,x.id limit 1;
        if v_prior_fixture is null then continue; end if;
        insert into public.national_team_callups(fixture_id,association_id,player_id,invited_by_user_id,status,
          response_deadline_absolute_day,expected_compensation_usd,invited_game_day,responded_game_day)
        select v_fixture,c.association_id,c.player_id,c.invited_by_user_id,'accepted',
          v_start-1,c.expected_compensation_usd,c.invited_game_day,c.responded_game_day
        from public.national_team_callups c
        where c.fixture_id=v_prior_fixture and c.association_id=v_team_id and c.status='accepted'
          and exists(select 1 from public.national_association_memberships m
            where m.association_id=c.association_id and m.player_id=c.player_id and m.status='active')
          and exists(select 1 from public.player_calendar_commitments pc
            where pc.player_id=c.player_id and pc.source_type='national_team' and pc.source_id=w.id
              and pc.status='committed'
              and pc.location_key=format('national:%s:%s:%s',w.id,v_country,
                lower(regexp_replace(v_city,'\s+','-','g'))))
        on conflict(fixture_id,player_id) do nothing;
        insert into public.national_team_squad_members(fixture_id,association_id,player_id,nominated_by_user_id,nominated_game_day)
        select v_fixture,s.association_id,s.player_id,s.nominated_by_user_id,s.nominated_game_day
        from public.national_team_squad_members s
        join public.national_team_callups c on c.fixture_id=v_fixture and c.player_id=s.player_id
          and c.association_id=s.association_id and c.status='accepted'
        where s.fixture_id=v_prior_fixture and s.association_id=v_team_id
        on conflict(fixture_id,player_id) do nothing;
      end loop;
    end if;
    update public.national_team_knockout_nodes set fixture_id=v_fixture
      where world=n.world and season_number=n.season_number and round_no=n.round_no and match_no=n.match_no;
    v_count:=v_count+1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.national_knockout_seed_order_v1(integer) from public,anon,authenticated;
revoke all on function public.schedule_balanced_national_knockout_v1(uuid) from public,anon,authenticated;


create or replace function public.schedule_national_window_pairings_v1(p_window_id uuid)
returns integer
language plpgsql
security definer
set search_path=public,pg_temp
as $$
declare
  w public.national_team_windows%rowtype;
  cfg public.national_team_competition_config%rowtype;
  d record;
  team record;
  pending uuid:=null;
  v_count integer:=0;
  v_country text;
  v_city text;
  v_lat double precision;
  v_lon double precision;
  v_fixture uuid;
begin
  select * into w from public.national_team_windows where id=p_window_id;
  if not found then raise exception 'National-team window not found.'; end if;

  select * into cfg from public.national_team_competition_config where id=1;

  if w.season_number<cfg.official_launch_season or w.window_mode='friendly_only' then
    pending:=null;

    for team in
      select a.id association_id
      from public.national_associations a
      where a.world=w.world
        and a.status in ('active','renewal_required')
      order by a.activated_game_day,a.country_code
    loop
      if pending is null then
        pending:=team.association_id;
      else
        if not exists(
          select 1
          from public.national_team_fixtures f
          where f.window_id=w.id
            and f.status<>'cancelled'
            and (
              (f.home_association_id=pending and f.away_association_id=team.association_id)
              or
              (f.home_association_id=team.association_id and f.away_association_id=pending)
            )
        ) then
          select country_code into v_country
          from public.national_associations
          where id=pending;

          select h.city,h.latitude,h.longitude
          into v_city,v_lat,v_lon
          from public.player_home_city_options h
          where h.country_code=v_country and h.is_active
          order by h.sort_order,h.city
          limit 1;

          if v_city is null then
            select l.city,l.latitude,l.longitude
            into v_city,v_lat,v_lon
            from public.travel_locations l
            where l.country_code=v_country and l.is_active
            order by l.city
            limit 1;
          end if;

          if v_city is null then
            select name into v_city from public.countries where code=v_country;
          end if;

          v_fixture:=public.create_national_team_fixture_v1(
            w.id,pending,team.association_id,null,pending,null,
            v_city,v_country,v_lat,v_lon,'hard','indoor',
            w.start_absolute_day,'five_match_standard'
          );

          update public.national_team_fixtures
          set fixture_kind='friendly',updated_at=now()
          where id=v_fixture;

          v_count:=v_count+1;
        end if;
        pending:=null;
      end if;
    end loop;

    return v_count;
  end if;

  -- The championship is handled separately from group/friendly pairings.
  if cfg.balanced_knockout_enabled and w.season_number=cfg.official_launch_season then
    v_count:=v_count+public.schedule_balanced_national_knockout_v1(w.id);
  end if;

  for d in
    select id,region_code,tier_level
    from public.national_team_divisions
    where world=w.world
      and is_active
      and not (cfg.balanced_knockout_enabled and w.season_number=cfg.official_launch_season
               and region_code='GLOBAL' and tier_level between 1 and 3)
      and (
        (w.window_number=1 and region_code='GLOBAL' and tier_level between 3 and 5)
        or
        (w.window_number=2 and region_code<>'GLOBAL')
        or
        (w.window_number=3 and region_code='GLOBAL' and tier_level between 2 and 5)
        or
        (w.window_number=4 and region_code='GLOBAL' and tier_level=1)
      )
    order by tier_level,sort_order,division_code
  loop
    pending:=null;

    for team in
      select e.association_id
      from public.national_team_division_entries e
      join public.national_associations a on a.id=e.association_id
      left join public.national_team_division_standings s
        on s.division_id=e.division_id
       and s.season_number=e.season_number
       and s.association_id=e.association_id
      where e.division_id=d.id
        and e.season_number=w.season_number
        and e.status='active'
        and a.status in ('active','renewal_required')
      order by coalesce(s.standings_points,0) desc,
               coalesce(s.ties_won,0) desc,
               a.country_code
    loop
      if pending is null then
        pending:=team.association_id;
      else
        if not exists(
          select 1
          from public.national_team_fixtures f
          where f.window_id=w.id
            and f.status<>'cancelled'
            and (
              (f.home_association_id=pending and f.away_association_id=team.association_id)
              or
              (f.home_association_id=team.association_id and f.away_association_id=pending)
            )
        ) then
          select country_code into v_country
          from public.national_associations
          where id=pending;

          select h.city,h.latitude,h.longitude
          into v_city,v_lat,v_lon
          from public.player_home_city_options h
          where h.country_code=v_country and h.is_active
          order by h.sort_order,h.city
          limit 1;

          if v_city is null then
            select l.city,l.latitude,l.longitude
            into v_city,v_lat,v_lon
            from public.travel_locations l
            where l.country_code=v_country and l.is_active
            order by l.city
            limit 1;
          end if;

          if v_city is null then
            select name into v_city from public.countries where code=v_country;
          end if;

          v_fixture:=public.create_national_team_fixture_v1(
            w.id,pending,team.association_id,d.id,pending,null,
            v_city,v_country,v_lat,v_lon,'hard','indoor',
            w.start_absolute_day,'five_match_standard'
          );

          update public.national_team_fixtures
          set fixture_kind='official',updated_at=now()
          where id=v_fixture;

          v_count:=v_count+1;
        end if;
        pending:=null;
      end if;
    end loop;
  end loop;

  return v_count;
end;
$$;


revoke all on function public.schedule_national_window_pairings_v1(uuid) from public,anon,authenticated;

-- Allow authenticated human players to view national competition divisions before joining an association.
-- Squad selections, national call-ups and captain actions retain their independent authorization checks.
CREATE OR REPLACE FUNCTION public.get_national_team_division_browser_v1(p_division_id uuid DEFAULT NULL::uuid, p_group_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_assoc uuid;
  v_world text;
  v_season integer:=public.national_team_current_season_v1();
  v_display_season integer;
  v_launch integer;
  v_my_division uuid;
  v_selected uuid;
  v_selected_row public.national_team_divisions%rowtype;
  v_group text;
  v_format text;
  v_options jsonb;
  v_participants jsonb;
  v_fixtures jsonb;
  v_standings jsonb;
  v_groups jsonb;
begin
  if v_uid is null then raise exception 'Authentication required.'; end if;

  select m.association_id,a.world
  into v_assoc,v_world
  from public.national_association_memberships m
  join public.national_associations a on a.id=m.association_id
  where m.user_id=v_uid and m.status='active'
  order by m.joined_game_day desc,m.created_at desc
  limit 1;

  -- The divisions browser is a read-only competition overview for all
  -- authenticated human players. Actual national-team actions remain gated
  -- separately by association membership and captain authorization.
  if v_assoc is null then
    select p.world into v_world from public.players p
    where p.owner_user_id=v_uid and p.player_type='human'
      and p.moderation_status<>'rejected'
    order by p.created_at desc limit 1;
    if v_world is null then
      return jsonb_build_object('available',false,'reason','player_required');
    end if;
  end if;

  select official_launch_season into v_launch
  from public.national_team_competition_config
  where id=1;

  v_display_season:=greatest(v_season,v_launch);

  select e.division_id
  into v_my_division
  from public.national_team_division_entries e
  where e.association_id=v_assoc
    and e.season_number=v_display_season
    and e.status in ('active','completed')
  order by e.created_at desc
  limit 1;

  if v_my_division is null and v_assoc is not null then
    v_my_division:=public.national_team_bootstrap_division_v1(v_assoc,v_display_season);
  end if;
  if v_my_division is null then
    select d.id into v_my_division from public.national_team_divisions d
    where d.world=v_world and d.is_active
    order by d.tier_level,d.sort_order,d.region_code,d.label limit 1;
  end if;
  if v_my_division is null then
    return jsonb_build_object('available',false,'reason','no_divisions');
  end if;

  v_selected:=coalesce(p_division_id,v_my_division);

  select * into v_selected_row
  from public.national_team_divisions
  where id=v_selected and world=v_world and is_active;

  if not found then
    v_selected:=v_my_division;
    select * into v_selected_row
    from public.national_team_divisions
    where id=v_selected;
  end if;

  v_format:=case
    when v_selected_row.division_code in ('qualifier_r1','qualifier_r2','final_8') then 'knockout'
    else 'group'
  end;

  with opts as (
    select
      d.id,d.region_code,d.division_code,d.label,d.tier_level,d.capacity,d.sort_order,
      case
        when d.division_code in ('qualifier_r1','qualifier_r2','final_8') then 'knockout'
        else 'group'
      end format_kind,
      case
        when d.region_code='GLOBAL' and d.tier_level<=3 then 'Qualifiers'
        when d.region_code='GLOBAL' then 'World Groups'
        else 'Regional'
      end tier_family,
      case when d.region_code='GLOBAL' then null else d.region_code end selector_region,
      case
        when d.division_code in ('world_group_i','world_group_ii') then greatest(1,ceil(d.capacity/4.0)::integer)
        when d.region_code<>'GLOBAL' then greatest(1,ceil(d.capacity/4.0)::integer)
        else 0
      end group_count
    from public.national_team_divisions d
    where d.world=v_world and d.is_active
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'division_id',id,'region_code',region_code,'division_code',division_code,
    'label',label,'tier_level',tier_level,'capacity',capacity,
    'format_kind',format_kind,'tier_family',tier_family,
    'selector_region',selector_region,'group_count',group_count
  ) order by tier_level,sort_order,region_code,label),'[]'::jsonb)
  into v_options
  from opts;

  with actual as (
    select
      a.id association_id,a.name,a.country_code,a.activated_game_day,
      'official'::text placement_state
    from public.national_team_division_entries e
    join public.national_associations a on a.id=e.association_id
    where e.division_id=v_selected
      and e.season_number=v_display_season
      and e.status in ('active','completed')
      and a.status in ('active','renewal_required')
  ),
  projected as (
    select
      a.id association_id,a.name,a.country_code,a.activated_game_day,
      'projected'::text placement_state
    from public.national_associations a
    where a.world=v_world
      and a.status in ('active','renewal_required')
      and public.national_team_bootstrap_division_v1(a.id,v_display_season)=v_selected
      and not exists(
        select 1
        from public.national_team_division_entries e
        where e.association_id=a.id
          and e.season_number=v_display_season
          and e.status in ('active','completed')
      )
  ),
  combined as (
    select * from actual
    union all
    select * from projected
  ),
  ranked as (
    select
      c.*,
      row_number() over(order by r.global_rank nulls last,c.association_id)::integer seed_position,
      case when v_format='group'
        then chr(65 + floor((row_number() over(order by r.global_rank nulls last,c.association_id)-1)/4.0)::integer)
        else null
      end group_code
    from combined c
    left join public.national_team_activation_order_v1(v_world) r on r.association_id=c.association_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'association_id',association_id,'name',name,'country_code',country_code,
    'placement_state',placement_state,'seed_position',seed_position,
    'group_code',group_code,'is_mine',association_id=v_assoc
  ) order by seed_position),'[]'::jsonb)
  into v_participants
  from ranked;

  if v_format='group' then
    with participant_rows as (
      select
        (x->>'association_id')::uuid association_id,
        x->>'group_code' group_code
      from jsonb_array_elements(v_participants) x
    )
    select coalesce(
      nullif(trim(p_group_code),''),
      (select group_code from participant_rows where association_id=v_assoc limit 1),
      'A'
    )
    into v_group;

    with participant_rows as (
      select x->>'group_code' group_code
      from jsonb_array_elements(v_participants) x
    )
    select coalesce(jsonb_agg(distinct group_code order by group_code),'[]'::jsonb)
    into v_groups
    from participant_rows
    where group_code is not null;

    with participant_rows as (
      select
        (x->>'association_id')::uuid association_id,
        x->>'group_code' group_code
      from jsonb_array_elements(v_participants) x
    ),
    grp as (
      select association_id from participant_rows where group_code=v_group
    )
    select coalesce(jsonb_agg(jsonb_build_object(
      'fixture_id',f.id,'status',f.status,'fixture_kind',f.fixture_kind,
      'home_association_id',f.home_association_id,'home_name',ha.name,
      'home_country_code',ha.country_code,
      'away_association_id',f.away_association_id,'away_name',aa.name,
      'away_country_code',aa.country_code,
      'home_match_wins',f.home_match_wins,'away_match_wins',f.away_match_wins,
      'winner_association_id',f.winner_association_id,
      'tie_start_absolute_day',f.tie_start_absolute_day,
      'tie_end_absolute_day',f.tie_end_absolute_day,
      'window_tie_slot',f.window_tie_slot
    ) order by f.tie_start_absolute_day,f.created_at),'[]'::jsonb)
    into v_fixtures
    from public.national_team_fixtures f
    join public.national_associations ha on ha.id=f.home_association_id
    join public.national_associations aa on aa.id=f.away_association_id
    join public.national_team_windows w on w.id=f.window_id
    where f.division_id=v_selected
      and w.season_number=v_display_season
      and f.status<>'cancelled'
      and f.home_association_id in (select association_id from grp)
      and f.away_association_id in (select association_id from grp);

    with participant_rows as (
      select
        (x->>'association_id')::uuid association_id,
        x->>'name' association_name,
        x->>'country_code' country_code,
        x->>'group_code' group_code,
        coalesce((x->>'is_mine')::boolean,false) is_mine
      from jsonb_array_elements(v_participants) x
    ),
    grp as (
      select * from participant_rows where group_code=v_group
    ),
    ranked_standings as (
      select
        g.association_id,g.association_name,g.country_code,g.is_mine,
        coalesce(s.ties_played,0) ties_played,
        coalesce(s.ties_won,0) ties_won,
        coalesce(s.ties_lost,0) ties_lost,
        coalesce(s.matches_won,0) matches_won,
        coalesce(s.matches_lost,0) matches_lost,
        coalesce(s.standings_points,0) standings_points,
        row_number() over(
          order by coalesce(s.standings_points,0) desc,
                   coalesce(s.ties_won,0) desc,
                   (coalesce(s.matches_won,0)-coalesce(s.matches_lost,0)) desc,
                   g.association_name
        )::integer rank_position
      from grp g
      left join public.national_team_division_standings s
        on s.division_id=v_selected
       and s.season_number=v_display_season
       and s.association_id=g.association_id
    )
    select coalesce(jsonb_agg(jsonb_build_object(
      'rank_position',rank_position,'association_id',association_id,
      'association_name',association_name,'country_code',country_code,
      'ties_played',ties_played,'ties_won',ties_won,'ties_lost',ties_lost,
      'matches_won',matches_won,'matches_lost',matches_lost,
      'standings_points',standings_points,'is_mine',is_mine
    ) order by rank_position),'[]'::jsonb)
    into v_standings
    from ranked_standings;
  else
    v_group:=null;
    v_groups:='[]'::jsonb;

    select coalesce(jsonb_agg(jsonb_build_object(
      'fixture_id',f.id,'division_code',d.division_code,
      'status',f.status,'fixture_kind',f.fixture_kind,
      'home_association_id',f.home_association_id,'home_name',ha.name,
      'home_country_code',ha.country_code,
      'away_association_id',f.away_association_id,'away_name',aa.name,
      'away_country_code',aa.country_code,
      'home_match_wins',f.home_match_wins,'away_match_wins',f.away_match_wins,
      'winner_association_id',f.winner_association_id,
      'tie_start_absolute_day',f.tie_start_absolute_day,
      'tie_end_absolute_day',f.tie_end_absolute_day
    ) order by d.tier_level desc,f.tie_start_absolute_day,f.created_at),'[]'::jsonb)
    into v_fixtures
    from public.national_team_fixtures f
    join public.national_team_divisions d on d.id=f.division_id
    join public.national_associations ha on ha.id=f.home_association_id
    join public.national_associations aa on aa.id=f.away_association_id
    join public.national_team_windows w on w.id=f.window_id
    where d.world=v_world
      and d.division_code in ('qualifier_r1','qualifier_r2','final_8')
      and w.season_number=v_display_season
      and f.status<>'cancelled';

    v_standings:='[]'::jsonb;
  end if;

  return jsonb_build_object(
    'available',true,'world',v_world,'season_number',v_display_season,
    'my_association_id',v_assoc,'my_division_id',v_my_division,
    'selected_division',jsonb_build_object(
      'division_id',v_selected_row.id,'division_code',v_selected_row.division_code,
      'label',v_selected_row.label,'region_code',v_selected_row.region_code,
      'tier_level',v_selected_row.tier_level,'capacity',v_selected_row.capacity,
      'promotion_slots',v_selected_row.promotion_slots,
      'relegation_slots',v_selected_row.relegation_slots,'format_kind',v_format
    ),
    'selected_group_code',v_group,'group_codes',v_groups,
    'competition_options',v_options,'participants',v_participants,
    'fixtures',v_fixtures,'standings',v_standings,
    'knockout_nodes',case when v_format='knockout' then coalesce((
      select jsonb_agg(jsonb_build_object(
        'round_no',n.round_no,'match_no',n.match_no,'fixture_id',n.fixture_id,
        'resolved',n.resolved,'winner_association_id',n.winner_association_id,
        'home_association_id',n.home_association_id,'home_name',ha.name,'home_country_code',ha.country_code,
        'away_association_id',n.away_association_id,'away_name',aa.name,'away_country_code',aa.country_code
      ) order by n.round_no,n.match_no)
      from public.national_team_knockout_nodes n
      left join public.national_associations ha on ha.id=n.home_association_id
      left join public.national_associations aa on aa.id=n.away_association_id
      where n.world=v_world and n.season_number=v_display_season
    ),'[]'::jsonb) else '[]'::jsonb end
  );
end;
$function$
;

