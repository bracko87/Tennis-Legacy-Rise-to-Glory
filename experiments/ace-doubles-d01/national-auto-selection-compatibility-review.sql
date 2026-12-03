-- Release compatibility review only, after national-ace-runtime-review.sql.
-- Actual 2026-12-03 production is_selected body md5 8952cdaabb3bc97dfa33e096145d70a3.
-- Preserve automatic eligibility recheck; add only national nomination guard.
CREATE OR REPLACE FUNCTION ace_runtime_private.is_selected(p_match_id uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s CROSS JOIN ace_runtime_private.live_control c JOIN public.tournament_matches m ON m.id=s.match_id WHERE s.match_id=p_match_id AND c.admission_enabled AND ace_runtime_private.national_singles_admission_guard_v1(p_match_id) AND m.scheduled_season_week<51
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() clk WHERE mod(clk.game_total_seconds,31622400::bigint)<359::bigint*86400)
 AND NOT EXISTS(SELECT 1 FROM public.players p LEFT JOIN auth.users u ON u.id=p.owner_user_id WHERE p.id IN (m.player1_id,m.player2_id) AND p.player_type='human' AND u.is_anonymous IS DISTINCT FROM false)
 AND (NOT s.auto_selected OR ace_runtime_private.auto_eligible(m.id)))
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.is_selected(uuid) FROM PUBLIC,anon,authenticated,service_role;
