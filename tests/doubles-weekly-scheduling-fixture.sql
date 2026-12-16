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
