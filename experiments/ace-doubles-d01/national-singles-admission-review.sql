-- N01 isolated review only. DO NOT apply to production or automatic migrations.
-- Preserve the existing Ace selection, guest, season, clock and capacity gates.
-- Recheck actual deployed is_selected body and trigger/caller locks before attachment.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE FUNCTION ace_runtime_private.national_singles_admission_guard_v1(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce((
 SELECT CASE
 WHEN m.schedule_reason IS DISTINCT FROM 'national_team'
   AND NOT EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
   AND NOT EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)
 THEN true
 ELSE m.status='scheduled' AND m.winner_id IS NULL
 AND m.player1_id IS NOT NULL AND m.player2_id IS NOT NULL AND m.player1_id<>m.player2_id
 AND (SELECT count(*) FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)=1
 AND EXISTS(
 SELECT 1 FROM public.national_team_fixture_match_slots s
 JOIN public.national_team_fixtures f ON f.id=s.fixture_id
 JOIN public.national_team_engine_competitions c ON c.fixture_id=f.id AND c.competition_id=m.competition_id
 JOIN public.national_team_lineups hl ON hl.fixture_id=f.id AND hl.association_id=f.home_association_id
 JOIN public.national_team_lineups al ON al.fixture_id=f.id AND al.association_id=f.away_association_id
 JOIN public.national_team_lineup_slots hs ON hs.lineup_id=hl.id AND hs.slot_code=CASE s.slot_order WHEN 1 THEN 'S1' WHEN 2 THEN 'S2' WHEN 4 THEN 'S3' WHEN 5 THEN 'S4' END AND hs.discipline='singles'
 JOIN public.national_team_lineup_slots az ON az.lineup_id=al.id AND az.slot_code=hs.slot_code AND az.discipline='singles'
 WHERE s.engine_match_id=m.id AND s.engine_doubles_match_id IS NULL
 AND s.discipline='singles' AND s.status='scheduled' AND s.winner_association_id IS NULL
 AND f.status IN ('ready','in_progress')
 AND hl.status IN ('locked','auto_locked') AND al.status IN ('locked','auto_locked')
 AND hl.revealed_at_game_second IS NOT NULL AND al.revealed_at_game_second IS NOT NULL
 AND s.home_player2_id IS NULL AND s.away_player2_id IS NULL
 AND s.home_player1_id=m.player1_id AND s.away_player1_id=m.player2_id
 AND hs.player_id=m.player1_id AND az.player_id=m.player2_id
 )
 END FROM public.tournament_matches m WHERE m.id=p_match_id
 ),false)
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.national_singles_admission_guard_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Candidate routing attachment, pinned to the reviewed original body.
CREATE OR REPLACE FUNCTION ace_runtime_private.is_selected(p_match_id uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s CROSS JOIN ace_runtime_private.live_control c JOIN public.tournament_matches m ON m.id=s.match_id WHERE s.match_id=p_match_id AND c.admission_enabled AND ace_runtime_private.national_singles_admission_guard_v1(p_match_id) AND m.scheduled_season_week<51
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() clk WHERE mod(clk.game_total_seconds,31622400::bigint)<359::bigint*86400)
 AND NOT EXISTS(SELECT 1 FROM public.players p LEFT JOIN auth.users u ON u.id=p.owner_user_id WHERE p.id IN (m.player1_id,m.player2_id) AND p.player_type='human' AND u.is_anonymous IS DISTINCT FROM false))
$$;
-- This file deliberately rolls back; a later independently verified integration must
-- implement locked rechecks at admission and verify settlement/race behavior.
ROLLBACK;
