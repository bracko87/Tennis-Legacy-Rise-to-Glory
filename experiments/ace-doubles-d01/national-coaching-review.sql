-- REVIEW ONLY. Not an automatic migration. Never apply to production as-is.
-- Source: experiments/project-ace-live-candidate/sql/live-runtime.sql (reviewed blob 0d7ea3a361e9c3d5a8c3444e4d228da6c036f0c5).
-- This source must be used only inside an isolated transaction or disposable database.
CREATE FUNCTION ace_runtime_private.national_live_coaching_guard_v1(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce((
 SELECT m.status='in_progress' AND m.winner_id IS NULL AND m.player1_id IS NOT NULL AND m.player2_id IS NOT NULL AND m.player1_id<>m.player2_id
 AND CASE
 WHEN m.schedule_reason IS DISTINCT FROM 'national_team'
 AND NOT EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
 AND NOT EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)
 THEN true
 ELSE (SELECT count(*) FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)=1
 AND EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s
 JOIN public.national_team_fixtures f ON f.id=s.fixture_id
 JOIN public.national_team_engine_competitions c ON c.fixture_id=f.id AND c.competition_id=m.competition_id
 JOIN public.national_team_lineups hl ON hl.fixture_id=f.id AND hl.association_id=f.home_association_id
 JOIN public.national_team_lineups al ON al.fixture_id=f.id AND al.association_id=f.away_association_id
 JOIN public.national_team_lineup_slots hs ON hs.lineup_id=hl.id AND hs.slot_code=CASE s.slot_order WHEN 1 THEN 'S1' WHEN 2 THEN 'S2' WHEN 4 THEN 'S3' WHEN 5 THEN 'S4' END AND hs.discipline='singles'
 JOIN public.national_team_lineup_slots az ON az.lineup_id=al.id AND az.slot_code=hs.slot_code AND az.discipline='singles'
 WHERE s.engine_match_id=m.id AND s.engine_doubles_match_id IS NULL AND s.discipline='singles'
 AND s.status='scheduled' AND s.winner_association_id IS NULL AND f.status IN ('ready','in_progress')
 AND hl.status IN ('locked','auto_locked') AND al.status IN ('locked','auto_locked')
 AND hl.revealed_at_game_second IS NOT NULL AND al.revealed_at_game_second IS NOT NULL
 AND s.home_player2_id IS NULL AND s.away_player2_id IS NULL
 AND s.home_player1_id=m.player1_id AND s.away_player1_id=m.player2_id
 AND hs.player_id=m.player1_id AND az.player_id=m.player2_id)
 END FROM public.tournament_matches m WHERE m.id=p_match_id
 ),false)
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.national_live_coaching_guard_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.ace_live_coach_v1(p_match_id uuid,p_player_id uuid,p_expected_revision integer,p_patch jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_runtime_private.live_jobs%rowtype; m public.tournament_matches%rowtype; v_side integer; k text; v text; allowed jsonb:='{"approach":["Defensive","Balanced","Aggressive"],"rally":["Shorten points","Balanced rallies","Extend rallies"],"serve":["Safe first serve","Balanced","Power serving","Serve + 1"],"returnGame":["Safe return","Balanced","Attack second serve","Aggressive return"],"target":["Automatic","Backhand","Forehand","Movement","Stamina","Second serve"],"servePlacement":["Automatic","Wide","Body","T"],"returnPosition":["Normal","Closer","Deeper"],"courtPosition":["Normal baseline","Deep baseline","Inside baseline","Net attack"],"risk":["Balanced","Safe","Aggressive"]}'::jsonb;
BEGIN
 PERFORM public.assert_my_tennis_guest_access_v1();
 PERFORM 1 FROM public.players WHERE id=p_player_id AND owner_user_id=auth.uid() AND player_type='human' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Not player owner'; END IF;
 SELECT * INTO STRICT m FROM public.tournament_matches WHERE id=p_match_id;
 v_side:=CASE p_player_id WHEN m.player1_id THEN 0 WHEN m.player2_id THEN 1 END;
 IF v_side IS NULL THEN RAISE EXCEPTION 'Not participant'; END IF;
 SELECT * INTO STRICT j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id FOR UPDATE;
 IF NOT ace_runtime_private.national_live_coaching_guard_v1(p_match_id) THEN RAISE EXCEPTION 'Live singles coaching not eligible'; END IF;
 IF j.status<>'active' OR j.clock_paused_at IS NOT NULL OR NOT ace_runtime_private.clock_running() OR j.projection IS NOT NULL OR j.revision<0 OR j.revision IS DISTINCT FROM p_expected_revision OR j.reveal_at>clock_timestamp() OR j.next_at<=clock_timestamp() OR (j.lease_until IS NOT NULL AND j.lease_until>clock_timestamp()) THEN RAISE EXCEPTION 'Coaching window closed'; END IF;
 IF p_patch IS NULL OR jsonb_typeof(p_patch)<>'object' OR p_patch='{}'::jsonb OR octet_length(p_patch::text)>2000 THEN RAISE EXCEPTION 'Invalid tactics patch'; END IF;
 FOR k,v IN SELECT key,value#>>'{}' FROM jsonb_each(p_patch) LOOP
  IF NOT coalesce((allowed->k) ? v,false) OR jsonb_typeof(p_patch->k)<>'string' THEN RAISE EXCEPTION 'Invalid tactic %',k; END IF;
 END LOOP;
 INSERT INTO ace_runtime_private.live_coaching(match_id,revision,side,patch) VALUES(p_match_id,j.revision,v_side,p_patch) ON CONFLICT(match_id,revision,side) DO UPDATE SET patch=ace_runtime_private.live_coaching.patch||excluded.patch;
 RETURN jsonb_build_object('status','accepted','revision',j.revision,'side',v_side);
END;$$;
REVOKE ALL ON FUNCTION public.ace_live_coach_v1(uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_live_coach_v1(uuid,uuid,integer,jsonb) TO authenticated;
