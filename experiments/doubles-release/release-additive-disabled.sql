-- Disabled additive production installation. No scheduler, national finalizer, or singles function replacement.
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
DO $guard$ BEGIN
 IF to_regnamespace('ace_doubles_review_private') IS NOT NULL THEN RAISE EXCEPTION 'Candidate already installed'; END IF;
 IF to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') IS NULL OR to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL THEN RAISE EXCEPTION 'Hosted dependencies absent'; END IF;
END $guard$;

-- Read-only expected baseline function bodies verified 2026-12-03.
DO $fingerprints$
DECLARE item record; actual text;
BEGIN
 FOR item IN SELECT * FROM (VALUES
  ('ace_runtime_private.admit(uuid)','e5d31d987abcde9ecbb17de51feac69d'),
  ('ace_runtime_private.is_selected(uuid)','8952cdaabb3bc97dfa33e096145d70a3'),
  ('ace_runtime_private.resolve_snapshot(uuid)','8888eeafcbc7bffdc642750170c45d66'),
  ('public.ace_live_coach_v1(uuid,uuid,integer,jsonb)','732e74cfe8f57a91436c4f411ca7c98b'),
  ('public.ensure_safe_singles_start_v1(uuid,bigint)','921a49f6969c1609994735c7cd057989'),
  ('public.prepare_tournament_match_simulation_core_v1(uuid)','b3baf5962efd0ac7293724510c7371d5'),
  ('public.process_due_doubles_matches_v1()','70832d5983126351bba94723f51bdf98')
 ) AS expected(signature,body_md5) LOOP
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=to_regprocedure(item.signature);
  IF actual IS DISTINCT FROM item.body_md5 THEN RAISE EXCEPTION 'Baseline function drift: %',item.signature; END IF;
 END LOOP;
END
$fingerprints$;

-- Two additional production function bodies observed by read-only catalog query on 2026-12-03.
DO $national_baseline$
DECLARE item record; actual text;
BEGIN
 FOR item IN SELECT * FROM (VALUES
 ('public.cancel_national_dead_rubbers_v1(uuid)','f603958f7d32aae2ddfe0a290b18dd81'),
 ('public.finalize_national_fixture_result_v1(uuid)','75d15efe567630446df992520d133164')
 ) AS expected(signature,body_md5) LOOP
 SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=to_regprocedure(item.signature);
 IF actual IS DISTINCT FROM item.body_md5 THEN RAISE EXCEPTION 'Baseline function drift: %',item.signature; END IF;
 END LOOP;
END
$national_baseline$;
CREATE TEMP TABLE ace_preflight ON COMMIT DROP AS
-- N03-K baseline schema contract. Read-only catalog SELECT, no user records.
-- Run on the existing installation before any review attachment.
WITH expected_columns(schema_name,table_name,columns) AS (VALUES
 ('public','tournament_doubles_matches','id:uuid,competition_id:uuid,team1_id:uuid,team2_id:uuid,winner_team_id:uuid,status:text,round_number:smallint,scheduled_season_week:integer,scheduled_day:smallint,scheduled_start_minute:smallint,court_number:smallint,actual_duration_minutes:smallint,sets_played:smallint,games_played:integer,completion_reason:text,schedule_reason:text,simulation_metadata:jsonb,started_at:timestamp with time zone,completed_at:timestamp with time zone,updated_at:timestamp with time zone'),
 ('public','tournament_doubles_teams','id:uuid,competition_id:uuid,player1_id:uuid,player2_id:uuid,world:text,status:text'),
 ('public','tournament_matches','id:uuid,competition_id:uuid,player1_id:uuid,player2_id:uuid,winner_id:uuid,status:text,schedule_reason:text,scheduled_season_week:integer,court_number:smallint'),
 ('public','players','id:uuid,owner_user_id:uuid,player_type:text,world:text,country_code:text'),
 ('public','player_skills','player_id:uuid,serve:smallint,return_skill:smallint,volley:smallint,forehand:smallint,backhand:smallint,movement:smallint,stamina:smallint,focus:smallint,smash:smallint,fatigue:smallint,fitness:smallint,recovery:smallint'),
 ('public','national_team_engine_competitions','fixture_id:uuid,competition_id:uuid'),
 ('public','national_team_fixtures','id:uuid,home_association_id:uuid,away_association_id:uuid,status:text'),
 ('public','national_team_fixture_match_slots','id:uuid,fixture_id:uuid,slot_order:smallint,discipline:text,status:text,engine_match_id:uuid,engine_doubles_match_id:uuid,home_player1_id:uuid,home_player2_id:uuid,away_player1_id:uuid,away_player2_id:uuid,winner_association_id:uuid'),
 ('public','national_team_lineups','id:uuid,fixture_id:uuid,association_id:uuid,status:text,revealed_at_game_second:bigint'),
 ('public','national_team_lineup_slots','lineup_id:uuid,slot_code:text,discipline:text,player_id:uuid'),
 ('public','national_associations','id:uuid,world:text,country_code:text'),
 ('public','national_association_memberships','association_id:uuid,player_id:uuid,status:text'),
 ('public','tournament_doubles_settings','tournament_series_id:uuid,minimum_recovery_minutes:integer'),
 ('public','tournament_world_competitions','id:uuid,tournament_edition_id:uuid'),
 ('public','tournament_editions','id:uuid,tournament_series_id:uuid,season_number:integer'),
 ('public','tournament_series','id:uuid,surface:text,category_code:text'),
 ('auth','users','id:uuid,is_anonymous:boolean'),
 ('ace_runtime_private','live_control','id:boolean,admission_enabled:boolean,worker_paused:boolean,worker_seen_at:timestamp with time zone,max_active_matches:integer'),
 ('ace_runtime_private','live_jobs','match_id:uuid,status:text,revision:integer,checkpoint:jsonb,projection:jsonb,lease_until:timestamp with time zone,finished_game_second:bigint,capacity_slot:integer'),
 ('ace_runtime_private','live_selection','match_id:uuid')
), column_checks AS (
 SELECT 'column' AS kind, schema_name||'.'||table_name||'.'||split_part(spec,':',1) AS object,
 EXISTS(SELECT 1 FROM information_schema.columns c WHERE c.table_schema=e.schema_name AND c.table_name=e.table_name AND c.column_name=split_part(spec,':',1) AND c.data_type=split_part(spec,':',2)) AS passed
 FROM expected_columns e CROSS JOIN LATERAL unnest(string_to_array(e.columns,',')) spec
), expected_functions(signature,result_type,access) AS (VALUES
 ('public.current_game_second_v1()','bigint','internal'),
 ('public.doubles_match_game_second_v1(uuid)','bigint','internal'),
 ('public.get_equipment_match_modifiers_readonly_v2(uuid,text)','jsonb','internal'),
 ('public.get_effective_doubles_match_tactic_internal_v1(uuid,uuid)','jsonb','internal'),
 ('public.player_tournament_blocked_by_health_v1(uuid,integer)','boolean','internal'),
 ('public.simulate_doubles_match_v1(uuid)','jsonb','internal'),
 ('public.process_due_doubles_matches_v1()','jsonb','internal'),
 ('public.prepare_tournament_match_simulation_core_v1(uuid)','jsonb','internal'),
 ('public.ensure_safe_singles_start_v1(uuid,bigint)','jsonb','internal'),
 ('public.ace_live_coach_v1(uuid,uuid,integer,jsonb)','jsonb','authenticated'),
 ('ace_runtime_private.resolve_snapshot(uuid)','jsonb','internal'),
 ('ace_runtime_private.admit(uuid)','jsonb','internal'),
 ('ace_runtime_private.is_selected(uuid)','boolean','internal'),
 ('ace_runtime_private.clock_running()','boolean','internal'),
 ('public.calculate_match_fatigue_v2(integer,smallint,integer,smallint,smallint,smallint,text)','integer','signature')
), function_checks AS (
 SELECT 'function' kind,signature object,coalesce(pg_get_function_result(to_regprocedure(signature))=result_type AND CASE access
 WHEN 'internal' THEN NOT has_function_privilege('authenticated',to_regprocedure(signature),'EXECUTE') AND NOT has_function_privilege('anon',to_regprocedure(signature),'EXECUTE')
 WHEN 'authenticated' THEN has_function_privilege('authenticated',to_regprocedure(signature),'EXECUTE') AND NOT has_function_privilege('anon',to_regprocedure(signature),'EXECUTE')
 ELSE true END,false) passed FROM expected_functions
), expected_triggers(table_name,trigger_name,national_exclusion) AS (VALUES
 ('tournament_doubles_matches','trg_advance_doubles_bracket_v1',true),
 ('tournament_doubles_matches','trg_finalize_completed_doubles_match_v1',true),
 ('tournament_doubles_matches','trg_apply_doubles_match_effects_v1',false),
 ('tournament_doubles_matches','trg_sync_national_fixture_from_doubles_v1',false),
 ('tournament_matches','trg_sync_national_fixture_from_singles_v1',false),
 ('tournament_matches','ace_guard_active_match',false)
), trigger_checks AS (
 SELECT 'trigger' kind,e.table_name||'.'||e.trigger_name object,EXISTS(SELECT 1 FROM pg_trigger t WHERE t.tgrelid=to_regclass('public.'||e.table_name) AND t.tgname=e.trigger_name AND t.tgenabled IN ('O','A') AND (NOT e.national_exclusion OR pg_get_triggerdef(t.oid) ILIKE '%NOT is_national_team_engine_competition_v1%')) passed FROM expected_triggers e
), checks AS (SELECT * FROM column_checks UNION ALL SELECT * FROM function_checks UNION ALL SELECT * FROM trigger_checks)
SELECT kind,count(*)::int checked,count(*) FILTER(WHERE passed)::int passed,coalesce(jsonb_agg(object ORDER BY object) FILTER(WHERE NOT passed),'[]'::jsonb) failures FROM checks GROUP BY kind ORDER BY kind;

DO $preflight$ BEGIN
 IF (SELECT sum(checked) FROM ace_preflight) IS DISTINCT FROM 133::bigint OR EXISTS(SELECT 1 FROM ace_preflight WHERE checked<>passed) THEN RAISE EXCEPTION 'Baseline preflight failed'; END IF;
END $preflight$;
-- Existing singles control and completed jobs are retained by the release guard above.



-- SOURCE archive-settlement-review.sql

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




-- SOURCE routing-worker-review.sql

-- Isolated candidate only; requires N03 archive SQL and verified scheduler snapshot resolver.
CREATE TABLE ace_doubles_review_private.control(id boolean PRIMARY KEY CHECK(id),enabled boolean NOT NULL DEFAULT false);
INSERT INTO ace_doubles_review_private.control VALUES(true,false);
CREATE TABLE ace_doubles_review_private.selection(match_id uuid PRIMARY KEY);
CREATE TABLE ace_doubles_review_private.jobs(
 match_id uuid PRIMARY KEY REFERENCES public.tournament_doubles_matches(id), snapshot jsonb NOT NULL,
 status text NOT NULL CHECK(status IN ('reserved','stored','settled')),
 lease_token uuid,lease_until timestamptz, CHECK((lease_token IS NULL)=(lease_until IS NULL))
);
ALTER TABLE ace_doubles_review_private.control ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_doubles_review_private.selection ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_doubles_review_private.jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA ace_doubles_review_private FROM PUBLIC,anon,authenticated,service_role;
-- Call exclusively at the existing scheduler's final safe-start call site.
-- resolve_snapshot is intentionally a required dependency, not a production stub.
CREATE FUNCTION ace_doubles_review_private.route_due_v1(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype; a public.tournament_doubles_teams%rowtype;b public.tournament_doubles_teams%rowtype;ids uuid[];snap jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id) THEN RETURN jsonb_build_object('status','already_owned'); END IF;
 IF m.status<>'scheduled' OR m.winner_team_id IS NOT NULL THEN RETURN jsonb_build_object('status','not_ready'); END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 IF m.scheduled_start_minute IS NULL OR public.doubles_match_game_second_v1(m.id) IS NULL OR public.doubles_match_game_second_v1(m.id)>public.current_game_second_v1() THEN RETURN jsonb_build_object('status','not_due'); END IF;
 SELECT * INTO STRICT a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id;
 SELECT * INTO STRICT b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 OR a.world<>b.world THEN RAISE EXCEPTION 'Invalid participants'; END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_doubles_matches d JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id WHERE d.id<>m.id AND d.status='in_progress' AND (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids OR (d.competition_id=m.competition_id AND d.court_number=m.court_number))) THEN RETURN jsonb_build_object('status','held_active_doubles'); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
CREATE FUNCTION public.ace_doubles_claim_candidate_v1() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;t uuid;
BEGIN
 SELECT * INTO j FROM ace_doubles_review_private.jobs WHERE status='reserved' AND (lease_until IS NULL OR lease_until<=clock_timestamp()) ORDER BY match_id FOR UPDATE SKIP LOCKED LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 t:=gen_random_uuid();
 UPDATE ace_doubles_review_private.jobs SET lease_token=t,lease_until=clock_timestamp()+interval '60 seconds' WHERE match_id=j.match_id;
 RETURN jsonb_build_object('match_id',j.match_id,'token',t,'snapshot',j.snapshot);
END $$;
CREATE FUNCTION public.ace_doubles_commit_candidate_v1(p_match_id uuid,p_token uuid,p_archive jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;
BEGIN
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status<>'reserved' OR p_token IS NULL OR j.lease_token IS DISTINCT FROM p_token OR j.lease_until<=clock_timestamp() THEN RAISE EXCEPTION 'Invalid or expired lease'; END IF;
 IF p_archive->'rules' IS DISTINCT FROM j.snapshot->'rules' THEN RAISE EXCEPTION 'Snapshot rules mismatch'; END IF;
 res:=public.ace_doubles_store_candidate_v1(p_match_id,p_archive);
 UPDATE ace_doubles_review_private.jobs SET status='stored',lease_token=NULL,lease_until=NULL,snapshot='{}'::jsonb WHERE match_id=p_match_id;
 RETURN res;
END $$;
CREATE FUNCTION public.ace_doubles_finish_candidate_v1(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status NOT IN ('stored','settled') THEN RAISE EXCEPTION 'Archive not stored'; END IF;
 res:=public.ace_doubles_settle_candidate_v1(p_match_id);
 UPDATE ace_doubles_review_private.jobs SET status='settled' WHERE match_id=p_match_id;
 RETURN res;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.route_due_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.ace_doubles_claim_candidate_v1(),public.ace_doubles_commit_candidate_v1(uuid,uuid,jsonb),public.ace_doubles_finish_candidate_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_claim_candidate_v1(),public.ace_doubles_commit_candidate_v1(uuid,uuid,jsonb),public.ace_doubles_finish_candidate_v1(uuid) TO service_role;
-- Prevent bypass of leased worker entry points.
REVOKE EXECUTE ON FUNCTION public.ace_doubles_store_candidate_v1(uuid,jsonb),public.ace_doubles_settle_candidate_v1(uuid) FROM service_role;




-- SOURCE snapshot-conflict-review.sql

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




-- SOURCE operations-concurrency-review.sql

-- Isolated operational safety extension after N03-C. Never apply to production as-is.
ALTER TABLE ace_doubles_review_private.jobs ADD COLUMN attempts integer NOT NULL DEFAULT 0 CHECK(attempts>=0);
ALTER TABLE ace_doubles_review_private.jobs DROP CONSTRAINT jobs_status_check;
ALTER TABLE ace_doubles_review_private.jobs ADD CONSTRAINT jobs_status_check CHECK(status IN ('reserved','stored','settled','quarantined'));
ALTER TABLE ace_doubles_review_private.archives ADD COLUMN settled_game_second bigint;
CREATE OR REPLACE FUNCTION public.ace_doubles_claim_candidate_v1() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;t uuid;
BEGIN
 SELECT * INTO j FROM ace_doubles_review_private.jobs WHERE status='reserved' AND attempts<3 AND (lease_until IS NULL OR lease_until<=clock_timestamp()) ORDER BY match_id FOR UPDATE SKIP LOCKED LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 t:=gen_random_uuid();
 UPDATE ace_doubles_review_private.jobs SET attempts=attempts+1,lease_token=t,lease_until=clock_timestamp()+interval '60 seconds' WHERE match_id=j.match_id;
 RETURN jsonb_build_object('match_id',j.match_id,'token',t,'snapshot',j.snapshot);
END $$;
CREATE OR REPLACE FUNCTION public.ace_doubles_finish_candidate_v1(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;v_now bigint;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status NOT IN ('stored','settled') THEN RAISE EXCEPTION 'Archive not stored'; END IF;
 res:=public.ace_doubles_settle_candidate_v1(p_match_id);
 IF res->>'status'='completed' THEN
 SELECT game_total_seconds INTO v_now FROM public.get_game_clock_v1() LIMIT 1;
 IF v_now IS NULL THEN RAISE EXCEPTION 'Game clock unavailable'; END IF;
 UPDATE ace_doubles_review_private.archives SET settled_game_second=v_now WHERE match_id=p_match_id;
 END IF;
 UPDATE ace_doubles_review_private.jobs SET status='settled' WHERE match_id=p_match_id;
 RETURN res;
END $$;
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
 IF EXISTS(
 SELECT 1 FROM public.tournament_doubles_matches d JOIN ace_doubles_review_private.archives ar ON ar.match_id=d.id AND ar.settled
 JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id
 WHERE d.id<>m.id AND d.status='completed' AND (
 (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids AND public.current_game_second_v1()<coalesce(ar.settled_game_second,ar.reveal_game_second)+coalesce((SELECT ds.minimum_recovery_minutes FROM public.tournament_doubles_settings ds JOIN public.tournament_editions ed ON ed.tournament_series_id=ds.tournament_series_id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=ed.id WHERE wc.id=d.competition_id),180)*60)
 OR (d.competition_id=m.competition_id AND d.court_number=m.court_number AND public.current_game_second_v1()<coalesce(ar.settled_game_second,ar.reveal_game_second)+900)
 )) THEN RETURN jsonb_build_object('status','held_recovery'); END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.singles_conflict_v1(p_match_id uuid,p_game_second bigint) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_matches s CROSS JOIN public.tournament_doubles_matches d
 JOIN public.tournament_doubles_teams a ON a.id=d.team1_id JOIN public.tournament_doubles_teams b ON b.id=d.team2_id
 LEFT JOIN ace_doubles_review_private.archives ar ON ar.match_id=d.id
 WHERE s.id=p_match_id AND (
 (ARRAY[s.player1_id,s.player2_id]&&ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id]
  AND (d.status='in_progress' OR (d.status='completed' AND ar.settled AND p_game_second<coalesce(ar.settled_game_second,ar.reveal_game_second)+coalesce((SELECT ds.minimum_recovery_minutes FROM public.tournament_doubles_settings ds JOIN public.tournament_editions ed ON ed.tournament_series_id=ds.tournament_series_id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=ed.id WHERE wc.id=d.competition_id),180)*60)))
 OR (s.competition_id=d.competition_id AND s.court_number=d.court_number
  AND (d.status='in_progress' OR (d.status='completed' AND ar.settled AND p_game_second<coalesce(ar.settled_game_second,ar.reveal_game_second)+900)))
 ))
$$;
CREATE FUNCTION public.ace_doubles_watchdog_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE v_quarantine int;
BEGIN
 UPDATE ace_doubles_review_private.jobs SET status='quarantined',lease_token=NULL,lease_until=NULL
 WHERE status='reserved' AND attempts>=3 AND (lease_until IS NULL OR lease_until<=clock_timestamp());
 GET DIAGNOSTICS v_quarantine=ROW_COUNT;
 RETURN jsonb_build_object('quarantined_now',v_quarantine,'quarantined_total',(SELECT count(*) FROM ace_doubles_review_private.jobs WHERE status='quarantined'));
END $$;
CREATE FUNCTION public.ace_doubles_due_settlement_candidate_v1() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce(jsonb_agg(x.match_id ORDER BY x.match_id),'[]'::jsonb) FROM (
 SELECT j.match_id FROM ace_doubles_review_private.jobs j JOIN ace_doubles_review_private.archives a ON a.match_id=j.match_id
 WHERE j.status='stored' AND NOT a.settled AND a.reveal_game_second<=public.current_game_second_v1() ORDER BY j.match_id LIMIT 25
 ) x
$$;
REVOKE ALL ON FUNCTION public.ace_doubles_watchdog_candidate_v1(),public.ace_doubles_due_settlement_candidate_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_watchdog_candidate_v1(),public.ace_doubles_due_settlement_candidate_v1() TO service_role;




-- SOURCE operator-recovery-review.sql

-- N03-H review only, after N03-G; not a migration.
ALTER TABLE ace_doubles_review_private.jobs ADD COLUMN recovery_count int NOT NULL DEFAULT 0 CHECK(recovery_count BETWEEN 0 AND 1);
CREATE TABLE ace_doubles_review_private.recovery_audit(
 request_id uuid PRIMARY KEY,match_id uuid NOT NULL REFERENCES ace_doubles_review_private.jobs(match_id),
 reason text NOT NULL,operator_role text NOT NULL,requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 previous_attempts int NOT NULL, UNIQUE(match_id)
);
ALTER TABLE ace_doubles_review_private.recovery_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.recovery_audit FROM PUBLIC,anon,authenticated,service_role;
-- Read-only operator view. Never returns seeds, tactics, events, or lease credentials.
CREATE FUNCTION ace_doubles_review_private.operator_status_v1() RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT jsonb_build_object('admission_enabled',coalesce((SELECT enabled FROM ace_doubles_review_private.control WHERE id),false),
 'counts',jsonb_build_object('reserved',count(*) FILTER(WHERE j.status='reserved'),'stored',count(*) FILTER(WHERE j.status='stored'),'settled',count(*) FILTER(WHERE j.status='settled'),'quarantined',count(*) FILTER(WHERE j.status='quarantined')),
 'expired_leases',count(*) FILTER(WHERE j.status='reserved' AND j.lease_until<=clock_timestamp()),
 'quarantined',coalesce(jsonb_agg(jsonb_build_object('match_id',j.match_id,'attempts',j.attempts,'recovery_count',j.recovery_count,'match_status',m.status)) FILTER(WHERE j.status='quarantined'),'[]'::jsonb))
 FROM ace_doubles_review_private.jobs j JOIN public.tournament_doubles_matches m ON m.id=j.match_id
$$;
-- Explicit operator-only retry. Caller must be database owner; no public RPC or service role grant.
-- Keep original snapshot and exclusive ownership. A second recovery requires separate investigation.
CREATE FUNCTION ace_doubles_review_private.recover_quarantined_v1(p_match_id uuid,p_request_id uuid,p_reason text) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype;j ace_doubles_review_private.jobs%rowtype;
 a ace_doubles_review_private.recovery_audit%rowtype;ids uuid[];snapshot_ids uuid[];national boolean;
BEGIN
 IF p_request_id IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 500 THEN RAISE EXCEPTION 'Recovery request requires a reason and ID'; END IF;
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 SELECT * INTO a FROM ace_doubles_review_private.recovery_audit WHERE request_id=p_request_id;
 IF FOUND THEN
  IF a.match_id IS DISTINCT FROM p_match_id OR a.reason IS DISTINCT FROM btrim(p_reason) THEN RAISE EXCEPTION 'Recovery request ID already used'; END IF;
  RETURN jsonb_build_object('status','already_rearmed','match_id',p_match_id);
 END IF;
 IF j.status<>'quarantined' OR j.recovery_count<>0 OR j.attempts<3 OR j.lease_token IS NOT NULL OR j.lease_until IS NOT NULL THEN RAISE EXCEPTION 'Job not recoverable'; END IF;
 IF m.status<>'in_progress' OR m.winner_team_id IS NOT NULL OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives WHERE match_id=p_match_id) THEN RAISE EXCEPTION 'Match or archive changed'; END IF;
 IF j.snapshot->>'match_id' IS DISTINCT FROM p_match_id::text OR j.snapshot->'teamIds' IS DISTINCT FROM jsonb_build_array(m.team1_id,m.team2_id) THEN RAISE EXCEPTION 'Snapshot identity mismatch'; END IF;
 SELECT ARRAY[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id] INTO ids FROM public.tournament_doubles_teams t1 CROSS JOIN public.tournament_doubles_teams t2 WHERE t1.id=m.team1_id AND t2.id=m.team2_id AND t1.competition_id=m.competition_id AND t2.competition_id=m.competition_id;
 snapshot_ids:=ARRAY[(j.snapshot#>>'{teams,0,0,id}')::uuid,(j.snapshot#>>'{teams,0,1,id}')::uuid,(j.snapshot#>>'{teams,1,0,id}')::uuid,(j.snapshot#>>'{teams,1,1,id}')::uuid];
 IF ids IS NULL OR ids IS DISTINCT FROM snapshot_ids OR (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 THEN RAISE EXCEPTION 'Participants changed'; END IF;
 national:=m.schedule_reason='national_team' OR EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id);
 IF national AND ((SELECT count(*) FROM public.national_team_fixture_match_slots x WHERE x.engine_doubles_match_id=m.id)<>1 OR NOT EXISTS(
 SELECT 1 FROM public.national_team_fixture_match_slots x JOIN public.national_team_fixtures f ON f.id=x.fixture_id JOIN public.national_team_engine_competitions c ON c.fixture_id=f.id AND c.competition_id=m.competition_id
 WHERE x.engine_doubles_match_id=m.id AND x.status='scheduled' AND x.winner_association_id IS NULL AND f.status IN ('ready','in_progress') AND ARRAY[x.home_player1_id,x.home_player2_id,x.away_player1_id,x.away_player2_id]=ids
 )) THEN RAISE EXCEPTION 'National match no longer eligible'; END IF;
 INSERT INTO ace_doubles_review_private.recovery_audit(request_id,match_id,reason,operator_role,previous_attempts) VALUES(p_request_id,p_match_id,btrim(p_reason),current_user,j.attempts);
 UPDATE ace_doubles_review_private.jobs SET status='reserved',attempts=0,recovery_count=1 WHERE match_id=p_match_id;
 RETURN jsonb_build_object('status','rearmed','match_id',p_match_id);
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.operator_status_v1(),ace_doubles_review_private.recover_quarantined_v1(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;




-- SOURCE model-version-review.sql

-- N03-N isolated version pinning, after N03-H. Not a production migration.
-- Require a drained installation for this protocol change; never guess old job versions.
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs) OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled)
 THEN RAISE EXCEPTION 'Version protocol requires a fresh disabled review installation'; END IF;
END $$;
ALTER TABLE ace_doubles_review_private.control ADD COLUMN profile_model text NOT NULL DEFAULT 'd02-experimental-1' CHECK(profile_model IN ('d02-experimental-1','d02-balance-review-2-moderated'));
ALTER TABLE ace_doubles_review_private.jobs ADD COLUMN profile_model text NOT NULL CHECK(profile_model IN ('d02-experimental-1','d02-balance-review-2-moderated'));
ALTER TABLE ace_doubles_review_private.archives ADD COLUMN profile_model text CHECK(profile_model IN ('d02-experimental-1','d02-balance-review-2-moderated'));
CREATE FUNCTION ace_doubles_review_private.pin_model_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  SELECT profile_model INTO STRICT NEW.profile_model FROM ace_doubles_review_private.control WHERE id FOR SHARE;
 ELSE
  IF NEW.profile_model IS DISTINCT FROM OLD.profile_model THEN RAISE EXCEPTION 'Reserved model is immutable'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER pin_doubles_model BEFORE INSERT OR UPDATE OF profile_model ON ace_doubles_review_private.jobs FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.pin_model_v1();
CREATE FUNCTION public.ace_doubles_claim_versioned_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j jsonb;model text;
BEGIN
 j:=public.ace_doubles_claim_candidate_v1();
 IF j IS NULL THEN RETURN NULL; END IF;
 SELECT profile_model INTO STRICT model FROM ace_doubles_review_private.jobs WHERE match_id=(j->>'match_id')::uuid;
 RETURN j||jsonb_build_object('profile_model',model);
END $$;
CREATE FUNCTION public.ace_doubles_commit_versioned_candidate_v1(p_match_id uuid,p_token uuid,p_profile_model text,p_archive jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;
BEGIN
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF p_profile_model IS DISTINCT FROM j.profile_model THEN RAISE EXCEPTION 'Reserved model mismatch'; END IF;
 res:=public.ace_doubles_commit_candidate_v1(p_match_id,p_token,p_archive);
 UPDATE ace_doubles_review_private.archives SET profile_model=j.profile_model WHERE match_id=p_match_id;
 RETURN res;
END $$;
CREATE FUNCTION ace_doubles_review_private.protect_archive_model_v1() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF OLD.profile_model IS NOT NULL AND NEW.profile_model IS DISTINCT FROM OLD.profile_model THEN RAISE EXCEPTION 'Archived model is immutable'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER protect_doubles_archive_model BEFORE UPDATE OF profile_model ON ace_doubles_review_private.archives FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.protect_archive_model_v1();
REVOKE ALL ON FUNCTION ace_doubles_review_private.pin_model_v1(),ace_doubles_review_private.protect_archive_model_v1(),public.ace_doubles_claim_versioned_candidate_v1(),public.ace_doubles_commit_versioned_candidate_v1(uuid,uuid,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_claim_versioned_candidate_v1(),public.ace_doubles_commit_versioned_candidate_v1(uuid,uuid,text,jsonb) TO service_role;
REVOKE EXECUTE ON FUNCTION public.ace_doubles_claim_candidate_v1(),public.ace_doubles_commit_candidate_v1(uuid,uuid,jsonb) FROM service_role;




-- SOURCE replay-authorization-hardening-review.sql

-- Release review overlay only, after N03-O attachments; no historical archive backfill.
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.archives) THEN
  RAISE EXCEPTION 'Replay authorization upgrade requires empty archives';
 END IF;
END $$;
ALTER TABLE ace_doubles_review_private.archives ADD COLUMN national_fixture_id uuid;
-- A national marker anywhere is sufficient to require national authorization.
CREATE FUNCTION ace_doubles_review_private.is_national_archive_context_v1(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_doubles_matches m
 JOIN public.tournament_doubles_teams a ON a.id=m.team1_id
 JOIN public.tournament_doubles_teams b ON b.id=m.team2_id
 LEFT JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 LEFT JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 LEFT JOIN public.tournament_series ts ON ts.id=e.tournament_series_id
 WHERE m.id=p_match_id AND (
 m.schedule_reason='national_team' OR lower(m.round_label)='national doubles'
 OR a.entry_source='national_team' OR b.entry_source='national_team' OR ts.category_code='national_team'
 OR EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
 OR EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s WHERE s.engine_doubles_match_id=m.id)
 ))
$$;
CREATE FUNCTION ace_doubles_review_private.pin_archive_fixture_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.national_fixture_id IS DISTINCT FROM OLD.national_fixture_id THEN
   RAISE EXCEPTION 'Archived fixture identity is immutable';
  END IF;
  RETURN NEW;
 END IF;
 IF ace_doubles_review_private.is_national_archive_context_v1(NEW.match_id) THEN
  SELECT c.fixture_id INTO STRICT NEW.national_fixture_id
  FROM public.national_team_engine_competitions c
  JOIN public.national_team_fixtures f ON f.id=c.fixture_id
  JOIN public.national_team_fixture_match_slots s ON s.fixture_id=f.id
  WHERE c.competition_id=NEW.competition_id AND s.engine_doubles_match_id=NEW.match_id
  AND s.status='scheduled' AND f.status IN ('ready','in_progress')
  AND s.winner_association_id IS NULL
  AND ARRAY[s.home_player1_id,s.home_player2_id,s.away_player1_id,s.away_player2_id]=NEW.player_ids;
 ELSE
  NEW.national_fixture_id:=NULL;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER pin_doubles_archive_fixture BEFORE INSERT OR UPDATE OF national_fixture_id
 ON ace_doubles_review_private.archives FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.pin_archive_fixture_v1();
CREATE OR REPLACE FUNCTION ace_doubles_review_private.can_view(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
 SELECT 1 FROM ace_doubles_review_private.archives ar
 JOIN public.tournament_doubles_matches m ON m.id=ar.match_id
  AND m.competition_id=ar.competition_id AND m.team1_id=ar.team1_id AND m.team2_id=ar.team2_id
  AND m.winner_team_id=ar.winner_team_id
 JOIN public.tournament_doubles_teams t ON t.id=m.team1_id AND t.competition_id=m.competition_id
 JOIN public.tournament_doubles_teams u ON u.id=m.team2_id AND u.competition_id=m.competition_id AND u.world=t.world
 JOIN public.players p ON p.owner_user_id=auth.uid() AND p.player_type='human' AND p.world=t.world
 WHERE ar.match_id=p_match_id AND ar.settled AND m.status='completed'
 AND ARRAY[t.player1_id,t.player2_id,u.player1_id,u.player2_id]=ar.player_ids
 AND (
 (ar.national_fixture_id IS NULL AND NOT ace_doubles_review_private.is_national_archive_context_v1(m.id))
 OR (ar.national_fixture_id IS NOT NULL AND EXISTS(
 SELECT 1 FROM public.national_team_engine_competitions c
 JOIN public.national_team_fixtures f ON f.id=c.fixture_id
 JOIN public.national_associations a ON a.id IN (f.home_association_id,f.away_association_id) AND a.world=p.world AND a.country_code=p.country_code
 JOIN public.national_association_memberships am ON am.association_id=a.id AND am.player_id=p.id AND am.status='active'
 JOIN public.national_team_fixture_match_slots s ON s.fixture_id=f.id AND s.engine_doubles_match_id=m.id AND s.status='completed'
 WHERE c.competition_id=m.competition_id AND c.fixture_id=ar.national_fixture_id
 AND ARRAY[s.home_player1_id,s.home_player2_id,s.away_player1_id,s.away_player2_id]=ar.player_ids
 AND s.winner_association_id=CASE WHEN ar.winner_team_id=ar.team1_id THEN f.home_association_id ELSE f.away_association_id END
 AND (SELECT count(*) FROM public.national_team_engine_competitions x WHERE x.competition_id=m.competition_id)=1
 AND (SELECT count(*) FROM public.national_team_fixture_match_slots x WHERE x.engine_doubles_match_id=m.id)=1
 ))
 ))
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.is_national_archive_context_v1(uuid),ace_doubles_review_private.pin_archive_fixture_v1(),ace_doubles_review_private.can_view(uuid) FROM PUBLIC,anon,authenticated,service_role;




-- SOURCE worker-heartbeat-review.sql

-- Isolated operational release overlay, after model-version-review.sql.
ALTER TABLE ace_doubles_review_private.control ADD COLUMN worker_seen_at timestamptz, ADD COLUMN worker_paused boolean NOT NULL DEFAULT false;
CREATE FUNCTION public.ace_doubles_worker_heartbeat_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c ace_doubles_review_private.control%rowtype;
BEGIN
 UPDATE ace_doubles_review_private.control SET worker_seen_at=clock_timestamp() WHERE id RETURNING * INTO STRICT c;
 RETURN jsonb_build_object('paused',c.worker_paused,'admission_enabled',c.enabled);
END $$;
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
 IF EXISTS(
 SELECT 1 FROM public.tournament_doubles_matches d JOIN ace_doubles_review_private.archives ar ON ar.match_id=d.id AND ar.settled
 JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id
 WHERE d.id<>m.id AND d.status='completed' AND (
 (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids AND public.current_game_second_v1()<coalesce(ar.settled_game_second,ar.reveal_game_second)+coalesce((SELECT ds.minimum_recovery_minutes FROM public.tournament_doubles_settings ds JOIN public.tournament_editions ed ON ed.tournament_series_id=ds.tournament_series_id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=ed.id WHERE wc.id=d.competition_id),180)*60)
 OR (d.competition_id=m.competition_id AND d.court_number=m.court_number AND public.current_game_second_v1()<coalesce(ar.settled_game_second,ar.reveal_game_second)+900)
 )) THEN RETURN jsonb_build_object('status','held_recovery'); END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 -- Selected candidate matches must wait for a live worker, never fall back.
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE id AND NOT worker_paused AND worker_seen_at>clock_timestamp()-interval '30 seconds') THEN RETURN jsonb_build_object('status','worker_unavailable'); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
-- Pause only prevents fresh claims; stored jobs remain drainable when resumed.
CREATE OR REPLACE FUNCTION public.ace_doubles_claim_versioned_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j jsonb;model text;
BEGIN
 PERFORM 1 FROM ace_doubles_review_private.control WHERE id AND NOT worker_paused FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 j:=public.ace_doubles_claim_candidate_v1();
 IF j IS NULL THEN RETURN NULL; END IF;
 SELECT profile_model INTO STRICT model FROM ace_doubles_review_private.jobs WHERE match_id=(j->>'match_id')::uuid;
 RETURN j||jsonb_build_object('profile_model',model);
END $$;
REVOKE ALL ON FUNCTION public.ace_doubles_worker_heartbeat_candidate_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_worker_heartbeat_candidate_v1() TO service_role;
REVOKE ALL ON FUNCTION ace_doubles_review_private.route_due_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;




-- SOURCE hosted-doubles-ticket-review.sql

-- Isolated hosted-worker candidate. Requires worker-heartbeat-review.sql and pg_net.
-- No cron scheduling or endpoint activation in this file.
CREATE TABLE ace_doubles_review_private.hosted_control(
 id boolean PRIMARY KEY CHECK(id),enabled boolean NOT NULL DEFAULT false,
 endpoint text CHECK(endpoint IS NULL OR endpoint ~ '^https://[a-z0-9]{20}[.]supabase[.]co/functions/v1/ace-doubles-worker-tick$'),
 ticket_hash text,ticket_expires_at timestamptz,
 running_hash text,running_until timestamptz,
 CHECK((ticket_hash IS NULL)=(ticket_expires_at IS NULL)),
 CHECK((running_hash IS NULL)=(running_until IS NULL))
);
INSERT INTO ace_doubles_review_private.hosted_control(id) VALUES(true);
ALTER TABLE ace_doubles_review_private.hosted_control ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.hosted_control FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION ace_doubles_review_private.enqueue_hosted_tick_v1(p_probe boolean DEFAULT false) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE h ace_doubles_review_private.hosted_control%rowtype;c ace_doubles_review_private.control%rowtype;ticket text;request_id bigint;
BEGIN
 SELECT * INTO STRICT h FROM ace_doubles_review_private.hosted_control WHERE id FOR UPDATE;
 IF NOT h.enabled OR h.endpoint IS NULL OR h.running_until>clock_timestamp() OR h.ticket_expires_at>clock_timestamp() THEN RETURN NULL; END IF;
 SELECT * INTO STRICT c FROM ace_doubles_review_private.control WHERE id;
 IF c.worker_paused THEN RETURN NULL; END IF;
 IF p_probe THEN
  IF c.enabled OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status IN ('reserved','stored')) THEN RAISE EXCEPTION 'Hosted probe requires disabled, drained admission'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status IN ('reserved','stored'))
  AND NOT (c.enabled AND EXISTS(SELECT 1 FROM ace_doubles_review_private.selection s JOIN public.tournament_doubles_matches m ON m.id=s.match_id WHERE m.status='scheduled' AND NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=m.id))) THEN RETURN NULL;
 END IF;
 ticket:=encode(extensions.gen_random_bytes(32),'hex');
 UPDATE ace_doubles_review_private.hosted_control SET ticket_hash=encode(sha256(convert_to(ticket,'UTF8')),'hex'),ticket_expires_at=clock_timestamp()+interval '30 seconds',running_hash=NULL,running_until=NULL WHERE id;
 SELECT net.http_post(url:=h.endpoint,headers:=jsonb_build_object('Content-Type','application/json','x-ace-doubles-ticket',ticket),body:='{}'::jsonb,timeout_milliseconds:=90000) INTO request_id;
 RETURN request_id;
END $$;
CREATE FUNCTION public.ace_doubles_hosted_redeem_candidate_v1(p_ticket text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE h ace_doubles_review_private.hosted_control%rowtype;digest text;
BEGIN
 IF p_ticket IS NULL OR p_ticket !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('authorized',false); END IF;
 digest:=encode(sha256(convert_to(p_ticket,'UTF8')),'hex');
 SELECT * INTO STRICT h FROM ace_doubles_review_private.hosted_control WHERE id FOR UPDATE;
 IF NOT h.enabled OR h.ticket_hash IS DISTINCT FROM digest OR h.ticket_expires_at IS NULL OR h.ticket_expires_at<=clock_timestamp()
 OR h.running_until>clock_timestamp() THEN RETURN jsonb_build_object('authorized',false); END IF;
 UPDATE ace_doubles_review_private.hosted_control SET ticket_hash=NULL,ticket_expires_at=NULL,running_hash=digest,running_until=clock_timestamp()+interval '120 seconds' WHERE id;
 RETURN jsonb_build_object('authorized',true);
END $$;
CREATE FUNCTION public.ace_doubles_hosted_release_candidate_v1(p_ticket text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF p_ticket IS NULL OR p_ticket !~ '^[0-9a-f]{64}$' THEN RETURN false; END IF;
 UPDATE ace_doubles_review_private.hosted_control SET running_hash=NULL,running_until=NULL WHERE id AND running_hash=encode(sha256(convert_to(p_ticket,'UTF8')),'hex');
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.enqueue_hosted_tick_v1(boolean),public.ace_doubles_hosted_redeem_candidate_v1(text),public.ace_doubles_hosted_release_candidate_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_hosted_redeem_candidate_v1(text),public.ace_doubles_hosted_release_candidate_v1(text) TO service_role;

-- Preserve deployed career functions and triggers; do not install archived career/equipment fixture functions.
DO $verify$ BEGIN
 IF (SELECT enabled FROM ace_doubles_review_private.control WHERE id) IS DISTINCT FROM false
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.selection)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.hosted_control WHERE enabled OR endpoint IS NOT NULL OR ticket_hash IS NOT NULL OR running_hash IS NOT NULL)
 OR has_schema_privilege('authenticated','ace_doubles_review_private','USAGE') OR has_schema_privilege('anon','ace_doubles_review_private','USAGE')
 OR has_function_privilege('authenticated','public.ace_doubles_claim_versioned_candidate_v1()','EXECUTE')
 OR has_function_privilege('anon','public.ace_doubles_claim_versioned_candidate_v1()','EXECUTE')
 OR NOT has_function_privilege('service_role','public.ace_doubles_claim_versioned_candidate_v1()','EXECUTE')
 OR has_function_privilege('service_role','public.ace_doubles_claim_candidate_v1()','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.get_completed_doubles_replay_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.get_completed_doubles_replay_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','public.ace_doubles_hosted_redeem_candidate_v1(text)','EXECUTE')
 OR has_function_privilege('anon','public.ace_doubles_hosted_redeem_candidate_v1(text)','EXECUTE')
 OR NOT has_function_privilege('service_role','public.ace_doubles_hosted_redeem_candidate_v1(text)','EXECUTE')
 THEN RAISE EXCEPTION 'Additive install privilege or disabled-state contract failed'; END IF;
END $verify$;
