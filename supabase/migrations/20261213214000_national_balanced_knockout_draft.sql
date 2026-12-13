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
    select array_agg(a.id order by a.activated_game_day,a.country_code,a.id) into v_teams
    from public.national_team_division_entries e
    join public.national_associations a on a.id=e.association_id
    join public.national_team_divisions d on d.id=e.division_id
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
    if w.window_number<>case when n.round_no=1 then 1 when n.round_no=2 then 3 else 4 end then continue; end if;
    v_start:=w.start_absolute_day+case when n.round_no=4 then 5 when n.round_no=5 then 10 else 0 end;
    -- Don't invent retroactive fixtures or create fixtures with already expired call-ups.
    if v_day>=v_start-2 then continue; end if;
    select id into strict v_division from public.national_team_divisions
      where world=w.world and region_code='GLOBAL' and is_active
      and division_code=case when n.round_no=1 then 'qualifier_r1' when n.round_no=2 then 'qualifier_r2' else 'final_8' end;
    select country_code into strict v_country from public.national_associations where id=v_home;
    select h.city,h.latitude,h.longitude into v_city,v_lat,v_lon from public.player_home_city_options h
      where h.country_code=v_country and h.is_active order by h.sort_order,h.city limit 1;
    if v_city is null then
      select l.city,l.latitude,l.longitude into v_city,v_lat,v_lon from public.travel_locations l
        where l.country_code=v_country and l.is_active order by l.city limit 1;
    end if;
    if v_city is null then select name into v_city from public.countries where code=v_country; end if;
    v_fixture:=public.create_national_team_fixture_v1(w.id,v_home,v_away,v_division,v_home,null,
      v_city,v_country,v_lat,v_lon,'hard','indoor',v_start,'five_match_standard');
    update public.national_team_fixtures set fixture_kind='official',
      response_deadline_absolute_day=case when n.round_no>=4 then v_start-3 else response_deadline_absolute_day end,
      squad_deadline_absolute_day=case when n.round_no>=4 then v_start-2 else squad_deadline_absolute_day end,
      updated_at=now() where id=v_fixture;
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
