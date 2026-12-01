CREATE FUNCTION public.prepare_tournament_match_simulation_core_v1(p_match_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  sim jsonb; existing public.tournament_match_simulations%rowtype; r jsonb; w jsonb; m public.tournament_matches%rowtype;
  v_day integer; p1_block boolean; p2_block boolean; v_winner uuid; v_r1 integer; v_r2 integer;
  v_owner uuid; v_blocked uuid;
begin
  select * into existing from public.tournament_match_simulations where match_id=p_match_id;
  if existing.match_id is not null then return jsonb_build_object('status',existing.simulation_status,'match_id',p_match_id,'already_exists',true); end if;
  select * into m from public.tournament_matches where id=p_match_id for update;
  if m.id is null then raise exception 'Match not found.'; end if;
  if not public.tournament_match_feeders_ready_v1(p_match_id) then
    return jsonb_build_object('status','awaiting_feeders','match_id',p_match_id);
  end if;
  if m.status<>'scheduled' or m.player1_id is null or m.player2_id is null then raise exception 'Scheduled match with two players required.'; end if;
  v_day:=public.tournament_match_absolute_day_v2(p_match_id);
  p1_block:=public.player_tournament_blocked_by_health_v1(m.player1_id,v_day);
  p2_block:=public.player_tournament_blocked_by_health_v1(m.player2_id,v_day);
  if p1_block or p2_block then
    if p1_block and not p2_block then v_winner:=m.player2_id;
    elsif p2_block and not p1_block then v_winner:=m.player1_id;
    else
      select coalesce(min(return_day),v_day+999) into v_r1 from (
        select tournament_return_absolute_day as return_day from public.player_injuries where player_id=m.player1_id and status in('active','recovering') and v_day<tournament_return_absolute_day
        union all select tournament_return_absolute_day from public.player_illnesses where player_id=m.player1_id and status in('active','recovering') and v_day<tournament_return_absolute_day
      ) q;
      select coalesce(min(return_day),v_day+999) into v_r2 from (
        select tournament_return_absolute_day as return_day from public.player_injuries where player_id=m.player2_id and status in('active','recovering') and v_day<tournament_return_absolute_day
        union all select tournament_return_absolute_day from public.player_illnesses where player_id=m.player2_id and status in('active','recovering') and v_day<tournament_return_absolute_day
      ) q;
      v_winner:=case when v_r1<=v_r2 then m.player1_id else m.player2_id end;
    end if;
    update public.tournament_matches set status='completed',winner_id=v_winner,started_at=coalesce(started_at,now()),completed_at=now(),actual_duration_minutes=null,completion_reason='health_walkover',updated_at=now() where id=p_match_id;
    for v_blocked in select x.pid from (values (m.player1_id,p1_block),(m.player2_id,p2_block)) x(pid,blocked) where x.blocked loop
      select owner_user_id into v_owner from public.players where id=v_blocked;
      if v_owner is not null then
        perform public.emit_notification_v1(v_owner,v_blocked,'player.health.medical_walkover','Medical walkover',
          'You were medically unavailable for this match, so the opponent advanced by walkover.',
          '/game/injuries',jsonb_build_object('match_id',p_match_id,'completion_reason','health_walkover','match_absolute_day',v_day),
          'health-walkover:'||p_match_id::text||':'||v_blocked::text);
      end if;
    end loop;
    return jsonb_build_object('status','walkover','reason','health_unavailable','match_id',p_match_id,'winner_id',v_winner,'player1_blocked',p1_block,'player2_blocked',p2_block);
  end if;
  w:=public.ensure_tournament_match_weather_v1(p_match_id);sim:=public.simulate_tournament_match_v2(p_match_id,null);
  sim:=jsonb_set(sim,'{metadata}',coalesce(sim->'metadata','{}'::jsonb)||jsonb_build_object('weather',w,'engine_scope',jsonb_build_object('tactics',true,'playing_style',true,'weather',true,'injuries',true,'illness',true,'equipment',false,'staff',false)));
  r:=public.register_tournament_match_simulation_v1(p_match_id,sim->>'engine_version',sim->>'engine_seed',(sim->>'winner_id')::uuid,sim->'final_score',sim->'sets',sim->'player1_stats',sim->'player2_stats',sim->'events',(sim->>'replay_duration_seconds')::integer,(sim->>'total_points')::integer,(sim->>'total_games')::integer,sim->'metadata');
  return r||jsonb_build_object('engine_version',sim->>'engine_version');
end;
$$;
CREATE FUNCTION public.ensure_safe_singles_start_v1(p_match_id uuid, p_game_second bigint) RETURNS jsonb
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
CREATE FUNCTION public.finalize_match_replay_v1(p_match_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.tournament_match_simulations%rowtype;m public.tournament_matches%rowtype;x jsonb;st1 jsonb;st2 jsonb;
begin
  select * into s from public.tournament_match_simulations where match_id=p_match_id for update;
  if s.match_id is null then raise exception 'Simulation not found.';end if;
  if s.simulation_status='completed' then return jsonb_build_object('status','already_completed');end if;
  if s.simulation_status<>'live' or s.live_ends_at is null or now()<s.live_ends_at then return jsonb_build_object('status','not_due');end if;
  select * into m from public.tournament_matches where id=p_match_id for update;
  if m.id is null then raise exception 'Match not found.';end if;
  if m.status not in ('in_progress','scheduled') then raise exception 'Match cannot be finalized from status %.',m.status;end if;
  if not public.tournament_match_feeders_ready_v1(p_match_id) then
    raise exception 'Cannot finalize match % before the preceding round has finalized both actual participants.',p_match_id;
  end if;

  for x in select value from jsonb_array_elements(s.sets_payload) loop
    insert into public.tournament_match_sets(match_id,set_number,player1_games,player2_games,player1_tiebreak_points,player2_tiebreak_points,status)
    values(p_match_id,(x->>'set_number')::smallint,coalesce((x->>'player1_games')::smallint,0),coalesce((x->>'player2_games')::smallint,0),nullif(x->>'player1_tiebreak_points','')::smallint,nullif(x->>'player2_tiebreak_points','')::smallint,'completed')
    on conflict(match_id,set_number) do update set player1_games=excluded.player1_games,player2_games=excluded.player2_games,player1_tiebreak_points=excluded.player1_tiebreak_points,player2_tiebreak_points=excluded.player2_tiebreak_points,status='completed',updated_at=now();
  end loop;

  st1:=s.player1_stats;st2:=s.player2_stats;
  insert into public.tournament_match_player_stats(match_id,player_id,aces,double_faults,first_serves_in,first_serves_total,first_serve_points_won,first_serve_points_played,second_serve_points_won,second_serve_points_played,break_points_won,break_points_total,winners,unforced_errors,total_points_won)
  values(p_match_id,m.player1_id,coalesce((st1->>'aces')::int,0),coalesce((st1->>'double_faults')::int,0),coalesce((st1->>'first_serves_in')::int,0),coalesce((st1->>'first_serves_total')::int,0),coalesce((st1->>'first_serve_points_won')::int,0),coalesce((st1->>'first_serve_points_played')::int,0),coalesce((st1->>'second_serve_points_won')::int,0),coalesce((st1->>'second_serve_points_played')::int,0),coalesce((st1->>'break_points_won')::int,0),coalesce((st1->>'break_points_total')::int,0),coalesce((st1->>'winners')::int,0),coalesce((st1->>'unforced_errors')::int,0),coalesce((st1->>'total_points_won')::int,0))
  on conflict(match_id,player_id) do update set aces=excluded.aces,double_faults=excluded.double_faults,first_serves_in=excluded.first_serves_in,first_serves_total=excluded.first_serves_total,first_serve_points_won=excluded.first_serve_points_won,first_serve_points_played=excluded.first_serve_points_played,second_serve_points_won=excluded.second_serve_points_won,second_serve_points_played=excluded.second_serve_points_played,break_points_won=excluded.break_points_won,break_points_total=excluded.break_points_total,winners=excluded.winners,unforced_errors=excluded.unforced_errors,total_points_won=excluded.total_points_won,updated_at=now();

  insert into public.tournament_match_player_stats(match_id,player_id,aces,double_faults,first_serves_in,first_serves_total,first_serve_points_won,first_serve_points_played,second_serve_points_won,second_serve_points_played,break_points_won,break_points_total,winners,unforced_errors,total_points_won)
  values(p_match_id,m.player2_id,coalesce((st2->>'aces')::int,0),coalesce((st2->>'double_faults')::int,0),coalesce((st2->>'first_serves_in')::int,0),coalesce((st2->>'first_serves_total')::int,0),coalesce((st2->>'first_serve_points_won')::int,0),coalesce((st2->>'first_serve_points_played')::int,0),coalesce((st2->>'second_serve_points_won')::int,0),coalesce((st2->>'second_serve_points_played')::int,0),coalesce((st2->>'break_points_won')::int,0),coalesce((st2->>'break_points_total')::int,0),coalesce((st2->>'winners')::int,0),coalesce((st2->>'unforced_errors')::int,0),coalesce((st2->>'total_points_won')::int,0))
  on conflict(match_id,player_id) do update set aces=excluded.aces,double_faults=excluded.double_faults,first_serves_in=excluded.first_serves_in,first_serves_total=excluded.first_serves_total,first_serve_points_won=excluded.first_serve_points_won,first_serve_points_played=excluded.first_serve_points_played,second_serve_points_won=excluded.second_serve_points_won,second_serve_points_played=excluded.second_serve_points_played,break_points_won=excluded.break_points_won,break_points_total=excluded.break_points_total,winners=excluded.winners,unforced_errors=excluded.unforced_errors,total_points_won=excluded.total_points_won,updated_at=now();

  update public.tournament_match_simulations set simulation_status='completed',finalized_at=now(),updated_at=now() where match_id=p_match_id;
  update public.tournament_matches
  set winner_id=s.final_winner_id,status='completed',
      actual_duration_minutes=public.simulated_tennis_duration_minutes_v1(s.total_games,s.total_points),
      completed_at=now(),updated_at=now()
  where id=p_match_id;
  -- The match result is authoritative; scheduling follow-ups must never
  -- cause a completed tennis result to roll back if rescheduling fails.
  begin
    perform public.reschedule_following_player_matches_v1(p_match_id);
  exception when others then
    begin
      perform public.raise_system_incident_v1(
        'process:tennis-match-scheduling','high',
        'Post-match rescheduling failed',
        sqlerrm,
        'business:post-match-reschedule:'||p_match_id::text,
        jsonb_build_object('match_id',p_match_id,'error_state',sqlstate)
      );
    exception when others then
      raise notice 'Could not report post-match scheduling failure for match %',p_match_id;
    end;
  end;
  return jsonb_build_object('status','completed','match_id',p_match_id,'winner_id',s.final_winner_id);
end;$$;
CREATE FUNCTION public.get_tournament_match_replay_v1(p_match_id uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.tournament_match_simulations%rowtype;m public.tournament_matches%rowtype;p1 text;p2 text;v_elapsed integer:=0;v_events jsonb:='[]'::jsonb;v_complete boolean:=false;v_last jsonb;v_remaining integer:=0;
begin
  if auth.uid() is null then raise exception 'Authentication required.';end if;
  select * into m from public.tournament_matches where id=p_match_id;
  if m.id is null then return jsonb_build_object('status','unavailable');end if;
  select concat_ws(' ',a.first_name,a.last_name),concat_ws(' ',b.first_name,b.last_name) into p1,p2 from public.players a,public.players b where a.id=m.player1_id and b.id=m.player2_id;
  select * into s from public.tournament_match_simulations where match_id=p_match_id;
  if s.match_id is null then return jsonb_build_object('status','unavailable','match_status',m.status,'player1_name',p1,'player2_name',p2);end if;
  if s.simulation_status='live' then
    v_elapsed:=greatest(0,least(s.replay_duration_seconds,floor(extract(epoch from (now()-s.live_started_at)))::integer));
    select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) into v_events from jsonb_array_elements(s.events_payload) with ordinality where coalesce((value->>'offset_seconds')::int,0)<=v_elapsed;
    v_remaining:=greatest(0,s.replay_duration_seconds-v_elapsed);
  elsif s.simulation_status='completed' then
    v_elapsed:=s.replay_duration_seconds;v_events:=s.events_payload;v_complete:=true;
  end if;
  if jsonb_array_length(v_events)>0 then v_last:=v_events->(jsonb_array_length(v_events)-1);end if;
  return jsonb_build_object(
    'status',s.simulation_status,
    'match_status',m.status,
    'controls_locked',not v_complete,
    'historical_replay',v_complete,
    'speed',case when v_complete then null else 1 end,
    'server_now',now(),
    'live_started_at',s.live_started_at,
    'live_ends_at',s.live_ends_at,
    'replay_duration_seconds',s.replay_duration_seconds,
    'elapsed_seconds',v_elapsed,
    'remaining_seconds',v_remaining,
    'player1_id',m.player1_id,'player1_name',p1,
    'player2_id',m.player2_id,'player2_name',p2,
    'events',v_events,
    'last_event',v_last,
    'final_score',case when v_complete then s.final_score else null end,
    'winner_id',case when v_complete then s.final_winner_id else null end,
    'engine_version',case when v_complete then s.engine_version else null end
  );
end;$$;
CREATE FUNCTION public.start_due_match_replays_v1() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r record;v_count integer:=0;v_game bigint;v_gate jsonb;
v_postponed integer:=0;v_blocked integer:=0;
begin
  -- Concurrent match-start ticks must not allow both sides of a clash to start.
  perform pg_advisory_xact_lock(171106,20261117);
  select game_total_seconds into v_game from public.get_game_clock_v1() limit 1;
  for r in
    select sim.match_id,sim.replay_duration_seconds
    from public.tournament_match_simulations sim
    join public.tournament_matches m on m.id=sim.match_id
    join public.tournament_world_competitions wc on wc.id=m.competition_id
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    where sim.simulation_status='prepared' and m.status='scheduled'
      and m.player1_id is not null and m.player2_id is not null
      and public.tournament_match_feeders_ready_v1(m.id)
      and ((((ed.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1))::bigint*86400 + coalesce(m.scheduled_start_minute,600)::bigint*60)<=v_game
    order by m.scheduled_season_week,m.scheduled_day,m.scheduled_start_minute,m.court_number
    for update of sim skip locked
  loop
    v_gate:=public.ensure_safe_singles_start_v1(r.match_id,v_game);
    if v_gate->>'status'<>'ready' then
       if v_gate->>'status'='rescheduled' then v_postponed:=v_postponed+1;
       else v_blocked:=v_blocked+1; end if;
       continue;
    end if;
    update public.tournament_match_simulations
      set simulation_status='live',live_started_at=now(),live_ends_at=now()+make_interval(secs=>r.replay_duration_seconds),updated_at=now()
      where match_id=r.match_id and simulation_status='prepared';
    update public.tournament_matches set status='in_progress',started_at=coalesce(started_at,now()),updated_at=now()
      where id=r.match_id and status='scheduled';
    v_count:=v_count+1;
  end loop;
  return jsonb_build_object('status',case when v_blocked>0 then 'warning' else 'processed' end,
    'started',v_count,'rescheduled',v_postponed,'blocked',v_blocked);
end;$$;
CREATE FUNCTION public.simulated_tennis_duration_minutes_v1(p_total_games integer, p_total_points integer) RETURNS integer
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'public', 'pg_temp'
    AS $$
 SELECT least(420,greatest(60,round(greatest(p_total_games,0)*5.0+
                                      greatest(p_total_points,0)*0.13)::integer))
$$;
CREATE FUNCTION public.validate_match_replay_events_v1(p_events jsonb, p_duration integer) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'public'
    AS $_$
declare v_count integer;v_prev integer;v_off integer;r record;
begin
  if jsonb_typeof(p_events)<>'array' then return false;end if;
  v_count:=jsonb_array_length(p_events);if v_count=0 then return false;end if;
  v_prev:=-1;
  for r in select value,ordinality from jsonb_array_elements(p_events) with ordinality loop
    if not (r.value ? 'offset_seconds') or coalesce(r.value->>'offset_seconds','') !~ '^[0-9]+$' then return false;end if;
    v_off:=(r.value->>'offset_seconds')::integer;
    if v_off<v_prev or v_off>p_duration then return false;end if;
    v_prev:=v_off;
  end loop;
  return true;
end;$_$;
REVOKE ALL ON FUNCTION public.prepare_tournament_match_simulation_core_v1(uuid),public.ensure_safe_singles_start_v1(uuid,bigint),public.finalize_match_replay_v1(uuid),public.start_due_match_replays_v1() FROM PUBLIC,anon,authenticated;
