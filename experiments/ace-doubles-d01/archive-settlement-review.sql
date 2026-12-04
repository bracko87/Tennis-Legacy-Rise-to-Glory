-- Isolated review source. Not an automatic migration. Never run on production as-is.
CREATE SCHEMA ace_doubles_review_private;
REVOKE ALL ON SCHEMA ace_doubles_review_private FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE ace_doubles_review_private.archives(
 match_id uuid PRIMARY KEY REFERENCES public.tournament_doubles_matches(id) ON DELETE RESTRICT,
 competition_id uuid NOT NULL, team1_id uuid NOT NULL,team2_id uuid NOT NULL,
 player_ids uuid[] NOT NULL CHECK(cardinality(player_ids)=4),
 winner_team_id uuid NOT NULL, sets_played smallint NOT NULL, games_played integer NOT NULL,
 duration_minutes integer NOT NULL, reveal_game_second bigint NOT NULL,
 payload jsonb NOT NULL, settled boolean NOT NULL DEFAULT false
);
ALTER TABLE ace_doubles_review_private.archives ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.archives FROM PUBLIC,anon,authenticated,service_role;
-- Trusted simulator only. Existing scheduler must exclusively reserve the match as
-- in_progress before calling; that scheduler/worker integration is NOT installed.
CREATE FUNCTION public.ace_doubles_store_candidate_v1(p_match_id uuid,p_archive jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype; a public.tournament_doubles_teams%rowtype; b public.tournament_doubles_teams%rowtype;
 ids uuid[]; s jsonb; e jsonb; p jsonb; wins int[]:=ARRAY[0,0]; hi int;lo int;w int;g int:=0;n int:=0;ix int:=0;now_sec bigint;duration int;winner uuid;
BEGIN
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.archives WHERE match_id=p_match_id) THEN RAISE EXCEPTION 'Archive already exists'; END IF;
 IF m.status<>'in_progress' OR m.winner_team_id IS NOT NULL OR m.team1_id IS NULL OR m.team2_id IS NULL OR m.team1_id=m.team2_id THEN RAISE EXCEPTION 'Not reserved for doubles'; END IF;
 SELECT * INTO STRICT a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id;
 SELECT * INTO STRICT b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 OR a.world<>b.world THEN RAISE EXCEPTION 'Invalid participants'; END IF;
 IF p_archive IS NULL OR jsonb_typeof(p_archive)<>'object' OR p_archive->>'match_id' IS DISTINCT FROM p_match_id::text OR p_archive->>'version' IS DISTINCT FROM 'd03-prototype-1' OR octet_length(p_archive::text)>10000000 THEN RAISE EXCEPTION 'Invalid archive'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(p_archive) k WHERE k NOT IN ('match_id','version','rules','scores','events')) THEN RAISE EXCEPTION 'Private archive fields forbidden'; END IF;
 IF jsonb_typeof(p_archive->'rules') IS DISTINCT FROM 'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_archive->'rules') k WHERE k NOT IN ('noAd','decidingSet','firstServer','decidingReceiver')) THEN RAISE EXCEPTION 'Invalid rules'; END IF;
 IF jsonb_typeof(p_archive->'scores') IS DISTINCT FROM 'array' OR jsonb_typeof(p_archive->'events') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Invalid archive arrays'; END IF;
 IF jsonb_array_length(p_archive->'scores') NOT BETWEEN 2 AND 3 OR jsonb_array_length(p_archive->'events') NOT BETWEEN 1 AND 20000 THEN RAISE EXCEPTION 'Invalid archive length'; END IF;
 FOR s IN SELECT value FROM jsonb_array_elements(p_archive->'scores') LOOP
  IF wins[1]=2 OR wins[2]=2 OR jsonb_typeof(s->'score') IS DISTINCT FROM 'array' OR jsonb_array_length(s->'score')<>2 OR EXISTS(SELECT 1 FROM jsonb_object_keys(s) k WHERE k NOT IN ('type','score','tiebreak')) THEN RAISE EXCEPTION 'Invalid set'; END IF;
  hi:=greatest((s->'score'->>0)::int,(s->'score'->>1)::int);lo:=least((s->'score'->>0)::int,(s->'score'->>1)::int);
  IF lo IS NULL OR hi IS NULL OR lo<0 OR hi=lo OR hi>20000 THEN RAISE EXCEPTION 'Invalid score'; END IF;
  w:=CASE WHEN (s->'score'->>0)::int>(s->'score'->>1)::int THEN 1 ELSE 2 END;
  IF s->>'type'='set' THEN
   IF NOT ((hi=6 AND lo<=4) OR (hi=7 AND lo IN (5,6))) THEN RAISE EXCEPTION 'Invalid regular set'; END IF;
   g:=g+hi+lo;
  ELSIF s->>'type'='matchTiebreak' THEN
   IF wins<>ARRAY[1,1] OR hi<10 OR hi-lo<2 OR (hi>10 AND hi-lo<>2) THEN RAISE EXCEPTION 'Invalid deciding tiebreak'; END IF;
  ELSE RAISE EXCEPTION 'Invalid set type'; END IF;
  wins[w]:=wins[w]+1;n:=n+1;
 END LOOP;
 IF wins[1]<>2 AND wins[2]<>2 THEN RAISE EXCEPTION 'Incomplete scores'; END IF;
 winner:=CASE WHEN wins[1]=2 THEN m.team1_id ELSE m.team2_id END;
 FOR e IN SELECT value FROM jsonb_array_elements(p_archive->'events') LOOP
  ix:=ix+1;
  IF (e->>'index')::int IS DISTINCT FROM ix OR NOT coalesce((e->>'serverId')::uuid=ANY(ids),false) OR NOT coalesce((e->>'receiverId')::uuid=ANY(ids),false) OR NOT coalesce((e->>'actorId')::uuid=ANY(ids),false) OR coalesce((e->>'winnerTeam')::int,-1) NOT IN (0,1)
  OR EXISTS(SELECT 1 FROM jsonb_object_keys(e) k WHERE k NOT IN ('index','set','phase','serverId','receiverId','winnerTeam','firstIn','serveNumber','outcome','actorId','netPlayers','breakPoint','points','games','sets','after')) THEN RAISE EXCEPTION 'Invalid point event'; END IF;
 END LOOP;
 p:=p_archive->'events'->(ix-1);
 IF p->'after'->'sets' IS DISTINCT FROM to_jsonb(wins) OR (p->'after'->>'completedSets')::int IS DISTINCT FROM n THEN RAISE EXCEPTION 'Incomplete terminal event'; END IF;
 SELECT game_total_seconds INTO now_sec FROM public.get_game_clock_v1() LIMIT 1;
 IF now_sec IS NULL THEN RAISE EXCEPTION 'Game clock unavailable'; END IF;
 duration:=greatest(55,least(150,round(40+g*2.2+CASE WHEN n=3 THEN 12 ELSE 0 END)::int));
 INSERT INTO ace_doubles_review_private.archives VALUES(p_match_id,m.competition_id,m.team1_id,m.team2_id,ids,winner,n,g,duration,now_sec+duration*60,p_archive,false);
 RETURN jsonb_build_object('status','stored','reveal_game_second',now_sec+duration*60);
END $$;
CREATE FUNCTION public.ace_doubles_settle_candidate_v1(p_match_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype;r ace_doubles_review_private.archives%rowtype;now_sec bigint;ids uuid[];
BEGIN
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT r FROM ace_doubles_review_private.archives WHERE match_id=p_match_id FOR UPDATE;
 IF r.settled THEN
  IF m.status='completed' AND m.winner_team_id=r.winner_team_id THEN RETURN jsonb_build_object('status','already_settled'); END IF;
  RAISE EXCEPTION 'Settlement integrity mismatch';
 END IF;
 IF m.status<>'in_progress' OR m.winner_team_id IS NOT NULL OR m.competition_id IS DISTINCT FROM r.competition_id OR m.team1_id IS DISTINCT FROM r.team1_id OR m.team2_id IS DISTINCT FROM r.team2_id THEN RAISE EXCEPTION 'Match changed'; END IF;
 SELECT ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id] INTO ids FROM public.tournament_doubles_teams a CROSS JOIN public.tournament_doubles_teams b WHERE a.id=m.team1_id AND b.id=m.team2_id;
 IF ids IS DISTINCT FROM r.player_ids THEN RAISE EXCEPTION 'Participants changed'; END IF;
 SELECT game_total_seconds INTO now_sec FROM public.get_game_clock_v1() LIMIT 1;
 IF now_sec IS NULL OR now_sec<r.reveal_game_second THEN RAISE EXCEPTION 'Match not yet finished'; END IF;
 UPDATE public.tournament_doubles_matches SET status='completed',winner_team_id=r.winner_team_id,actual_duration_minutes=r.duration_minutes,sets_played=r.sets_played,games_played=r.games_played,completion_reason='played',started_at=coalesce(started_at,now()),completed_at=now(),updated_at=now() WHERE id=p_match_id;
 -- Existing AFTER UPDATE triggers handle bracket, fatigue/economy and national fixture.
 UPDATE ace_doubles_review_private.archives SET settled=true WHERE match_id=p_match_id;
 RETURN jsonb_build_object('status','completed');
END $$;
CREATE FUNCTION ace_doubles_review_private.can_view(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
 SELECT 1 FROM public.tournament_doubles_matches m JOIN public.tournament_doubles_teams t ON t.id=m.team1_id
 JOIN public.players p ON p.owner_user_id=auth.uid() AND p.player_type='human' AND p.world=t.world
 WHERE m.id=p_match_id AND m.status='completed'
 AND (NOT EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
 OR EXISTS(SELECT 1 FROM public.national_team_engine_competitions c
 JOIN public.national_team_fixtures f ON f.id=c.fixture_id
 JOIN public.national_associations a ON a.id IN (f.home_association_id,f.away_association_id) AND a.world=p.world AND a.country_code=p.country_code
 JOIN public.national_association_memberships am ON am.association_id=a.id AND am.player_id=p.id AND am.status='active'
 JOIN public.national_team_fixture_match_slots s ON s.fixture_id=f.id AND s.engine_doubles_match_id=m.id AND s.status='completed'
 WHERE c.competition_id=m.competition_id))
 )
$$;
CREATE FUNCTION public.get_completed_doubles_replay_v1(p_match_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE v jsonb;
BEGIN
 PERFORM public.assert_my_tennis_guest_access_v1();
 IF NOT ace_doubles_review_private.can_view(p_match_id) THEN RETURN NULL; END IF;
 SELECT a.payload INTO v FROM ace_doubles_review_private.archives a JOIN public.tournament_doubles_matches m ON m.id=a.match_id AND m.winner_team_id=a.winner_team_id WHERE a.match_id=p_match_id AND a.settled AND m.status='completed';
 RETURN v;
END $$;
CREATE FUNCTION public.get_completed_doubles_scores_v1(p_competition_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE v jsonb;
BEGIN
 PERFORM public.assert_my_tennis_guest_access_v1();
 SELECT coalesce(jsonb_object_agg(a.match_id::text,a.payload->'scores'),'{}'::jsonb) INTO v
 FROM ace_doubles_review_private.archives a JOIN public.tournament_doubles_matches m ON m.id=a.match_id AND m.winner_team_id=a.winner_team_id
 WHERE a.competition_id=p_competition_id AND a.settled AND m.status='completed' AND ace_doubles_review_private.can_view(a.match_id);
 RETURN v;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.can_view(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.ace_doubles_store_candidate_v1(uuid,jsonb),public.ace_doubles_settle_candidate_v1(uuid),public.get_completed_doubles_replay_v1(uuid),public.get_completed_doubles_scores_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_store_candidate_v1(uuid,jsonb),public.ace_doubles_settle_candidate_v1(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.get_completed_doubles_replay_v1(uuid),public.get_completed_doubles_scores_v1(uuid) TO authenticated;
