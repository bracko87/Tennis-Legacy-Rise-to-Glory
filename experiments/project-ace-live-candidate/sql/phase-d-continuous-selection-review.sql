-- Phase D continuous singles candidate: installation inert, explicit operator opt-in.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
SELECT pg_advisory_xact_lock(171106,20261117);
DO $gate$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND auto_remaining=0 AND max_active_matches=25)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_coaching)
 THEN RAISE EXCEPTION 'Continuous installation requires drained disabled runtime, cap 25 and exhausted finite budget'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control ADD COLUMN auto_continuous boolean NOT NULL DEFAULT false,
 ADD CONSTRAINT ace_continuous_mode_exclusive CHECK(NOT auto_continuous OR (auto_remaining=0 AND NOT auto_human_pilot));
CREATE OR REPLACE FUNCTION ace_runtime_private.auto_eligible(p_match_id uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_matches m
 JOIN public.tournament_world_competitions w ON w.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=w.tournament_edition_id
 JOIN public.game_clock c ON c.id=1 AND c.season=e.season_number
 CROSS JOIN ace_runtime_private.live_control ac
 JOIN public.players p1 ON p1.id=m.player1_id
 JOIN public.players p2 ON p2.id=m.player2_id
 WHERE m.id=p_match_id AND m.status='scheduled' AND m.winner_id IS NULL
 AND m.draw_type IN ('main_draw','qualification') AND m.schedule_reason<>'national_team'
 AND m.scheduled_season_week<51 AND m.scheduled_start_minute IS NOT NULL AND m.court_number IS NOT NULL
 AND ac.id AND p1.id<>p2.id AND p1.world=w.world AND p2.world=w.world
 AND (
  ((NOT ac.auto_human_pilot OR ac.auto_continuous) AND p1.player_type='ai' AND p2.player_type='ai'
    AND p1.owner_user_id IS NULL AND p2.owner_user_id IS NULL)
  OR ((ac.auto_human_pilot OR ac.auto_continuous)
      AND (p1.player_type='human' OR p2.player_type='human')
      AND (p1.owner_user_id IS NULL OR p2.owner_user_id IS NULL OR p1.owner_user_id<>p2.owner_user_id)
      AND NOT EXISTS (
       SELECT 1 FROM public.players pp
       WHERE pp.id IN (p1.id,p2.id) AND NOT (
        (pp.player_type='ai' AND pp.owner_user_id IS NULL)
        OR (pp.player_type='human' AND pp.guest_history_erased_at IS NULL
          AND EXISTS(SELECT 1 FROM auth.users u WHERE u.id=pp.owner_user_id AND u.is_anonymous IS FALSE)
          AND NOT EXISTS(SELECT 1 FROM control_center_private.tennis_guest_trials_v1 g
                         WHERE g.user_id=pp.owner_user_id AND (g.converted_at IS NULL OR g.retired_at IS NOT NULL)))
       )
      )
  )
 )
 AND w.world IN ('ATP','WTA') AND w.status NOT IN ('completed','canceled')
 AND NOT public.is_national_team_engine_competition_v1(w.id)
 AND EXISTS(SELECT 1 FROM public.tournament_draw_publications d WHERE d.competition_id=w.id)
 AND EXISTS(SELECT 1 FROM public.tournament_competition_entry_cycles cy WHERE cy.competition_id=w.id AND cy.field_locked_at IS NOT NULL)
 AND public.tournament_match_feeders_ready_v1(m.id)
 AND NOT public.player_tournament_blocked_by_health_v1(p1.id,public.tournament_match_absolute_day_v2(m.id))
 AND NOT public.player_tournament_blocked_by_health_v1(p2.id,public.tournament_match_absolute_day_v2(m.id))
 AND NOT EXISTS(SELECT 1 FROM public.tournament_match_simulations s WHERE s.match_id=m.id)
 AND NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs j WHERE j.match_id=m.id)
 )
$$;

CREATE OR REPLACE FUNCTION ace_runtime_private.auto_select_tick() RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE c ace_runtime_private.live_control%rowtype; clk record; candidate record; remaining integer; chosen integer:=0; removed integer:=0;
BEGIN
 IF NOT pg_try_advisory_xact_lock(171106,20261117) THEN RETURN jsonb_build_object('status','scheduler_busy','selected',0); END IF;
 SELECT * INTO STRICT c FROM ace_runtime_private.live_control WHERE id FOR UPDATE;
 IF NOT c.admission_enabled OR c.worker_paused OR NOT ace_runtime_private.clock_running() THEN
  RETURN jsonb_build_object('status','disabled_or_paused','selected',0);
 END IF;
 -- Remove only invalid automatic reservations, never active jobs or manual selections.
 DELETE FROM ace_runtime_private.live_selection s WHERE s.auto_selected
 AND NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs j WHERE j.match_id=s.match_id AND j.status IN ('active','settling'))
 AND NOT ace_runtime_private.auto_eligible(s.match_id);
 GET DIAGNOSTICS removed=ROW_COUNT;
 IF NOT c.auto_continuous AND c.auto_remaining=0 THEN RETURN jsonb_build_object('status','budget_exhausted','selected',0,'removed',removed); END IF;
 SELECT * INTO clk FROM public.get_game_clock_v1() LIMIT 1;
 IF clk.game_total_seconds IS NULL OR clk.speed_multiplier IS NULL OR clk.speed_multiplier<=0 OR mod(clk.game_total_seconds,31622400::bigint)>=359::bigint*86400 THEN
  RETURN jsonb_build_object('status','clock_unavailable','selected',0);
 END IF;
 remaining:=least(CASE WHEN c.auto_continuous THEN c.max_active_matches ELSE c.auto_remaining END,greatest(0,c.max_active_matches-(
 SELECT count(*)::int FROM (SELECT match_id FROM ace_runtime_private.live_selection UNION SELECT match_id FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling')) q)));
 IF remaining=0 THEN RETURN jsonb_build_object('status','capacity_reserved','selected',0,'removed',removed); END IF;
 -- Select future matches with at least two real minutes of lead time and within 30 real minutes.
 -- Limit the candidate scan; the standard scheduler remains authoritative for actual start.
 FOR candidate IN
 SELECT m.id,m.player1_id,m.player2_id,m.competition_id,m.court_number
 FROM public.tournament_matches m
 JOIN public.tournament_world_competitions w ON w.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=w.tournament_edition_id
 JOIN public.game_clock g ON g.id=1 AND g.season=e.season_number
 WHERE m.status='scheduled' AND m.scheduled_start_minute IS NOT NULL
 AND m.scheduled_season_week<51
 AND public.tournament_match_absolute_day_v2(m.id)::bigint*86400+m.scheduled_start_minute::bigint*60
 BETWEEN clk.game_total_seconds+ceil(120*clk.speed_multiplier)::bigint AND clk.game_total_seconds+ceil(1800*clk.speed_multiplier)::bigint
 AND NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s WHERE s.match_id=m.id)
 AND ace_runtime_private.auto_eligible(m.id)
 ORDER BY m.scheduled_season_week,m.scheduled_day,m.scheduled_start_minute,m.id
 LIMIT 150 FOR UPDATE OF m SKIP LOCKED
 LOOP
  EXIT WHEN chosen>=remaining;
  IF ace_runtime_private.conflict(candidate.id) OR EXISTS(
   SELECT 1 FROM public.tournament_matches a WHERE a.id<>candidate.id AND
    (a.status='in_progress' OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s WHERE s.match_id=a.id)) AND
    (candidate.player1_id IN(a.player1_id,a.player2_id) OR candidate.player2_id IN(a.player1_id,a.player2_id)
     OR (candidate.competition_id=a.competition_id AND candidate.court_number=a.court_number))
  ) THEN CONTINUE; END IF;
  INSERT INTO ace_runtime_private.live_selection(match_id,auto_selected) VALUES(candidate.id,true) ON CONFLICT DO NOTHING;
  IF FOUND THEN chosen:=chosen+1; END IF;
 END LOOP;
 IF NOT c.auto_continuous THEN
  UPDATE ace_runtime_private.live_control SET auto_remaining=auto_remaining-chosen WHERE id;
 END IF;
 RETURN jsonb_build_object('status','ok','selected',chosen,'removed',removed,'remaining',CASE WHEN c.auto_continuous THEN NULL ELSE c.auto_remaining-chosen END,'continuous',c.auto_continuous);
END;$$;

REVOKE ALL ON FUNCTION ace_runtime_private.auto_eligible(uuid),ace_runtime_private.auto_select_tick() FROM PUBLIC,anon,authenticated,service_role;
DO $verify$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE auto_continuous OR admission_enabled OR auto_remaining<>0)
 OR EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_function_privilege(r,'ace_runtime_private.auto_select_tick()','EXECUTE') OR has_function_privilege(r,'ace_runtime_private.auto_eligible(uuid)','EXECUTE'))
 THEN RAISE EXCEPTION 'Continuous installation must remain inert and operator-only'; END IF;
END $verify$;
COMMIT;
