-- Candidate: direct-entry doubles; earlier round scheduling; bounded travel-safe extension.
-- Existing published draws and actual qualification fixtures are preserved.
-- Weekly doubles scheduling. All dates use the existing absolute-game-day calendar.
-- Pure policy helper: a single-week draw starts on day one; a two-week draw targets
-- week two, permitting the preceding weekend only as a first-round contingency.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.weekly_doubles_window_v2(p_start integer,p_end integer)
RETURNS TABLE(preferred_start integer,earliest_start integer,normal_end integer)
LANGUAGE sql IMMUTABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT CASE WHEN p_end-p_start>=13 THEN p_end-6 ELSE p_start END,
        CASE WHEN p_end-p_start>=13 THEN p_end-8 ELSE p_start END,
        p_end
 WHERE p_start IS NOT NULL AND p_end>=p_start;
$$;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.doubles_round_offset_v2(p_bracket integer,p_round integer)
RETURNS integer LANGUAGE sql IMMUTABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT CASE WHEN p_round<=1 THEN 0
 ELSE floor(5.0*(p_round-1)/greatest(1,ceil(log(2::numeric,greatest(p_bracket,2)::numeric))::integer-1))::integer END;
$$;
-- Use the scheduled day or actual engine settlement day, whichever is later.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.doubles_feeder_day_v2(p_match_id uuid)
RETURNS integer LANGUAGE sql STABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT max(greatest((e.season_number-1)*366+2+(f.scheduled_season_week-1)*7+f.scheduled_day-1,
                      coalesce((a.settled_game_second/86400)::integer,0)))
 FROM public.tournament_doubles_matches m
 JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_doubles_matches f ON f.competition_id=m.competition_id
   AND f.round_number=m.round_number-1 AND f.match_number IN (m.match_number*2-1,m.match_number*2)
 LEFT JOIN ace_doubles_review_private.archives a ON a.match_id=f.id AND a.settled
 WHERE m.id=p_match_id AND m.round_number BETWEEN 2 AND 6
   AND f.status IN ('completed','walkover');
$$;
-- Conservative extension: reserve the adjacent travel days, and never overlap an
-- accepted event/training/national commitment. Leave unresolved collisions visible.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.doubles_extension_safe_v2(p_player uuid,p_competition uuid,p_day integer)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT NOT EXISTS(SELECT 1 FROM public.player_commitment_locations_v1(p_player) l
      WHERE l.reference_id<>p_competition::text AND l.start_absolute_day<=p_day+1 AND l.end_absolute_day>=p_day-1)
   AND NOT EXISTS(SELECT 1 FROM public.player_calendar_commitments c WHERE c.player_id=p_player
      AND c.status='committed' AND c.competition_id IS DISTINCT FROM p_competition
      AND c.starts_absolute_day<=p_day+1 AND c.ends_absolute_day>=p_day-1);
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.weekly_doubles_window_v2(integer,integer),
 ace_doubles_review_private.doubles_round_offset_v2(integer,integer),
 ace_doubles_review_private.doubles_feeder_day_v2(uuid),
 ace_doubles_review_private.doubles_extension_safe_v2(uuid,uuid,integer) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION ace_doubles_review_private.qualifier_places_v1(p_competition_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM public.tournament_doubles_matches m WHERE m.competition_id=wc.id AND m.round_number IN (101,102)) AND EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id AND s.phase='qualification')
 AND EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id AND s.phase='main_draw')
 THEN CASE WHEN ts.category_code='grand_slam_2000' AND ds.draw_size=64 THEN 8
 WHEN ts.category_code='masters_1000' AND ds.draw_size=32 THEN 4 ELSE 0 END ELSE 0 END
 FROM public.tournament_world_competitions wc JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=e.tournament_series_id JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id AND ds.is_enabled
 WHERE wc.id=p_competition_id;
$function$
;
CREATE OR REPLACE FUNCTION public.schedule_doubles_match_v1(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  m public.tournament_doubles_matches%rowtype;
  v_season integer;v_category text;v_start_abs integer;v_end_abs integer;v_preferred_abs integer;v_abs integer;
  v_earliest_abs integer;v_search_end integer;v_floor integer;v_feeder_day integer;v_event_start integer;v_event_end integer;
  v_week integer;v_day integer;v_base integer;v_duration integer;v_recovery integer;v_courts integer;
  v_slots smallint[];v_slot integer;v_court integer;v_player uuid;v_players uuid[];v_conflict boolean;v_surface text;
  v_game_minute bigint:=public.current_game_second_v1()/60;
  t1 public.tournament_doubles_teams%rowtype;t2 public.tournament_doubles_teams%rowtype;
begin
  PERFORM pg_advisory_xact_lock(171106,20261117);
  select * into m from public.tournament_doubles_matches where id=p_match_id for update;
  if m.id is null then return jsonb_build_object('status','missing'); end if;
  if m.status<>'scheduled' or m.team1_id is null or m.team2_id is null then return jsonb_build_object('status','not_ready'); end if;
  select * into t1 from public.tournament_doubles_teams where id=m.team1_id;
  select * into t2 from public.tournament_doubles_teams where id=m.team2_id;
  v_players:=array[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id];
  select e.season_number,ts.category_code,ts.surface,
   w.start_absolute_day,w.end_absolute_day,
         ds.estimated_match_duration_minutes,ds.minimum_recovery_minutes,sr.court_count,
         sr.regular_slot_minutes||sr.late_slot_minutes
  into v_season,v_category,v_surface,v_event_start,v_event_end,v_duration,v_recovery,v_courts,v_slots
  from public.tournament_world_competitions wc
  join public.tournament_editions e on e.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=e.tournament_series_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ts.id
  join public.tournament_match_scheduling_rules sr on sr.category_code=ts.category_code
  cross join lateral public.get_competition_window_v1(wc.id) w
  where wc.id=m.competition_id;
  if v_event_start is null or v_event_end is null or v_courts is null then return jsonb_build_object('status','no_window'); end if;
  v_base:=(v_season-1)*366+2;
  if m.round_number in (101,102) then
    select start_day,end_day into v_start_abs,v_end_abs from ace_doubles_review_private.qualification_window_v1(m.competition_id);
    if v_start_abs is null or v_end_abs<v_start_abs then return jsonb_build_object('status','no_qualification_window');end if;
    v_preferred_abs:=least(v_end_abs,v_start_abs+m.round_number-101);
    v_floor:=v_preferred_abs;v_search_end:=v_end_abs;
  else
    select preferred_start,earliest_start,normal_end into v_start_abs,v_earliest_abs,v_end_abs
      from ace_doubles_review_private.weekly_doubles_window_v2(v_event_start,v_event_end);
    v_preferred_abs:=least(v_end_abs,v_start_abs+ace_doubles_review_private.doubles_round_offset_v2(m.bracket_size,m.round_number));
    v_feeder_day:=ace_doubles_review_private.doubles_feeder_day_v2(m.id);
    v_preferred_abs:=greatest(v_preferred_abs,coalesce(v_feeder_day+1,v_preferred_abs));
    v_floor:=case when m.round_number=1 then v_earliest_abs else v_preferred_abs end;
    v_search_end:=least(v_end_abs+2,v_base+52*7-1);
  end if;
  for v_abs in
    select d from generate_series(greatest(v_floor,(v_game_minute/1440)::integer),v_search_end) d
    order by case when d=v_preferred_abs then 0 when d<v_preferred_abs then 1 else 2 end,
             case when d<v_preferred_abs then -d else d end
  loop
    if v_abs>v_end_abs and exists(select 1 from unnest(v_players) p
       where not ace_doubles_review_private.doubles_extension_safe_v2(p,m.competition_id,v_abs)) then continue; end if;
    v_week:=floor((v_abs-v_base)::numeric/7)::integer+1;v_day:=mod(v_abs-v_base,7)+1;
    if v_week<1 or v_day not between 1 and 7 then continue; end if;
    foreach v_slot in array v_slots loop
      -- A newly booked/rescheduled match cannot be set in the past.
      if v_abs::bigint*1440+v_slot<=v_game_minute+10 then continue; end if;
      for v_court in 1..v_courts loop
        if exists(
          select 1 from public.tournament_matches sm
          left join public.tournament_match_simulations sim on sim.match_id=sm.id
          where sm.competition_id=m.competition_id and sm.scheduled_season_week=v_week and sm.scheduled_day=v_day
            and sm.court_number=v_court and sm.scheduled_start_minute is not null and sm.status not in ('cancelled','bye')
            and v_slot < sm.scheduled_start_minute+15+coalesce(sm.actual_duration_minutes,
             case when sim.match_id is not null then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
             sm.estimated_duration_minutes,150)
            and sm.scheduled_start_minute < v_slot+v_duration+15
        ) or exists(
          select 1 from public.tournament_doubles_matches dm
          where dm.competition_id=m.competition_id and dm.id<>m.id and dm.scheduled_season_week=v_week and dm.scheduled_day=v_day
            and dm.court_number=v_court and dm.scheduled_start_minute is not null and dm.status not in ('cancelled','bye')
            and v_slot < dm.scheduled_start_minute+15+coalesce(dm.actual_duration_minutes,dm.estimated_duration_minutes,v_duration)
            and dm.scheduled_start_minute < v_slot+v_duration+15
        ) then continue; end if;
        v_conflict:=false;
        foreach v_player in array v_players loop
          if public.player_match_count_on_game_day_v1(v_player,v_season,v_week,v_day,m.id)>=2
             or public.player_match_slot_conflict_v1(v_player,m.competition_id,v_season,v_week,v_day,v_slot,v_duration,v_recovery,m.id) then
            v_conflict:=true;exit;
          end if;
        end loop;
        if not v_conflict then
          update public.tournament_doubles_matches
          set scheduled_season_week=v_week,scheduled_day=v_day,scheduled_start_minute=v_slot,court_number=v_court,
              estimated_duration_minutes=v_duration,schedule_reason=case when v_abs=v_preferred_abs then 'standard' else 'conflict_rescheduled' end,updated_at=now()
          where id=m.id;
          return jsonb_build_object('status','scheduled','season_week',v_week,'day',v_day,'start_minute',v_slot,'court_number',v_court);
        end if;
      end loop;
    end loop;
  end loop;
  update public.tournament_doubles_matches set scheduled_start_minute=null,court_number=null,schedule_reason='conflict_pending',updated_at=now() where id=m.id;
  return jsonb_build_object('status','no_valid_slot');
end;$function$
;
CREATE OR REPLACE FUNCTION public.process_due_doubles_matches_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 m record;
 v_now bigint;
 v_started integer:=0;
 v_held integer:=0;
 v_rebooked integer:=0;
 v_failed integer:=0;
 v_players uuid[];
 v_player uuid;
 v_conflict boolean;
 v_result jsonb;
 v_recovery integer;
 v_window record; v_feeder_day integer;
 v_q_start integer;v_q_end integer;v_booked_day integer;
BEGIN
 -- Serialize singles and doubles starts in the same database transaction.
 PERFORM pg_advisory_xact_lock(171106,20261117);
 v_now:=public.current_game_second_v1();
 FOR m IN SELECT id FROM public.tournament_doubles_matches
     WHERE status='scheduled' AND scheduled_start_minute IS NULL
       AND team1_id IS NOT NULL AND team2_id IS NOT NULL
     ORDER BY created_at LIMIT 50
 LOOP
   PERFORM public.schedule_doubles_match_v1(m.id);
 END LOOP;

 FOR m IN
   SELECT dm.id,dm.competition_id,dm.round_number,dm.scheduled_season_week,dm.scheduled_day,
          dm.scheduled_start_minute,dm.court_number,
          coalesce(dm.estimated_duration_minutes,105) duration_minutes,
          ed.season_number,
          coalesce(ds.minimum_recovery_minutes,60) recovery_minutes,
          t1.player1_id p1,t1.player2_id p2,t2.player1_id p3,t2.player2_id p4
   FROM public.tournament_doubles_matches dm
   JOIN public.tournament_world_competitions wc ON wc.id=dm.competition_id
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
   JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id
   JOIN public.tournament_doubles_teams t1 ON t1.id=dm.team1_id
   JOIN public.tournament_doubles_teams t2 ON t2.id=dm.team2_id
   WHERE dm.status='scheduled' AND dm.team1_id IS NOT NULL AND dm.team2_id IS NOT NULL
      AND dm.scheduled_start_minute IS NOT NULL
      AND public.doubles_match_game_second_v1(dm.id)<=v_now
   ORDER BY public.doubles_match_game_second_v1(dm.id),dm.id LIMIT 25
 LOOP
   v_players:=array[m.p1,m.p2,m.p3,m.p4];
   v_booked_day:=(m.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1;
   v_q_start:=NULL;v_q_end:=NULL;
   SELECT pol.* INTO v_window FROM public.get_competition_window_v1(m.competition_id) w
     CROSS JOIN LATERAL ace_doubles_review_private.weekly_doubles_window_v2(w.start_absolute_day,w.end_absolute_day) pol;
   v_feeder_day:=ace_doubles_review_private.doubles_feeder_day_v2(m.id);
   IF m.round_number IN (101,102) THEN SELECT start_day,end_day INTO v_q_start,v_q_end FROM ace_doubles_review_private.qualification_window_v1(m.competition_id); END IF;
   IF v_booked_day<>(v_now/86400)::integer
      OR (m.round_number IN (101,102) AND (v_q_start IS NULL OR v_booked_day NOT BETWEEN v_q_start AND v_q_end))
      OR (m.round_number NOT IN (101,102) AND (v_window.earliest_start IS NULL
           OR v_booked_day NOT BETWEEN v_window.earliest_start AND least(v_window.normal_end+2,(m.season_number-1)*366+2+52*7-1)
           OR (v_feeder_day IS NOT NULL AND v_booked_day<=v_feeder_day)
           OR (v_booked_day>v_window.normal_end AND EXISTS(SELECT 1 FROM unnest(v_players) pid
              WHERE NOT ace_doubles_review_private.doubles_extension_safe_v2(pid,m.competition_id,v_booked_day))))) THEN
     UPDATE public.tournament_doubles_matches SET scheduled_start_minute=NULL,court_number=NULL,schedule_reason='conflict_pending',updated_at=now() WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1; ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;
   -- A live singles replay is still a real occupied match, regardless of
   -- how far the game clock advanced while the replay was playing.
   IF EXISTS (
     SELECT 1 FROM public.tournament_matches sm
     WHERE sm.status='in_progress'
       AND (
         sm.player1_id=ANY(v_players) OR sm.player2_id=ANY(v_players)
         OR (sm.competition_id=m.competition_id AND sm.court_number=m.court_number)
       )
   ) THEN
     v_held:=v_held+1;
     CONTINUE;
   END IF;

   v_conflict:=false;
   FOREACH v_player IN ARRAY v_players LOOP
     IF v_player IS NULL THEN CONTINUE; END IF;
     IF public.player_match_count_on_game_day_v1(v_player,m.season_number,m.scheduled_season_week,m.scheduled_day,m.id)>=2 OR public.player_match_slot_conflict_v1(
       v_player,m.competition_id,m.season_number,m.scheduled_season_week,
       m.scheduled_day,m.scheduled_start_minute,m.duration_minutes,
       m.recovery_minutes,m.id
     ) THEN
       v_conflict:=true; EXIT;
     END IF;
   END LOOP;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_matches sm
       LEFT JOIN public.tournament_match_simulations sim ON sim.match_id=sm.id
       WHERE sm.competition_id=m.competition_id
         AND sm.court_number=m.court_number
         AND sm.scheduled_season_week=m.scheduled_season_week
         AND sm.scheduled_day=m.scheduled_day
         AND sm.status IN ('scheduled','in_progress','completed')
         AND sm.player1_id IS NOT NULL AND sm.player2_id IS NOT NULL
         AND sm.scheduled_start_minute IS NOT NULL
         AND sm.scheduled_start_minute<=m.scheduled_start_minute
         AND m.scheduled_start_minute <
             sm.scheduled_start_minute+
             coalesce(sm.actual_duration_minutes,
               case when sim.match_id is not null
                 then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
               sm.estimated_duration_minutes,150)+15
      ) INTO v_conflict;
   END IF;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_doubles_matches dm2
       WHERE dm2.competition_id=m.competition_id AND dm2.id<>m.id
         AND dm2.court_number=m.court_number
         AND dm2.scheduled_season_week=m.scheduled_season_week
         AND dm2.scheduled_day=m.scheduled_day
         AND dm2.status IN ('scheduled','completed')
         AND dm2.scheduled_start_minute IS NOT NULL
         AND (dm2.scheduled_start_minute<m.scheduled_start_minute
              OR (dm2.scheduled_start_minute=m.scheduled_start_minute AND dm2.id<m.id))
         AND m.scheduled_start_minute <
              dm2.scheduled_start_minute+
              coalesce(dm2.actual_duration_minutes,dm2.estimated_duration_minutes,105)+15
      ) INTO v_conflict;
   END IF;

   IF v_conflict THEN
     UPDATE public.tournament_doubles_matches
       SET scheduled_start_minute=NULL,court_number=NULL,
           schedule_reason='conflict_pending',updated_at=now()
       WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1;
     ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;

   v_result:=ace_doubles_review_private.route_due_v1(m.id);
   IF v_result->>'status' IN ('reserved','completed') THEN v_started:=v_started+1;
   ELSE v_held:=v_held+1; END IF;
 END LOOP;
 RETURN jsonb_build_object('processed',v_started,'held_live',v_held,
                           'rescheduled',v_rebooked,'no_safe_slot',v_failed);
END;
$function$
;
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
    case when d.status='active' then greatest(d.event_end,m.last_day) else m.last_day end::integer end_absolute_day,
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
