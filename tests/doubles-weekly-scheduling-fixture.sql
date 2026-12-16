-- Isolated PostgreSQL fixture; no production credentials/data.
create role anon; create role authenticated;
create schema ace_doubles_review_private;
create table public.tournament_series(id uuid primary key,category_code text,surface text,city text,country_code text,latitude float8,longitude float8);
create table public.tournament_editions(id uuid primary key,tournament_series_id uuid,season_number integer,status text,start_day integer,end_day integer);
create table public.tournament_world_competitions(id uuid primary key,tournament_edition_id uuid,world text,status text);
create table public.tournament_categories(code text,qualification_rounds_max integer,main_draw_rest_day_first boolean,qualification_rest_day_first boolean);
create table public.tournament_schedule_slots(tournament_edition_id uuid,season_week smallint,phase text,slot_order smallint);
create table public.tournament_doubles_settings(tournament_series_id uuid,is_enabled boolean,draw_size smallint,estimated_match_duration_minutes smallint,minimum_recovery_minutes integer);
create table public.tournament_match_scheduling_rules(category_code text,court_count integer,regular_slot_minutes smallint[],late_slot_minutes smallint[]);
create table public.tournament_doubles_teams(id uuid primary key,competition_id uuid,player1_id uuid,player2_id uuid,status text,entry_strength_snapshot integer default 0,combined_ranking_points_snapshot integer default 0,created_at timestamptz default now());
create table public.tournament_doubles_matches(id uuid primary key,competition_id uuid,round_number smallint,round_label text,match_number smallint,bracket_size smallint,scheduled_season_week integer,scheduled_day smallint,scheduled_start_minute smallint,court_number smallint,estimated_duration_minutes smallint,actual_duration_minutes smallint,team1_id uuid,team2_id uuid,status text,schedule_reason text,created_at timestamptz default now(),updated_at timestamptz default now());
create table public.tournament_matches(id uuid primary key,competition_id uuid,draw_type text,scheduled_season_week integer,scheduled_day smallint,scheduled_start_minute smallint,court_number smallint,actual_duration_minutes smallint,estimated_duration_minutes smallint,status text,player1_id uuid,player2_id uuid,winner_id uuid);
create table public.tournament_match_simulations(match_id uuid,total_games integer,total_points integer);
create table public.tournament_entries(player_id uuid,competition_id uuid,entry_status text,draw_type text);
create table public.tournament_doubles_draw_publications(competition_id uuid);
create table public.player_calendar_commitments(player_id uuid,competition_id uuid,status text,source_id uuid,source_type text,starts_absolute_day integer,ends_absolute_day integer);
create table public.player_training_camp_bookings(id uuid,player_id uuid,program_id uuid,start_absolute_day integer,end_absolute_day integer,status text);
create table public.training_camp_programs(id uuid,location_id uuid);
create table public.training_camp_locations(id uuid,city text,country_code text,continent text,latitude float8,longitude float8);
create table public.national_team_fixtures(id uuid,window_id uuid,host_city text,host_country_code text,host_latitude float8,host_longitude float8,tie_start_absolute_day integer);
create table public.national_team_callups(fixture_id uuid,player_id uuid,status text);
create table ace_doubles_review_private.archives(match_id uuid,settled boolean,settled_game_second bigint);
create table fixture_clock(value bigint); insert into fixture_clock values(23*86400);
create function public.current_game_second_v1() returns bigint language sql stable as $$select value from fixture_clock$$;
create function public.get_current_game_day_internal_v1() returns table(season integer) language sql stable as $$select 1$$;
create function public.get_competition_window_v1(p uuid) returns table(start_absolute_day integer,end_absolute_day integer) language sql stable as $$select e.start_day,e.end_day from tournament_editions e join tournament_world_competitions c on c.tournament_edition_id=e.id where c.id=p$$;
create function public.country_continent_v1(text) returns text language sql immutable as $$select 'Europe'::text$$;
create function public.is_national_team_engine_competition_v1(uuid) returns boolean language sql immutable as $$select false$$;
create function public.simulated_tennis_duration_minutes_v1(integer,integer) returns integer language sql immutable as $$select 150$$;
create function ace_doubles_review_private.qualification_window_v1(uuid) returns table(start_day integer,end_day integer) language sql stable as $$select 30,36$$;
-- Route stub exercises the start decision without generating fictional production results.
create function ace_doubles_review_private.route_due_v1(p uuid) returns jsonb language plpgsql as $$begin update tournament_doubles_matches set status='in_progress' where id=p; return '{"status":"reserved"}'::jsonb;end$$;
CREATE OR REPLACE FUNCTION public.player_match_count_on_game_day_v1(p_player_id uuid, p_season integer, p_week integer, p_day integer, p_exclude_doubles_match uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select count(*)::integer from (
    select m.id from public.tournament_matches m
    join public.tournament_world_competitions wc on wc.id=m.competition_id
    join public.tournament_editions e on e.id=wc.tournament_edition_id
    where e.season_number=p_season and m.scheduled_season_week=p_week and m.scheduled_day=p_day
      and m.status not in ('cancelled','bye') and (m.player1_id=p_player_id or m.player2_id=p_player_id)
    union all
    select dm.id from public.tournament_doubles_matches dm
    join public.tournament_world_competitions wc on wc.id=dm.competition_id
    join public.tournament_editions e on e.id=wc.tournament_edition_id
    left join public.tournament_doubles_teams t1 on t1.id=dm.team1_id
    left join public.tournament_doubles_teams t2 on t2.id=dm.team2_id
    where e.season_number=p_season and dm.scheduled_season_week=p_week and dm.scheduled_day=p_day
      and dm.status not in ('cancelled','bye') and dm.id is distinct from p_exclude_doubles_match
      and p_player_id in (t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id)
  ) x;
$function$
;
CREATE OR REPLACE FUNCTION public.doubles_match_game_second_v1(p_match_id uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 select ((((e.season_number-1)::bigint*366)+2+((m.scheduled_season_week-1)::bigint*7)+(m.scheduled_day-1)::bigint)*86400 + coalesce(m.scheduled_start_minute,600)::bigint*60)
 from public.tournament_doubles_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join public.tournament_editions e on e.id=wc.tournament_edition_id where m.id=p_match_id;
$function$
;
CREATE OR REPLACE FUNCTION public.player_match_slot_conflict_v1(p_player_id uuid, p_competition_id uuid, p_season integer, p_week integer, p_day integer, p_start_minute integer, p_duration_minutes integer, p_recovery_minutes integer, p_exclude_doubles_match uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists(
    select 1
    from public.tournament_matches m
    join public.tournament_world_competitions wc on wc.id=m.competition_id
    join public.tournament_editions e on e.id=wc.tournament_edition_id
    left join public.tournament_match_simulations sim on sim.match_id=m.id
    where e.season_number=p_season and m.scheduled_season_week=p_week and m.scheduled_day=p_day
      and m.status not in ('cancelled','bye') and m.scheduled_start_minute is not null
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and p_start_minute < m.scheduled_start_minute + coalesce(m.actual_duration_minutes,
        case when sim.match_id is not null then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
        m.estimated_duration_minutes,150) + p_recovery_minutes
      and m.scheduled_start_minute < p_start_minute + p_duration_minutes + p_recovery_minutes
    union all
    select 1
    from public.tournament_doubles_matches dm
    join public.tournament_world_competitions wc on wc.id=dm.competition_id
    join public.tournament_editions e on e.id=wc.tournament_edition_id
    left join public.tournament_doubles_teams t1 on t1.id=dm.team1_id
    left join public.tournament_doubles_teams t2 on t2.id=dm.team2_id
    where e.season_number=p_season and dm.scheduled_season_week=p_week and dm.scheduled_day=p_day
      and dm.status not in ('cancelled','bye') and dm.scheduled_start_minute is not null
      and dm.id is distinct from p_exclude_doubles_match
      and p_player_id in (t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id)
      and p_start_minute < dm.scheduled_start_minute + coalesce(dm.actual_duration_minutes,dm.estimated_duration_minutes,105) + p_recovery_minutes
      and dm.scheduled_start_minute < p_start_minute + p_duration_minutes + p_recovery_minutes
  );
$function$
;
create function fixture_uuid(text) returns uuid language sql immutable as $$select md5($1)::uuid$$;

CREATE OR REPLACE FUNCTION public.player_commitment_locations_v1(p_player_id uuid)
 RETURNS TABLE(commitment_type text, reference_id text, start_absolute_day integer, end_absolute_day integer, city text, country_code text, continent text, latitude double precision, longitude double precision)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
with camps as (
  select
    'training_camp'::text,
    b.id::text,
    b.start_absolute_day,
    b.end_absolute_day,
    l.city,
    l.country_code,
    l.continent,
    l.latitude,
    l.longitude
  from public.player_training_camp_bookings b
  join public.training_camp_programs p on p.id=b.program_id
  join public.training_camp_locations l on l.id=p.location_id
  where b.player_id=p_player_id
    and b.status in ('booked','active','completed')
), event_ids as (
  select competition_id from public.tournament_entries where player_id=p_player_id and entry_status in ('active','eliminated','champion')
  union
  select competition_id from public.tournament_doubles_teams where p_player_id in (player1_id,player2_id) and status in ('active','eliminated','champion','withdrawn')
), event_calendar as (
  select wc.id competition_id,ed.season_number,ts.category_code,
    coalesce(
      (select min((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1) from public.tournament_matches m where m.competition_id=wc.id and m.draw_type='main_draw'),
      (select (ed.season_number-1)*366+2+(s.season_week-1)*7+case when s.phase='full' then tc.qualification_rounds_max when tc.main_draw_rest_day_first then 1 else 0 end
       from public.tournament_schedule_slots s where s.tournament_edition_id=ed.id and s.phase in ('main_draw','full') order by case when s.phase='main_draw' then 0 else 1 end,s.slot_order limit 1)
    )::integer main_start,
    (select (ed.season_number-1)*366+2+(min(s.season_week)-1)*7+case when tc.qualification_rest_day_first then 1 else 0 end
     from public.tournament_schedule_slots s where s.tournament_edition_id=ed.id and s.phase='qualification')::integer qual_start,
    w.start_absolute_day event_start,w.end_absolute_day event_end,
    ts.city,ts.country_code,public.country_continent_v1(ts.country_code) continent,ts.latitude,ts.longitude
  from event_ids i join public.tournament_world_competitions wc on wc.id=i.competition_id
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=ed.tournament_series_id
  join public.tournament_categories tc on tc.code=ts.category_code
  cross join lateral public.get_competition_window_v1(wc.id) w
  where wc.status<>'canceled' and ed.status<>'canceled' and not public.is_national_team_engine_competition_v1(wc.id)
), tournament_base as (
  select
    e.competition_id,
    e.draw_type,
    e.entry_status,
    te.season_number,
    ts.city,
    ts.country_code,
    public.country_continent_v1(ts.country_code) continent,
    ts.latitude,
    ts.longitude
  from public.tournament_entries e
  join public.tournament_world_competitions wc on wc.id=e.competition_id
  join public.tournament_editions te on te.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=te.tournament_series_id
  where e.player_id=p_player_id
    and e.entry_status in ('active','eliminated','champion')
    and wc.status<>'canceled'
    and te.status<>'canceled'
    and not public.is_national_team_engine_competition_v1(e.competition_id)
), tournaments as (
  select
    'tournament'::text commitment_type,
    tb.competition_id::text reference_id,
    coalesce(first_player.first_day,case when tb.draw_type='main_draw' then ec.main_start end,window_dates.start_absolute_day)::integer start_absolute_day,
    case
      when tb.entry_status='eliminated'
        then coalesce(elimination.elimination_absolute_day,completion.last_completed_absolute_day,first_player.first_day)::integer
      when tb.entry_status='champion'
        then coalesce(completion.last_completed_absolute_day,schedule_end.last_possible_day,first_player.first_day)::integer
      else coalesce(schedule_end.last_possible_day,first_player.first_day,window_dates.end_absolute_day)::integer
    end end_absolute_day,
    tb.city,
    tb.country_code,
    tb.continent,
    tb.latitude,
    tb.longitude
  from tournament_base tb
  join event_calendar ec on ec.competition_id=tb.competition_id
  left join lateral (
    select min(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer first_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and m.status not in ('bye','cancelled')
  ) first_player on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer last_possible_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.draw_type=tb.draw_type
      and m.status<>'cancelled'
  ) schedule_end on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer elimination_absolute_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.status='completed'
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and m.winner_id is not null
      and m.winner_id<>p_player_id
  ) elimination on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer last_completed_absolute_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.status='completed'
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
  ) completion on true
  left join lateral public.get_competition_window_v1(tb.competition_id) window_dates on true
  where first_player.first_day is not null
    or (tb.entry_status='active'
      and window_dates.start_absolute_day is not null
      and tb.season_number=(select season from public.get_current_game_day_internal_v1()))
), doubles_base as (
  select t.id,t.status,ec.*,
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active') active_count,
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active'
       and (a.entry_strength_snapshot,a.combined_ranking_points_snapshot,-extract(epoch from a.created_at))
        >(t.entry_strength_snapshot,t.combined_ranking_points_snapshot,-extract(epoch from t.created_at)))+
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active' and a.entry_strength_snapshot=t.entry_strength_snapshot and a.combined_ranking_points_snapshot=t.combined_ranking_points_snapshot and a.created_at=t.created_at and a.id<t.id)+1 entry_rank,
    exists(select 1 from public.tournament_doubles_draw_publications p where p.competition_id=t.competition_id) published
  from public.tournament_doubles_teams t join event_calendar ec on ec.competition_id=t.competition_id
  where p_player_id in(t.player1_id,t.player2_id) and t.status in ('active','eliminated','champion','withdrawn')
), doubles_stays as (
  select 'tournament'::text commitment_type,d.id_competition::text reference_id,
    coalesce(m.first_day,
      case when not d.published and d.qual_start is not null and
         ((d.category_code='grand_slam_2000' and d.active_count>64 and d.entry_rank>56)
          or (d.category_code='masters_1000' and d.active_count>32 and d.entry_rank>28))
       then d.qual_start else d.main_start end,d.event_start)::integer start_absolute_day,
    case when d.status='active' then d.event_end else m.last_day end::integer end_absolute_day,
    d.city,d.country_code,d.continent,d.latitude,d.longitude
  from (select b.id,b.status,b.competition_id as id_competition,b.season_number,b.category_code,b.main_start,b.qual_start,b.event_start,b.event_end,b.city,b.country_code,b.continent,b.latitude,b.longitude,b.active_count,b.entry_rank,b.published from doubles_base b) d
  left join lateral (
    select min((d.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer first_day,
           max((d.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer last_day
    from public.tournament_doubles_matches m
    where m.competition_id=d.id_competition and d.id in(m.team1_id,m.team2_id)
      and (m.status in ('completed','in_progress') or (d.status='active' and m.status='scheduled'))
  ) m on true
  where d.status='active' or m.first_day is not null
), combined_tournaments as (
  select u.commitment_type,u.reference_id,min(u.start_absolute_day)::integer start_absolute_day,max(u.end_absolute_day)::integer end_absolute_day,
         u.city,u.country_code,u.continent,u.latitude,u.longitude
  from (select * from tournaments union all select * from doubles_stays) u
  where u.start_absolute_day is not null and u.end_absolute_day is not null
  group by u.commitment_type,u.reference_id,u.city,u.country_code,u.continent,u.latitude,u.longitude
), national as (
  select distinct on(c.source_id)
    'national_team'::text,
    c.source_id::text,
    c.starts_absolute_day,
    c.ends_absolute_day,
    f.host_city,
    f.host_country_code,
    public.country_continent_v1(f.host_country_code),
    f.host_latitude,
    f.host_longitude
  from public.player_calendar_commitments c
  join public.national_team_fixtures f
    on f.window_id=c.source_id
   and exists(
     select 1
     from public.national_team_callups nc
     where nc.fixture_id=f.id
       and nc.player_id=p_player_id
       and nc.status='accepted'
   )
  where c.player_id=p_player_id
    and c.source_type='national_team'
    and c.status in ('committed','completed')
  order by c.source_id,f.tie_start_absolute_day
)
select * from camps
union all
select * from combined_tournaments
union all
select * from national;
$function$
;

-- Additional schema for the private priority candidate; notifications and incident logging are isolated stubs.
ALTER TABLE tournament_matches ADD round_number smallint default 1,ADD match_number smallint default 1,ADD bracket_size smallint default 32,
 ADD started_at timestamptz,ADD completed_at timestamptz,ADD updated_at timestamptz,ADD completion_reason text,ADD schedule_reason text;
ALTER TABLE tournament_doubles_matches ADD started_at timestamptz,ADD completed_at timestamptz,ADD winner_team_id uuid,ADD completion_reason text;
ALTER TABLE tournament_doubles_teams ADD withdrawn_at timestamptz,ADD updated_at timestamptz;
CREATE TABLE tournament_qualifier_slots(competition_id uuid,section_number int,bracket_slot int);
CREATE TABLE tournament_doubles_partner_invitations(competition_id uuid,status text,responded_at timestamptz,updated_at timestamptz,inviter_player_id uuid,invitee_player_id uuid);
CREATE TABLE players(id uuid PRIMARY KEY,owner_user_id uuid);
CREATE TABLE fixture_notices(key text PRIMARY KEY);
CREATE FUNCTION public.emit_notification_v1(uuid,uuid,text,text,text,text,jsonb,text) RETURNS void LANGUAGE sql AS $$INSERT INTO fixture_notices VALUES($8) ON CONFLICT DO NOTHING$$;
CREATE FUNCTION public.raise_system_incident_v1(text,text,text,text,text,jsonb) RETURNS void LANGUAGE sql AS $$INSERT INTO fixture_notices VALUES($5) ON CONFLICT DO NOTHING$$;
CREATE FUNCTION public.travel_leg_quote_v1(text,text,float8,float8,text,text,float8,float8) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('estimated_hours_one_way',case when $5='Rosario' then 16.4 when $5='Impossible' then 80 else 1 end) $$;
