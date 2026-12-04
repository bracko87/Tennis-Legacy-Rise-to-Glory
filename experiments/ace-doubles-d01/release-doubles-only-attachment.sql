-- Doubles-only attachment. No changes to Ace admission, scoring, coaching or worker.
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
SELECT pg_advisory_xact_lock(171106,20261117);
DO $guard$
DECLARE x record;
BEGIN
 PERFORM 1 FROM ace_runtime_private.live_control WHERE id FOR UPDATE NOWAIT;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing singles control'; END IF;
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete') OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets WHERE expires_at>clock_timestamp())
 OR EXISTS(SELECT 1 FROM public.tournament_matches WHERE status='in_progress')
 OR EXISTS(SELECT 1 FROM public.tournament_doubles_matches WHERE status='in_progress')
 OR EXISTS(SELECT 1 FROM public.national_team_fixtures WHERE status IN ('ready','in_progress'))
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.hosted_control WHERE enabled OR running_hash IS NOT NULL OR ticket_hash IS NOT NULL)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.selection)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives)
 THEN RAISE EXCEPTION 'Requires drained singles/doubles and disabled new candidate'; END IF;
 FOR x IN SELECT * FROM (VALUES
 ('public.process_due_doubles_matches_v1()','70832d5983126351bba94723f51bdf98'),
 ('public.ensure_safe_singles_start_v1(uuid,bigint)','921a49f6969c1609994735c7cd057989'),
 ('public.cancel_national_dead_rubbers_v1(uuid)','f603958f7d32aae2ddfe0a290b18dd81'),
 ('public.finalize_national_fixture_result_v1(uuid)','75d15efe567630446df992520d133164'),
 ('ace_runtime_private.is_selected(uuid)','8952cdaabb3bc97dfa33e096145d70a3'),
 ('ace_runtime_private.admit(uuid)','e5d31d987abcde9ecbb17de51feac69d'),
 ('ace_runtime_private.resolve_snapshot(uuid)','8888eeafcbc7bffdc642750170c45d66'),
 ('public.ace_live_coach_v1(uuid,uuid,integer,jsonb)','732e74cfe8f57a91436c4f411ca7c98b'),
 ('public.prepare_tournament_match_simulation_core_v1(uuid)','b3baf5962efd0ac7293724510c7371d5'),
 ('ace_runtime_private.auto_eligible(uuid)','af27995b450261af5791516eeb14ee5f'),
 ('ace_runtime_private.auto_select_tick()','8684929c3169069f16947956f48def73'),
 ('ace_runtime_private.enqueue_hosted_tick(boolean)','7ea5ed8c4fa360a532e745484fc3c751')
 ) v(signature,hash) LOOP
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(x.signature)) IS DISTINCT FROM x.hash THEN RAISE EXCEPTION 'Function drift: %',x.signature; END IF;
 END LOOP;
END $guard$;
CREATE TEMP TABLE doubles_cutover_preserved ON COMMIT DROP AS SELECT (SELECT to_jsonb(c) FROM ace_runtime_private.live_control c WHERE id) singles_control,(SELECT count(*) FROM ace_runtime_private.live_jobs) singles_jobs;

-- scheduler-attachment-review.sql 3cb2348677e45e275042776b63edcd484dee1921
-- REVIEW ONLY: not executed in CI; requires full scheduler acceptance.
-- Revalidate player/court availability at the instant doubles would start.
-- Completed singles duration and prepared live replay occupy the court until
-- their actual scheduled finish. Infeasible doubles are rebooked, not simulated.
CREATE OR REPLACE FUNCTION public.process_due_doubles_matches_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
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
 v_main_first_week integer;
 v_main_last_week integer;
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
   SELECT dm.id,dm.competition_id,dm.scheduled_season_week,dm.scheduled_day,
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
   -- Preserve the deployed main-draw week correction before the routing decision.
   SELECT min(sl.season_week),max(sl.season_week) INTO v_main_first_week,v_main_last_week
   FROM public.tournament_world_competitions wc
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
   WHERE wc.id=m.competition_id AND sl.phase='main_draw';
   IF v_main_first_week IS NOT NULL AND m.scheduled_season_week NOT BETWEEN v_main_first_week AND v_main_last_week THEN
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
     IF public.player_match_slot_conflict_v1(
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
$function$;

-- This is a background game engine, never a player RPC endpoint.
REVOKE EXECUTE ON FUNCTION public.process_due_doubles_matches_v1()
 FROM PUBLIC,anon,authenticated;


-- singles-cross-conflict-attachment-review.sql 08c3ee88008cb1f23cb75139575c4c8269b71174
-- REVIEW ONLY: not installed; verify latest deployed function before use.
CREATE OR REPLACE FUNCTION public.ensure_safe_singles_start_v1(p_match_id uuid, p_game_second bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE
 target record;
 rule public.tournament_match_scheduling_rules%rowtype;
 v_phase_first_week integer;
 v_phase_last_week integer;
 v_phase_first_day integer;
 v_phase_last_day integer;
 v_original_day integer;
 v_original_abs bigint;
 v_day integer;
 v_first_candidate integer;
 v_start integer;
 v_abs bigint;
 v_game_abs_min bigint:=greatest(0,p_game_second/60);
 v_clock_speed numeric:=1;
 v_court integer;
 v_court_offset integer;
 v_max_courts integer;
 v_pref_court integer;
 v_duration integer;
 v_blocked boolean;
 v_conflict_count integer:=0;
 v_moved_count integer:=0;
BEGIN
 SELECT m.*,ed.season_number,ts.category_code
 INTO target
 FROM public.tournament_matches m
 JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE m.id=p_match_id
 FOR UPDATE OF m;

 IF target.id IS NULL OR target.status<>'scheduled'
    OR target.player1_id IS NULL OR target.player2_id IS NULL THEN
   RETURN jsonb_build_object('status','not_eligible');
 END IF;

 IF ace_doubles_review_private.singles_conflict_v1(p_match_id,p_game_second) THEN
   RETURN jsonb_build_object('status','blocked','reason','active_or_recovering_doubles');
 END IF;

 IF ace_runtime_private.conflict(p_match_id) THEN
   RETURN jsonb_build_object('status','blocked','reason','active_ace_conflict');
 END IF;

 SELECT r.* INTO rule FROM public.tournament_match_scheduling_rules r
 WHERE r.category_code=target.category_code;
 SELECT coalesce(speed_multiplier,1) INTO v_clock_speed FROM public.game_clock WHERE id=1;
 v_clock_speed:=greatest(0.001,coalesce(v_clock_speed,1));
 v_max_courts:=greatest(1,coalesce(rule.court_count,1));
 v_pref_court:=greatest(1,least(v_max_courts,coalesce(target.court_number,1)));

 SELECT min(sl.season_week),max(sl.season_week)
 INTO v_phase_first_week,v_phase_last_week
 FROM public.tournament_world_competitions wc
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
 WHERE wc.id=target.competition_id AND sl.phase=target.draw_type;

 v_phase_first_week:=coalesce(v_phase_first_week,target.scheduled_season_week);
 v_phase_last_week:=coalesce(v_phase_last_week,target.scheduled_season_week);
 v_phase_first_day:=(target.season_number-1)*366+2+(v_phase_first_week-1)*7;
 v_phase_last_day:=(target.season_number-1)*366+2+(v_phase_last_week-1)*7+6;
 v_original_day:=(target.season_number-1)*366+2+(target.scheduled_season_week-1)*7+(target.scheduled_day-1);
 v_original_abs:=v_original_day::bigint*1440+coalesce(target.scheduled_start_minute,600);

 SELECT coalesce(public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points),
                 target.estimated_duration_minutes,150) INTO v_duration
 FROM public.tournament_match_simulations sim WHERE sim.match_id=target.id;
 v_duration:=coalesce(v_duration,target.estimated_duration_minutes,150);

 -- Keep the scheduled match in its qualification/main phase; existing historic
 -- results and live matches are never touched.
 FOR v_day IN greatest(v_original_day,v_phase_first_day)..v_phase_last_day LOOP
   v_first_candidate:=case when v_day=v_original_day then
                          greatest(600,coalesce(target.scheduled_start_minute,600))
                          else 600 end;

   FOR v_start IN SELECT generate_series(v_first_candidate,1290,30) LOOP
      v_abs:=v_day::bigint*1440+v_start;
      IF v_abs<>v_original_abs AND v_abs<=v_game_abs_min+10 THEN CONTINUE; END IF;

      FOR v_court_offset IN 0..v_max_courts-1 LOOP
        v_court:=((v_pref_court-1+v_court_offset)%v_max_courts)+1;
        SELECT EXISTS (
          SELECT 1
          FROM public.tournament_matches x
          JOIN public.tournament_world_competitions wc2 ON wc2.id=x.competition_id
          JOIN public.tournament_editions ed2 ON ed2.id=wc2.tournament_edition_id
          LEFT JOIN public.tournament_match_simulations sx ON sx.match_id=x.id
          CROSS JOIN LATERAL (
             SELECT ((ed2.season_number-1)*366+2+(x.scheduled_season_week-1)*7+(x.scheduled_day-1))::bigint AS day_abs
          ) day_pos
          CROSS JOIN LATERAL (
             SELECT day_pos.day_abs*1440+coalesce(x.scheduled_start_minute,600) AS start_abs,
               coalesce(x.actual_duration_minutes,
                        CASE WHEN sx.match_id IS NOT NULL
                          THEN public.simulated_tennis_duration_minutes_v1(sx.total_games,sx.total_points) END,
                        x.estimated_duration_minutes,150)::integer AS minutes_long
          ) occupancy
          CROSS JOIN LATERAL (
             SELECT greatest(occupancy.start_abs+occupancy.minutes_long,
               CASE WHEN x.status='in_progress' AND sx.live_ends_at>now()
                 THEN v_game_abs_min+ceil(extract(epoch from(sx.live_ends_at-now()))*v_clock_speed/60)::bigint
                 ELSE occupancy.start_abs END) AS projected_end_abs
          ) occupied_until
          WHERE x.id<>target.id AND x.status IN ('scheduled','in_progress','completed')
            AND x.scheduled_start_minute IS NOT NULL
            AND x.player1_id IS NOT NULL AND x.player2_id IS NOT NULL
            AND occupancy.start_abs<=v_abs
            AND (occupancy.start_abs<v_abs OR x.status IN ('in_progress','completed') OR x.id<target.id)
            AND (
              (x.competition_id=target.competition_id
               AND x.court_number=v_court
               AND v_abs<occupied_until.projected_end_abs+15)
              OR
              (
               ((x.player1_id IS NOT NULL AND x.player1_id IN (target.player1_id,target.player2_id))
                 OR (x.player2_id IS NOT NULL AND x.player2_id IN (target.player1_id,target.player2_id)))
               AND
               ( (x.competition_id<>target.competition_id AND day_pos.day_abs=v_day)
                 OR v_abs<occupied_until.projected_end_abs+60
               )
              )
            )
        ) INTO v_blocked;

        IF NOT v_blocked THEN
          IF v_abs=v_original_abs AND v_court=v_pref_court THEN
            RETURN jsonb_build_object('status','ready','duration_minutes',v_duration);
          END IF;
          UPDATE public.tournament_matches
          SET scheduled_season_week=(1+((v_day-((target.season_number-1)*366+2))/7))::integer,
              scheduled_day=(((v_day-((target.season_number-1)*366+2))%7)+1)::smallint,
              scheduled_start_minute=v_start::smallint,
              court_number=v_court::smallint,
              updated_at=now()
          WHERE id=target.id AND status='scheduled';
          RETURN jsonb_build_object('status','rescheduled','old_day',v_original_day,
                 'new_day',v_day,'old_minute',target.scheduled_start_minute,
                 'new_minute',v_start,'court',v_court,'duration_minutes',v_duration);
        END IF;
        v_conflict_count:=v_conflict_count+1;
      END LOOP;
   END LOOP;
 END LOOP;

 -- Fail closed. Do not start an impossible or overlapping match.
 PERFORM public.raise_system_incident_v1(
   'process:tennis-match-scheduling','high',
   'No safe match slot before tournament phase ends',
   format('Match %s cannot be fitted in the configured phase without player/court conflict.',target.id),
   'business:tennis-match-slot:'||target.id::text,
   jsonb_build_object('competition_id',target.competition_id,'match_id',target.id,
      'phase',target.draw_type,'original_week',target.scheduled_season_week,
      'phase_first_week',v_phase_first_week,'phase_last_week',v_phase_last_week,
      'conflicts_examined',v_conflict_count)
 );
 RETURN jsonb_build_object('status','blocked','reason','no_safe_slot_in_phase');
END;
$$;


-- national-dead-rubber-hardening-review.sql 0ac1405ae01b356c40c7f033cc96d39ebe32c072
-- Isolated release review, not a production migration.
-- Exact repository national finalizer/cancellation source, with targeted concurrency guards.
create or replace function public.finalize_national_fixture_result_v1(
  p_fixture_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  w public.national_team_windows%rowtype;
  v_home integer;
  v_away integer;
  v_played integer;
  v_winner uuid;
  v_day integer:=public.national_team_current_abs_day_v1();
begin
  select * into f from public.national_team_fixtures where id=p_fixture_id for update;
  if not found or f.completed_game_day is not null then return; end if;

  select
    count(*) filter(where winner_association_id=f.home_association_id),
    count(*) filter(where winner_association_id=f.away_association_id),
    count(*) filter(where status in ('completed','walkover','cancelled_dead_rubber'))
  into v_home,v_away,v_played
  from public.national_team_fixture_match_slots
  where fixture_id=f.id;

  if v_home<3 and v_away<3 and v_played<5 then return; end if;
  -- Never close a tie while another rubber still needs to finish or be cancelled.
  if exists(select 1 from public.national_team_fixture_match_slots
    where fixture_id=f.id and status in ('pending','scheduled')) then return; end if;

  if v_home=v_away then return; end if;
  v_winner:=case when v_home>v_away then f.home_association_id else f.away_association_id end;

  update public.national_team_fixtures
  set status='completed',
      home_match_wins=v_home,
      away_match_wins=v_away,
      winner_association_id=v_winner,
      completion_reason=coalesce(completion_reason,'played'),
      completed_game_day=v_day,
      updated_at=now()
  where id=f.id;

  if f.division_id is not null then
    select * into w from public.national_team_windows where id=f.window_id;

    insert into public.national_team_division_standings(
      division_id,season_number,association_id,
      ties_played,ties_won,ties_lost,matches_won,matches_lost,standings_points
    )
    values(
      f.division_id,w.season_number,f.home_association_id,
      1,case when v_winner=f.home_association_id then 1 else 0 end,
      case when v_winner=f.away_association_id then 1 else 0 end,
      v_home,v_away,case when v_winner=f.home_association_id then 2 else 0 end
    )
    on conflict(division_id,season_number,association_id) do update
    set ties_played=public.national_team_division_standings.ties_played+1,
        ties_won=public.national_team_division_standings.ties_won+excluded.ties_won,
        ties_lost=public.national_team_division_standings.ties_lost+excluded.ties_lost,
        matches_won=public.national_team_division_standings.matches_won+excluded.matches_won,
        matches_lost=public.national_team_division_standings.matches_lost+excluded.matches_lost,
        standings_points=public.national_team_division_standings.standings_points+excluded.standings_points,
        updated_at=now();

    insert into public.national_team_division_standings(
      division_id,season_number,association_id,
      ties_played,ties_won,ties_lost,matches_won,matches_lost,standings_points
    )
    values(
      f.division_id,w.season_number,f.away_association_id,
      1,case when v_winner=f.away_association_id then 1 else 0 end,
      case when v_winner=f.home_association_id then 1 else 0 end,
      v_away,v_home,case when v_winner=f.away_association_id then 2 else 0 end
    )
    on conflict(division_id,season_number,association_id) do update
    set ties_played=public.national_team_division_standings.ties_played+1,
        ties_won=public.national_team_division_standings.ties_won+excluded.ties_won,
        ties_lost=public.national_team_division_standings.ties_lost+excluded.ties_lost,
        matches_won=public.national_team_division_standings.matches_won+excluded.matches_won,
        matches_lost=public.national_team_division_standings.matches_lost+excluded.matches_lost,
        standings_points=public.national_team_division_standings.standings_points+excluded.standings_points,
        updated_at=now();
  end if;

  perform public.national_team_record_event_v1(
    f.home_association_id,
    'national_fixture_completed',
    jsonb_build_object(
      'fixture_id',f.id,
      'opponent_association_id',f.away_association_id,
      'home_match_wins',v_home,
      'away_match_wins',v_away,
      'winner_association_id',v_winner
    ),
    (select season_number from public.national_team_windows where id=f.window_id)
  );

  perform public.national_team_record_event_v1(
    f.away_association_id,
    'national_fixture_completed',
    jsonb_build_object(
      'fixture_id',f.id,
      'opponent_association_id',f.home_association_id,
      'home_match_wins',v_home,
      'away_match_wins',v_away,
      'winner_association_id',v_winner
    ),
    (select season_number from public.national_team_windows where id=f.window_id)
  );
end;
$$;

create or replace function public.cancel_national_dead_rubbers_v1(
  p_fixture_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  fmt public.national_team_fixture_formats%rowtype;
  v_home integer;
  v_away integer;
  s record;
  v_count integer:=0;
  v_engine_status text;
begin
  select * into f from public.national_team_fixtures where id=p_fixture_id for update;
  if not found or f.status not in ('ready','in_progress') then return 0; end if;
  select * into fmt from public.national_team_fixture_formats where code=f.format_code;

  select
    count(*) filter(where winner_association_id=f.home_association_id),
    count(*) filter(where winner_association_id=f.away_association_id)
  into v_home,v_away
  from public.national_team_fixture_match_slots
  where fixture_id=f.id and status in ('completed','walkover');

  if fmt.code is null or greatest(v_home,v_away)<fmt.matches_to_win or not fmt.allow_dead_rubber_cancel then
    return 0;
  end if;

  for s in
    select *
    from public.national_team_fixture_match_slots
    where fixture_id=f.id and status='scheduled'
    order by slot_order
    for update skip locked
  loop
    -- Completion takes the engine row first. Never wait for another engine
    -- row while holding its fixture/slot lock; reconciliation can retry.
    if s.discipline='singles' and s.engine_match_id is not null and s.engine_doubles_match_id is null then
      select status into v_engine_status from public.tournament_matches
        where id=s.engine_match_id for update skip locked;
      if not found or v_engine_status is distinct from 'scheduled' then continue; end if;
      update public.tournament_matches
      set status='cancelled', completed_at=now(), updated_at=now()
      where id=s.engine_match_id and status='scheduled';
      if not found then continue; end if;
    elsif s.discipline='doubles' and s.engine_doubles_match_id is not null and s.engine_match_id is null then
      select status into v_engine_status from public.tournament_doubles_matches
        where id=s.engine_doubles_match_id for update skip locked;
      if not found or v_engine_status is distinct from 'scheduled' then continue; end if;
      update public.tournament_doubles_matches
      set status='cancelled',completion_reason='national_dead_rubber',completed_at=now(),updated_at=now()
      where id=s.engine_doubles_match_id and status='scheduled';
      if not found then continue; end if;
    else
      -- Inconsistent or missing engine mapping: do not invent a cancellation.
      continue;
    end if;
    update public.national_team_fixture_match_slots
    set status='cancelled_dead_rubber',updated_at=now()
    where id=s.id and status='scheduled';
    if not found then raise exception 'National slot changed during cancellation'; end if;

    v_count:=v_count+1;
  end loop;

  perform public.finalize_national_fixture_result_v1(f.id);
  return v_count;
end;
$$;

-- Explicit service-only retry for a fixture whose scheduled engine row was busy.
-- No automatic scheduling is installed by this review.
CREATE FUNCTION public.ace_reconcile_national_fixture_candidate_v1(p_fixture_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 RETURN public.cancel_national_dead_rubbers_v1(p_fixture_id);
END $$;
REVOKE ALL ON FUNCTION public.ace_reconcile_national_fixture_candidate_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_reconcile_national_fixture_candidate_v1(uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.cancel_national_dead_rubbers_v1(uuid), public.finalize_national_fixture_result_v1(uuid) FROM PUBLIC,anon,authenticated;


DO $verify$ BEGIN
 IF (SELECT singles_control FROM doubles_cutover_preserved) IS DISTINCT FROM (SELECT to_jsonb(c) FROM ace_runtime_private.live_control c WHERE id)
 OR (SELECT singles_jobs FROM doubles_cutover_preserved) IS DISTINCT FROM (SELECT count(*) FROM ace_runtime_private.live_jobs)
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='ace_runtime_private.is_selected(uuid)'::regprocedure)) IS DISTINCT FROM '8952cdaabb3bc97dfa33e096145d70a3'
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='ace_runtime_private.admit(uuid)'::regprocedure)) IS DISTINCT FROM 'e5d31d987abcde9ecbb17de51feac69d'
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='ace_runtime_private.resolve_snapshot(uuid)'::regprocedure)) IS DISTINCT FROM '8888eeafcbc7bffdc642750170c45d66'
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='public.ace_live_coach_v1(uuid,uuid,integer,jsonb)'::regprocedure)) IS DISTINCT FROM '732e74cfe8f57a91436c4f411ca7c98b'
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='public.prepare_tournament_match_simulation_core_v1(uuid)'::regprocedure)) IS DISTINCT FROM 'b3baf5962efd0ac7293724510c7371d5'
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled)
 OR has_function_privilege('authenticated','public.ace_reconcile_national_fixture_candidate_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Cutover state changed unexpectedly'; END IF;
END $verify$;
