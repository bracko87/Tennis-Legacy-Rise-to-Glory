-- Phase B3 REVIEW ONLY: bounded human singles pilot, never enable automatically.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $gate$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND auto_remaining=0 AND max_active_matches=25)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 THEN RAISE EXCEPTION 'Human pilot requires a drained disabled automatic runtime with exhausted budget'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control ADD COLUMN auto_human_pilot boolean NOT NULL DEFAULT false;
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
  (NOT ac.auto_human_pilot AND p1.player_type='ai' AND p2.player_type='ai'
    AND p1.owner_user_id IS NULL AND p2.owner_user_id IS NULL)
  OR (ac.auto_human_pilot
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
REVOKE ALL ON FUNCTION ace_runtime_private.auto_eligible(uuid) FROM PUBLIC,anon,authenticated,service_role;
DO $verify$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE auto_human_pilot OR auto_remaining<>0 OR admission_enabled)
 THEN RAISE EXCEPTION 'Human pilot installation must remain inert'; END IF;
END $verify$;
COMMIT;
