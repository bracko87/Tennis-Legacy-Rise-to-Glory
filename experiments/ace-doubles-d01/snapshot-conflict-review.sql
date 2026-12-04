-- Isolated review only. Explicit scoring configuration; no automatic production migration.
CREATE TABLE ace_doubles_review_private.scoring_formats(
 competition_id uuid NOT NULL, round_number int NOT NULL,
 no_ad boolean NOT NULL, deciding_set text NOT NULL CHECK(deciding_set IN ('matchTiebreak','fullSet')),
 PRIMARY KEY(competition_id,round_number)
);
ALTER TABLE ace_doubles_review_private.scoring_formats ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.scoring_formats FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.resolve_snapshot_v1(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype;a public.tournament_doubles_teams%rowtype;b public.tournament_doubles_teams%rowtype;
 f ace_doubles_review_private.scoring_formats%rowtype;p public.players%rowtype;k public.player_skills%rowtype;
 ids uuid[];pid uuid;surface_name text;match_sec bigint;now_sec bigint;eq jsonb;ta jsonb;skills jsonb;eq_out jsonb;profiles jsonb:='[]';n text;v numeric;
BEGIN
 SELECT * INTO m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF NOT FOUND OR m.status<>'scheduled' OR m.winner_team_id IS NOT NULL OR m.scheduled_start_minute IS NULL OR m.court_number IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO f FROM ace_doubles_review_private.scoring_formats WHERE competition_id=m.competition_id AND round_number=m.round_number;
 IF NOT FOUND THEN RETURN NULL; END IF;
 match_sec:=public.doubles_match_game_second_v1(m.id);now_sec:=public.current_game_second_v1();
 IF match_sec IS NULL OR now_sec IS NULL OR now_sec<match_sec THEN RETURN NULL; END IF;
 SELECT * INTO a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id AND status='active' FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id AND status='active' FOR SHARE;
 IF NOT FOUND OR a.world<>b.world THEN RETURN NULL; END IF;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 THEN RETURN NULL; END IF;
 SELECT lower(ts.surface) INTO surface_name FROM public.tournament_world_competitions wc JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id WHERE wc.id=m.competition_id;
 IF surface_name IS NULL OR surface_name NOT IN ('hard','clay','grass','carpet') THEN RETURN NULL; END IF;
 -- A national match requires the existing revealed and nonterminal fixture link.
 IF m.schedule_reason='national_team' OR EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id) THEN
  IF (SELECT count(*) FROM public.national_team_fixture_match_slots x WHERE x.engine_doubles_match_id=m.id)<>1 OR NOT EXISTS(
   SELECT 1 FROM public.national_team_fixture_match_slots x
   JOIN public.national_team_fixtures nf ON nf.id=x.fixture_id
   JOIN public.national_team_engine_competitions c ON c.fixture_id=nf.id AND c.competition_id=m.competition_id
   JOIN public.national_team_lineups hl ON hl.fixture_id=nf.id AND hl.association_id=nf.home_association_id
   JOIN public.national_team_lineups al ON al.fixture_id=nf.id AND al.association_id=nf.away_association_id
   WHERE x.engine_doubles_match_id=m.id AND x.status='scheduled' AND x.winner_association_id IS NULL AND nf.status IN ('ready','in_progress')
   AND hl.status IN ('locked','auto_locked') AND al.status IN ('locked','auto_locked') AND hl.revealed_at_game_second IS NOT NULL AND al.revealed_at_game_second IS NOT NULL
   AND ARRAY[x.home_player1_id,x.home_player2_id,x.away_player1_id,x.away_player2_id]=ids
  ) THEN RETURN NULL; END IF;
 END IF;
 FOREACH pid IN ARRAY ids LOOP
  SELECT * INTO p FROM public.players WHERE id=pid;
  IF NOT FOUND OR p.world<>a.world OR p.player_type NOT IN ('human','ai') THEN RETURN NULL; END IF;
  IF p.player_type='human' AND NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=p.owner_user_id AND u.is_anonymous=false) THEN RETURN NULL; END IF;
  IF public.player_tournament_blocked_by_health_v1(pid,(now_sec/86400)::int) IS DISTINCT FROM false THEN RETURN NULL; END IF;
  SELECT * INTO k FROM public.player_skills WHERE player_id=pid;
  IF NOT FOUND THEN RETURN NULL; END IF;
  skills:='{}';eq_out:='{}';
  FOREACH n IN ARRAY ARRAY['serve','return_skill','volley','forehand','backhand','movement','stamina','focus','smash','fatigue'] LOOP
   v:=(to_jsonb(k)->>n)::numeric;
   IF v IS NULL OR v NOT BETWEEN 0 AND 100 THEN RETURN NULL; END IF;
   skills:=skills||jsonb_build_object(n,v);
  END LOOP;
  eq:=public.get_equipment_match_modifiers_readonly_v2(pid,surface_name);
  IF jsonb_typeof(eq) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  FOREACH n IN ARRAY ARRAY['serve_pct','return_pct','rally_pct','net_pct','movement_pct','stamina_pct','focus_pct'] LOOP
   v:=coalesce((eq->>n)::numeric,0);
   IF v NOT BETWEEN -50 AND 50 THEN RETURN NULL; END IF;
   eq_out:=eq_out||jsonb_build_object(n,v);
  END LOOP;
  ta:=public.get_effective_doubles_match_tactic_internal_v1(pid,m.id);
  IF jsonb_typeof(ta) IS DISTINCT FROM 'object' OR NOT (ta ?& ARRAY['approach','rally','serve','returnGame','courtPosition','target','risk']) THEN RETURN NULL; END IF;
  profiles:=profiles||jsonb_build_array(jsonb_build_object('id',pid,'skills',skills,'equipment',eq_out,'tactic',jsonb_build_object(
   'approach',ta->'approach','rally',ta->'rally','serve',ta->'serve','returnGame',ta->'returnGame','courtPosition',ta->'courtPosition','target',ta->'target','risk',ta->'risk')));
 END LOOP;
 RETURN jsonb_build_object('match_id',m.id,'teamIds',jsonb_build_array(a.id,b.id),'surface',surface_name,
 'seed',floor(random()*4294967296)::bigint,'rules',jsonb_build_object('noAd',f.no_ad,'decidingSet',f.deciding_set,'firstServer',floor(random()*4)::int,'decidingReceiver',jsonb_build_array(0,0)),
 'teams',jsonb_build_array(jsonb_build_array(profiles->0,profiles->1),jsonb_build_array(profiles->2,profiles->3)));
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.resolve_snapshot_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Direction: singles start checks all active doubles, and recovery from settled candidate matches.
CREATE FUNCTION ace_doubles_review_private.singles_conflict_v1(p_match_id uuid,p_game_second bigint) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_matches s CROSS JOIN public.tournament_doubles_matches d
 JOIN public.tournament_doubles_teams a ON a.id=d.team1_id JOIN public.tournament_doubles_teams b ON b.id=d.team2_id
 LEFT JOIN ace_doubles_review_private.archives ar ON ar.match_id=d.id
 WHERE s.id=p_match_id AND (
 (ARRAY[s.player1_id,s.player2_id]&&ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id]
  AND (d.status='in_progress' OR (d.status='completed' AND ar.settled AND p_game_second<ar.reveal_game_second+coalesce((SELECT ds.minimum_recovery_minutes FROM public.tournament_doubles_settings ds JOIN public.tournament_editions ed ON ed.tournament_series_id=ds.tournament_series_id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=ed.id WHERE wc.id=d.competition_id),180)*60)))
 OR (s.competition_id=d.competition_id AND s.court_number=d.court_number
  AND (d.status='in_progress' OR (d.status='completed' AND ar.settled AND p_game_second<ar.reveal_game_second+900)))
 ))
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.singles_conflict_v1(uuid,bigint) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION ace_doubles_review_private.route_due_v1(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype; a public.tournament_doubles_teams%rowtype;b public.tournament_doubles_teams%rowtype;ids uuid[];snap jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id) THEN RETURN jsonb_build_object('status','already_owned'); END IF;
 IF m.status<>'scheduled' OR m.winner_team_id IS NOT NULL THEN RETURN jsonb_build_object('status','not_ready'); END IF;

 IF m.scheduled_start_minute IS NULL OR public.doubles_match_game_second_v1(m.id) IS NULL OR public.doubles_match_game_second_v1(m.id)>public.current_game_second_v1() THEN RETURN jsonb_build_object('status','not_due'); END IF;
 SELECT * INTO STRICT a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id;
 SELECT * INTO STRICT b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 OR a.world<>b.world THEN RAISE EXCEPTION 'Invalid participants'; END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_doubles_matches d JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id WHERE d.id<>m.id AND d.status='in_progress' AND (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids OR (d.competition_id=m.competition_id AND d.court_number=m.court_number))) THEN RETURN jsonb_build_object('status','held_active_doubles'); END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_matches s WHERE s.status='in_progress' AND (s.player1_id=ANY(ids) OR s.player2_id=ANY(ids) OR (s.competition_id=m.competition_id AND s.court_number=m.court_number))) THEN RETURN jsonb_build_object('status','held_active_singles'); END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
