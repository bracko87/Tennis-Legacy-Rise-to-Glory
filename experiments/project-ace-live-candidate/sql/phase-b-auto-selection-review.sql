-- Phase B1: bounded automatic AI singles selection. Installation is inert.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $gate$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE admission_enabled OR max_active_matches<>25)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 THEN RAISE EXCEPTION 'Phase B requires a drained disabled 25-slot runtime'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control ADD COLUMN auto_remaining integer NOT NULL DEFAULT 0 CHECK(auto_remaining BETWEEN 0 AND 25);
ALTER TABLE ace_runtime_private.live_selection ADD COLUMN auto_selected boolean NOT NULL DEFAULT false;
-- Eligibility is rechecked at routing time; manual selection semantics are unchanged.
CREATE FUNCTION ace_runtime_private.auto_eligible(p_match_id uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_matches m
 JOIN public.tournament_world_competitions w ON w.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=w.tournament_edition_id
 JOIN public.game_clock c ON c.id=1 AND c.season=e.season_number
 JOIN public.players p1 ON p1.id=m.player1_id
 JOIN public.players p2 ON p2.id=m.player2_id
 WHERE m.id=p_match_id AND m.status='scheduled' AND m.winner_id IS NULL
 AND m.draw_type IN ('main_draw','qualification') AND m.schedule_reason<>'national_team'
 AND m.scheduled_season_week<51 AND m.scheduled_start_minute IS NOT NULL AND m.court_number IS NOT NULL
 AND p1.id<>p2.id AND p1.player_type='ai' AND p2.player_type='ai'
 AND p1.owner_user_id IS NULL AND p2.owner_user_id IS NULL AND p1.world=w.world AND p2.world=w.world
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
CREATE OR REPLACE FUNCTION ace_runtime_private.is_selected(p_match_id uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s CROSS JOIN ace_runtime_private.live_control c JOIN public.tournament_matches m ON m.id=s.match_id WHERE s.match_id=p_match_id AND c.admission_enabled AND m.scheduled_season_week<51
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() clk WHERE mod(clk.game_total_seconds,31622400::bigint)<359::bigint*86400)
 AND NOT EXISTS(SELECT 1 FROM public.players p LEFT JOIN auth.users u ON u.id=p.owner_user_id WHERE p.id IN (m.player1_id,m.player2_id) AND p.player_type='human' AND u.is_anonymous IS DISTINCT FROM false)
 AND (NOT s.auto_selected OR ace_runtime_private.auto_eligible(m.id)))
$$;
-- Invoked by an operator-only scheduled job. No schedule edits, no direct admission.
-- Budget is a lifetime selection count for the pilot, not a replenishing quota.
CREATE FUNCTION ace_runtime_private.auto_select_tick() RETURNS jsonb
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
 IF c.auto_remaining=0 THEN RETURN jsonb_build_object('status','budget_exhausted','selected',0,'removed',removed); END IF;
 SELECT * INTO clk FROM public.get_game_clock_v1() LIMIT 1;
 IF clk.game_total_seconds IS NULL OR clk.speed_multiplier IS NULL OR clk.speed_multiplier<=0 OR mod(clk.game_total_seconds,31622400::bigint)>=359::bigint*86400 THEN
  RETURN jsonb_build_object('status','clock_unavailable','selected',0);
 END IF;
 remaining:=least(c.auto_remaining,greatest(0,c.max_active_matches-(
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
 UPDATE ace_runtime_private.live_control SET auto_remaining=auto_remaining-chosen WHERE id;
 RETURN jsonb_build_object('status','ok','selected',chosen,'removed',removed,'remaining',c.auto_remaining-chosen);
END;$$;
REVOKE ALL ON FUNCTION ace_runtime_private.auto_eligible(uuid),ace_runtime_private.auto_select_tick() FROM PUBLIC,anon,authenticated,service_role;
DO $verify$ BEGIN
 IF (SELECT auto_remaining FROM ace_runtime_private.live_control WHERE id)<>0
 OR has_function_privilege('authenticated','ace_runtime_private.auto_select_tick()','EXECUTE')
 OR has_function_privilege('service_role','ace_runtime_private.auto_select_tick()','EXECUTE')
 THEN RAISE EXCEPTION 'Auto-selection installation invariant failed'; END IF;
END $verify$;
COMMIT;
