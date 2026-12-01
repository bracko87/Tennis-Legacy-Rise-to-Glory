-- Stage 2 REVIEW ONLY. This is not permission to activate admission.
-- Revalidate exact installed runtime fingerprints before using on a hosted database.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $$ BEGIN
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='prepare_tournament_match_simulation_core_v1' AND md5(p.prosrc)='904a8e58ecf0192650a8aab0378e16ee')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: prepare_tournament_match_simulation_core_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='ensure_safe_singles_start_v1' AND md5(p.prosrc)='61ae20a24a60f41bb714dab37b3b4ed1')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: ensure_safe_singles_start_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='finalize_match_replay_v1' AND md5(p.prosrc)='eb77554206a5449f0685a6a9f37cf52e')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: finalize_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='get_tournament_match_replay_v1' AND md5(p.prosrc)='bd2c84fcf4f4229dcd013766e4c04a65')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: get_tournament_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='start_due_match_replays_v1' AND md5(p.prosrc)='cc315a2d96589a98a2d07e62edef08fc')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: start_due_match_replays_v1'; END IF;
END $$;
DO $stage$ BEGIN
 IF (SELECT count(*) FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND NOT worker_paused AND worker_seen_at IS NULL)<>1 THEN RAISE EXCEPTION 'Ace staging control is not inert'; END IF;
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs) OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection) OR EXISTS(SELECT 1 FROM ace_runtime_private.live_coaching) THEN RAISE EXCEPTION 'Unexpected Ace data'; END IF;
 IF (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='ace_runtime_private' AND c.relkind='r' AND c.relrowsecurity)<>4 THEN RAISE EXCEPTION 'Ace private RLS incomplete'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'ace_live_%')<>5 THEN RAISE EXCEPTION 'Ace RPC inventory mismatch'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'ace_live_%' AND (has_function_privilege('anon',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('service_role',p.oid,'EXECUTE'))) THEN RAISE EXCEPTION 'Staged RPC exposed'; END IF;
 IF has_schema_privilege('anon','ace_runtime_private','USAGE') OR has_schema_privilege('authenticated','ace_runtime_private','USAGE') OR has_schema_privilege('service_role','ace_runtime_private','USAGE') THEN RAISE EXCEPTION 'Staged private schema exposed'; END IF;
 IF EXISTS(SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND tgname LIKE 'ace_%') THEN RAISE EXCEPTION 'Ace routing already attached'; END IF;
END $stage$;
CREATE TRIGGER ace_freeze_clock BEFORE UPDATE OF season ON public.game_clock FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.freeze_on_clock_change();
CREATE TRIGGER ace_sync_physical_clock AFTER UPDATE OF season,is_paused,speed_multiplier ON public.game_clock FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.sync_on_clock_change();
CREATE TRIGGER ace_sync_maintenance_clock AFTER UPDATE OF status ON control_center_private.tennis_season_maintenance_control_v1 FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.sync_on_clock_change();
CREATE TRIGGER ace_sync_boundary_clock AFTER UPDATE OF enabled,source_season,stop_at_total_seconds ON public.season_transition_boundary_guard_v1 FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.sync_on_clock_change();
CREATE TRIGGER ace_guard_legacy_insert BEFORE INSERT ON public.tournament_match_simulations FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.guard_simulation();
CREATE TRIGGER ace_guard_active_match BEFORE UPDATE OR DELETE ON public.tournament_matches FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.guard_match();
CREATE OR REPLACE FUNCTION public.prepare_tournament_match_simulation_core_v1(p_match_id uuid) RETURNS jsonb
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
  if ace_runtime_private.is_selected(p_match_id) then
    return ace_runtime_private.admit(p_match_id);
  end if;
  w:=public.ensure_tournament_match_weather_v1(p_match_id);sim:=public.simulate_tournament_match_v2(p_match_id,null);
  sim:=jsonb_set(sim,'{metadata}',coalesce(sim->'metadata','{}'::jsonb)||jsonb_build_object('weather',w,'engine_scope',jsonb_build_object('tactics',true,'playing_style',true,'weather',true,'injuries',true,'illness',true,'equipment',false,'staff',false)));
  r:=public.register_tournament_match_simulation_v1(p_match_id,sim->>'engine_version',sim->>'engine_seed',(sim->>'winner_id')::uuid,sim->'final_score',sim->'sets',sim->'player1_stats',sim->'player2_stats',sim->'events',(sim->>'replay_duration_seconds')::integer,(sim->>'total_points')::integer,(sim->>'total_games')::integer,sim->'metadata');
  return r||jsonb_build_object('engine_version',sim->>'engine_version');
end;
$$;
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
GRANT EXECUTE ON FUNCTION public.ace_live_claim_v1(),public.ace_live_commit_v1(uuid,uuid,integer,text,jsonb,jsonb),public.ace_live_settle_v1(uuid,uuid,integer,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.ace_live_get_v1(uuid),public.ace_live_coach_v1(uuid,uuid,integer,jsonb) TO authenticated;
COMMIT;
