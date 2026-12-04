-- RELEASE REVIEW ONLY. This file is not a Supabase migration and must not run without explicit release authorization.
-- Generated from reviewed combined rehearsal; retains existing completed singles jobs and requires drained runtime.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $release_guard$ BEGIN
 IF current_setting('ace.release_install_authorized',true) IS DISTINCT FROM 'yes' THEN
  RAISE EXCEPTION 'Explicit disabled-install authorization required';
 END IF;
 IF to_regnamespace('ace_doubles_review_private') IS NOT NULL THEN
  RAISE EXCEPTION 'Existing candidate installation; do not reinstall';
 END IF;
 IF to_regprocedure('ace_runtime_private.auto_eligible(uuid)') IS NULL
 OR to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') IS NULL
 OR to_regprocedure('extensions.gen_random_bytes(integer)') IS NULL
 OR NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='ace_runtime_private' AND table_name='live_selection' AND column_name='auto_selected' AND data_type='boolean')
 THEN RAISE EXCEPTION 'Current hosted/automatic singles baseline required'; END IF;
END $release_guard$;
-- Same scheduler lock used by current singles admission and doubles dispatch.
SELECT pg_advisory_xact_lock(171106,20261117);
DO $release_drain$ BEGIN
 PERFORM 1 FROM ace_runtime_private.live_control WHERE id FOR UPDATE NOWAIT;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing existing singles control'; END IF;
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE admission_enabled)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status IS DISTINCT FROM 'complete')
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM public.tournament_doubles_matches WHERE status='in_progress')
 OR EXISTS(SELECT 1 FROM public.national_team_fixtures WHERE status IN ('ready','in_progress'))
 THEN RAISE EXCEPTION 'Disable and drain singles admission, doubles and national fixtures before installation'; END IF;
END $release_drain$;
CREATE TEMP TABLE ace_release_preserved ON COMMIT DROP AS
SELECT (SELECT to_jsonb(c) FROM ace_runtime_private.live_control c WHERE id) AS singles_control,
 (SELECT count(*) FROM ace_runtime_private.live_jobs) AS singles_job_count;

-- SOURCE installation-baseline-fingerprints.sql (reviewed blob 2bab00c4851aea172ac3927434fc9db6ecbe22ca)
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
TABLE ace_preflight;
DO $preflight$ BEGIN
 IF (SELECT sum(checked) FROM ace_preflight) IS DISTINCT FROM 133::bigint OR EXISTS(SELECT 1 FROM ace_preflight WHERE checked<>passed) THEN RAISE EXCEPTION 'Baseline preflight failed'; END IF;
END $preflight$;
-- Existing singles control and completed jobs are retained by the release guard above.

-- SOURCE archive-settlement-review.sql (reviewed blob d96a3aaf047cc05e34d39aee8fe38d8781135d5d)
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


-- SOURCE routing-worker-review.sql (reviewed blob 73fc41814eaffb637ded691b2ef1899d27fd5f28)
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


-- SOURCE snapshot-conflict-review.sql (reviewed blob c0a6ae324c824d758d2b87ea762be62e31c2a228)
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


-- SOURCE operations-concurrency-review.sql (reviewed blob 7aee503eedfe8d58369bbc0861e2c45610264cd0)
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


-- SOURCE operator-recovery-review.sql (reviewed blob 5bb72b29a50354e9ce3452c87140fbfca5de4bd3)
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


-- SOURCE model-version-review.sql (reviewed blob d4fbc533e11740b127c79ebc70fd2a5dd46de43a)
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


-- SOURCE scheduler-attachment-review.sql (reviewed blob 3cb2348677e45e275042776b63edcd484dee1921)
-- REVIEW ONLY: not executed in CI; requires full scheduler acceptance.
-- Revalidate player/court availability at the instant doubles would start.
-- Completed singles duration and prepared live replay occupy the court until
-- their actual scheduled finish. Infeasible doubles are rebooked, not simulated.
CREATE OR REPLACE FUNCTION public.process_due_doubles_matches_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
 m record;
 v_now bigint;
 v_started integer:=0;
 v_held integer:=0;
 v_rebooked integer:=0;
 v_failed integer:=0;
 v_players uuid[];
 v_player uuid;
 v_conflict boolean;
 v_result jsonb;
 v_recovery integer;
 v_main_first_week integer;
 v_main_last_week integer;
BEGIN
 -- Serialize singles and doubles starts in the same database transaction.
 PERFORM pg_advisory_xact_lock(171106,20261117);
 v_now:=public.current_game_second_v1();
 FOR m IN SELECT id FROM public.tournament_doubles_matches
     WHERE status='scheduled' AND scheduled_start_minute IS NULL
       AND team1_id IS NOT NULL AND team2_id IS NOT NULL
     ORDER BY created_at LIMIT 50
 LOOP
   PERFORM public.schedule_doubles_match_v1(m.id);
 END LOOP;

 FOR m IN
   SELECT dm.id,dm.competition_id,dm.scheduled_season_week,dm.scheduled_day,
          dm.scheduled_start_minute,dm.court_number,
          coalesce(dm.estimated_duration_minutes,105) duration_minutes,
          ed.season_number,
          coalesce(ds.minimum_recovery_minutes,60) recovery_minutes,
          t1.player1_id p1,t1.player2_id p2,t2.player1_id p3,t2.player2_id p4
   FROM public.tournament_doubles_matches dm
   JOIN public.tournament_world_competitions wc ON wc.id=dm.competition_id
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
   JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id
   JOIN public.tournament_doubles_teams t1 ON t1.id=dm.team1_id
   JOIN public.tournament_doubles_teams t2 ON t2.id=dm.team2_id
   WHERE dm.status='scheduled' AND dm.team1_id IS NOT NULL AND dm.team2_id IS NOT NULL
      AND dm.scheduled_start_minute IS NOT NULL
      AND public.doubles_match_game_second_v1(dm.id)<=v_now
   ORDER BY public.doubles_match_game_second_v1(dm.id),dm.id LIMIT 25
 LOOP
   v_players:=array[m.p1,m.p2,m.p3,m.p4];
   -- Preserve the deployed main-draw week correction before the routing decision.
   SELECT min(sl.season_week),max(sl.season_week) INTO v_main_first_week,v_main_last_week
   FROM public.tournament_world_competitions wc
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
   WHERE wc.id=m.competition_id AND sl.phase='main_draw';
   IF v_main_first_week IS NOT NULL AND m.scheduled_season_week NOT BETWEEN v_main_first_week AND v_main_last_week THEN
     UPDATE public.tournament_doubles_matches SET scheduled_start_minute=NULL,court_number=NULL,schedule_reason='conflict_pending',updated_at=now() WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1; ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;
   -- A live singles replay is still a real occupied match, regardless of
   -- how far the game clock advanced while the replay was playing.
   IF EXISTS (
     SELECT 1 FROM public.tournament_matches sm
     WHERE sm.status='in_progress'
       AND (
         sm.player1_id=ANY(v_players) OR sm.player2_id=ANY(v_players)
         OR (sm.competition_id=m.competition_id AND sm.court_number=m.court_number)
       )
   ) THEN
     v_held:=v_held+1;
     CONTINUE;
   END IF;

   v_conflict:=false;
   FOREACH v_player IN ARRAY v_players LOOP
     IF v_player IS NULL THEN CONTINUE; END IF;
     IF public.player_match_slot_conflict_v1(
       v_player,m.competition_id,m.season_number,m.scheduled_season_week,
       m.scheduled_day,m.scheduled_start_minute,m.duration_minutes,
       m.recovery_minutes,m.id
     ) THEN
       v_conflict:=true; EXIT;
     END IF;
   END LOOP;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_matches sm
       LEFT JOIN public.tournament_match_simulations sim ON sim.match_id=sm.id
       WHERE sm.competition_id=m.competition_id
         AND sm.court_number=m.court_number
         AND sm.scheduled_season_week=m.scheduled_season_week
         AND sm.scheduled_day=m.scheduled_day
         AND sm.status IN ('scheduled','in_progress','completed')
         AND sm.player1_id IS NOT NULL AND sm.player2_id IS NOT NULL
         AND sm.scheduled_start_minute IS NOT NULL
         AND sm.scheduled_start_minute<=m.scheduled_start_minute
         AND m.scheduled_start_minute <
             sm.scheduled_start_minute+
             coalesce(sm.actual_duration_minutes,
               case when sim.match_id is not null
                 then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
               sm.estimated_duration_minutes,150)+15
      ) INTO v_conflict;
   END IF;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_doubles_matches dm2
       WHERE dm2.competition_id=m.competition_id AND dm2.id<>m.id
         AND dm2.court_number=m.court_number
         AND dm2.scheduled_season_week=m.scheduled_season_week
         AND dm2.scheduled_day=m.scheduled_day
         AND dm2.status IN ('scheduled','completed')
         AND dm2.scheduled_start_minute IS NOT NULL
         AND (dm2.scheduled_start_minute<m.scheduled_start_minute
              OR (dm2.scheduled_start_minute=m.scheduled_start_minute AND dm2.id<m.id))
         AND m.scheduled_start_minute <
              dm2.scheduled_start_minute+
              coalesce(dm2.actual_duration_minutes,dm2.estimated_duration_minutes,105)+15
      ) INTO v_conflict;
   END IF;

   IF v_conflict THEN
     UPDATE public.tournament_doubles_matches
       SET scheduled_start_minute=NULL,court_number=NULL,
           schedule_reason='conflict_pending',updated_at=now()
       WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1;
     ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;

   v_result:=ace_doubles_review_private.route_due_v1(m.id);
   IF v_result->>'status' IN ('reserved','completed') THEN v_started:=v_started+1;
   ELSE v_held:=v_held+1; END IF;
 END LOOP;
 RETURN jsonb_build_object('processed',v_started,'held_live',v_held,
                           'rescheduled',v_rebooked,'no_safe_slot',v_failed);
END;
$function$;

-- This is a background game engine, never a player RPC endpoint.
REVOKE EXECUTE ON FUNCTION public.process_due_doubles_matches_v1()
 FROM PUBLIC,anon,authenticated;


-- SOURCE singles-cross-conflict-attachment-review.sql (reviewed blob 08c3ee88008cb1f23cb75139575c4c8269b71174)
-- REVIEW ONLY: not installed; verify latest deployed function before use.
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

 IF ace_doubles_review_private.singles_conflict_v1(p_match_id,p_game_second) THEN
   RETURN jsonb_build_object('status','blocked','reason','active_or_recovering_doubles');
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


-- SOURCE national-ace-runtime-review.sql (reviewed blob 22ca57b384ba62a7f3fc5a57f6174749bf36bdda)
-- Isolated attachment only. Apply after original Ace runtime installed disabled.
-- Pinned source blob 6da3449dca26ae5233e3f61b84380a01f40d8c16; preserve all existing snapshot gates except replacing blanket national exclusion with nomination validation.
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
CREATE OR REPLACE FUNCTION ace_runtime_private.is_selected(p_match_id uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s CROSS JOIN ace_runtime_private.live_control c JOIN public.tournament_matches m ON m.id=s.match_id WHERE s.match_id=p_match_id AND c.admission_enabled AND ace_runtime_private.national_singles_admission_guard_v1(p_match_id) AND m.scheduled_season_week<51
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() clk WHERE mod(clk.game_total_seconds,31622400::bigint)<359::bigint*86400)
 AND NOT EXISTS(SELECT 1 FROM public.players p LEFT JOIN auth.users u ON u.id=p.owner_user_id WHERE p.id IN (m.player1_id,m.player2_id) AND p.player_type='human' AND u.is_anonymous IS DISTINCT FROM false))
$$;
CREATE OR REPLACE FUNCTION ace_runtime_private.resolve_snapshot(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,ace_runtime_private,pg_temp AS $$
DECLARE m record; p uuid; day_abs integer; w jsonb; b jsonb; support jsonb; injury jsonb; hand text; ps jsonb:='[]'; snap jsonb;
BEGIN
 SELECT tm.*,wc.world,wc.status AS competition_status,ts.surface,ts.category_code INTO m
 FROM public.tournament_matches tm JOIN public.tournament_world_competitions wc ON wc.id=tm.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE tm.id=p_match_id;
 IF NOT FOUND OR m.status<>'scheduled' OR m.competition_status IN ('completed','canceled') OR m.player1_id IS NULL OR m.player2_id IS NULL OR m.player1_id=m.player2_id OR NOT ace_runtime_private.national_singles_admission_guard_v1(p_match_id) OR NOT public.tournament_match_feeders_ready_v1(p_match_id) THEN RAISE EXCEPTION 'Shadow match not eligible'; END IF;
 day_abs:=public.tournament_match_absolute_day_v2(p_match_id);
 IF day_abs IS NULL THEN RAISE EXCEPTION 'Match calendar unavailable'; END IF;
 w:=public.calculate_tournament_match_weather_v1(p_match_id);
 FOREACH p IN ARRAY ARRAY[m.player1_id,m.player2_id] LOOP
  IF public.player_tournament_blocked_by_health_v1(p,day_abs) THEN RAISE EXCEPTION 'Medical walkover: excluded from shadow scoring'; END IF;
  SELECT playing_hand INTO STRICT hand FROM public.players WHERE id=p;
  b:=public.get_match_engine_profile_v1(p,m.surface);
  support:=public.get_match_engine_profile_for_match_v2(p,m.surface,p_match_id);
  injury:=public.get_player_active_injury_effects_v1(p,day_abs);
  IF injury->>'can_compete' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Medical clearance unavailable'; END IF;
  -- Deliberately discard the already-adjusted Legacy ratings and all user IDs.
  ps:=ps||jsonb_build_array(jsonb_build_object('player_id',p,'base',b,'support',jsonb_build_object('player_id',support->'player_id','equipment_support',support->'equipment_support','equipment_missing',support->'equipment_missing','staff_support',support->'staff_support'),'injury',injury,'hand',hand,'tactics',public.get_effective_match_tactic_internal_v2(p,p_match_id)));
 END LOOP;
 snap:=jsonb_build_object('schema','ace-production-input-v1','match_id',p_match_id,'world',m.world,'surface',m.surface,'category',m.category_code,'seed',('x'||substr(md5(p_match_id::text||':ace-live-v1'),1,8))::bit(32)::bigint,'weather',w,'players',ps);
 RETURN snap;
END;$$;
REVOKE ALL ON FUNCTION ace_runtime_private.is_selected(uuid),ace_runtime_private.resolve_snapshot(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- N03-K: preserve selected national routing while nomination guard holds.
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
  -- Explicitly selected national matches must not fall through to Legacy merely
  -- because their nominations are incomplete or invalid.
  if exists(select 1 from ace_runtime_private.live_selection s cross join ace_runtime_private.live_control c where s.match_id=p_match_id and c.admission_enabled)
     and not ace_runtime_private.national_singles_admission_guard_v1(p_match_id) then
    return jsonb_build_object('status','ace_national_lineup_wait','match_id',p_match_id);
  end if;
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


-- SOURCE national-auto-selection-compatibility-review.sql (reviewed blob 2e26a42dd073763786a7ff88f6c703cc40109d55)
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


-- SOURCE national-coaching-review.sql (reviewed blob 4f7c3c7376b009c7b5b279b82608a83b6b4c9fc4)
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


-- SOURCE replay-authorization-hardening-review.sql (reviewed blob 426faebb6ec7eefe73d78773087e84c363e7349a)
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


-- SOURCE national-dead-rubber-hardening-review.sql (reviewed blob 0ac1405ae01b356c40c7f033cc96d39ebe32c072)
-- Isolated release review, not a production migration.
-- Exact repository national finalizer/cancellation source, with targeted concurrency guards.
create or replace function public.finalize_national_fixture_result_v1(
  p_fixture_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  w public.national_team_windows%rowtype;
  v_home integer;
  v_away integer;
  v_played integer;
  v_winner uuid;
  v_day integer:=public.national_team_current_abs_day_v1();
begin
  select * into f from public.national_team_fixtures where id=p_fixture_id for update;
  if not found or f.completed_game_day is not null then return; end if;

  select
    count(*) filter(where winner_association_id=f.home_association_id),
    count(*) filter(where winner_association_id=f.away_association_id),
    count(*) filter(where status in ('completed','walkover','cancelled_dead_rubber'))
  into v_home,v_away,v_played
  from public.national_team_fixture_match_slots
  where fixture_id=f.id;

  if v_home<3 and v_away<3 and v_played<5 then return; end if;
  -- Never close a tie while another rubber still needs to finish or be cancelled.
  if exists(select 1 from public.national_team_fixture_match_slots
    where fixture_id=f.id and status in ('pending','scheduled')) then return; end if;

  if v_home=v_away then return; end if;
  v_winner:=case when v_home>v_away then f.home_association_id else f.away_association_id end;

  update public.national_team_fixtures
  set status='completed',
      home_match_wins=v_home,
      away_match_wins=v_away,
      winner_association_id=v_winner,
      completion_reason=coalesce(completion_reason,'played'),
      completed_game_day=v_day,
      updated_at=now()
  where id=f.id;

  if f.division_id is not null then
    select * into w from public.national_team_windows where id=f.window_id;

    insert into public.national_team_division_standings(
      division_id,season_number,association_id,
      ties_played,ties_won,ties_lost,matches_won,matches_lost,standings_points
    )
    values(
      f.division_id,w.season_number,f.home_association_id,
      1,case when v_winner=f.home_association_id then 1 else 0 end,
      case when v_winner=f.away_association_id then 1 else 0 end,
      v_home,v_away,case when v_winner=f.home_association_id then 2 else 0 end
    )
    on conflict(division_id,season_number,association_id) do update
    set ties_played=public.national_team_division_standings.ties_played+1,
        ties_won=public.national_team_division_standings.ties_won+excluded.ties_won,
        ties_lost=public.national_team_division_standings.ties_lost+excluded.ties_lost,
        matches_won=public.national_team_division_standings.matches_won+excluded.matches_won,
        matches_lost=public.national_team_division_standings.matches_lost+excluded.matches_lost,
        standings_points=public.national_team_division_standings.standings_points+excluded.standings_points,
        updated_at=now();

    insert into public.national_team_division_standings(
      division_id,season_number,association_id,
      ties_played,ties_won,ties_lost,matches_won,matches_lost,standings_points
    )
    values(
      f.division_id,w.season_number,f.away_association_id,
      1,case when v_winner=f.away_association_id then 1 else 0 end,
      case when v_winner=f.home_association_id then 1 else 0 end,
      v_away,v_home,case when v_winner=f.away_association_id then 2 else 0 end
    )
    on conflict(division_id,season_number,association_id) do update
    set ties_played=public.national_team_division_standings.ties_played+1,
        ties_won=public.national_team_division_standings.ties_won+excluded.ties_won,
        ties_lost=public.national_team_division_standings.ties_lost+excluded.ties_lost,
        matches_won=public.national_team_division_standings.matches_won+excluded.matches_won,
        matches_lost=public.national_team_division_standings.matches_lost+excluded.matches_lost,
        standings_points=public.national_team_division_standings.standings_points+excluded.standings_points,
        updated_at=now();
  end if;

  perform public.national_team_record_event_v1(
    f.home_association_id,
    'national_fixture_completed',
    jsonb_build_object(
      'fixture_id',f.id,
      'opponent_association_id',f.away_association_id,
      'home_match_wins',v_home,
      'away_match_wins',v_away,
      'winner_association_id',v_winner
    ),
    (select season_number from public.national_team_windows where id=f.window_id)
  );

  perform public.national_team_record_event_v1(
    f.away_association_id,
    'national_fixture_completed',
    jsonb_build_object(
      'fixture_id',f.id,
      'opponent_association_id',f.home_association_id,
      'home_match_wins',v_home,
      'away_match_wins',v_away,
      'winner_association_id',v_winner
    ),
    (select season_number from public.national_team_windows where id=f.window_id)
  );
end;
$$;

create or replace function public.cancel_national_dead_rubbers_v1(
  p_fixture_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  fmt public.national_team_fixture_formats%rowtype;
  v_home integer;
  v_away integer;
  s record;
  v_count integer:=0;
  v_engine_status text;
begin
  select * into f from public.national_team_fixtures where id=p_fixture_id for update;
  if not found or f.status not in ('ready','in_progress') then return 0; end if;
  select * into fmt from public.national_team_fixture_formats where code=f.format_code;

  select
    count(*) filter(where winner_association_id=f.home_association_id),
    count(*) filter(where winner_association_id=f.away_association_id)
  into v_home,v_away
  from public.national_team_fixture_match_slots
  where fixture_id=f.id and status in ('completed','walkover');

  if fmt.code is null or greatest(v_home,v_away)<fmt.matches_to_win or not fmt.allow_dead_rubber_cancel then
    return 0;
  end if;

  for s in
    select *
    from public.national_team_fixture_match_slots
    where fixture_id=f.id and status='scheduled'
    order by slot_order
    for update skip locked
  loop
    -- Completion takes the engine row first. Never wait for another engine
    -- row while holding its fixture/slot lock; reconciliation can retry.
    if s.discipline='singles' and s.engine_match_id is not null and s.engine_doubles_match_id is null then
      select status into v_engine_status from public.tournament_matches
        where id=s.engine_match_id for update skip locked;
      if not found or v_engine_status is distinct from 'scheduled' then continue; end if;
      update public.tournament_matches
      set status='cancelled', completed_at=now(), updated_at=now()
      where id=s.engine_match_id and status='scheduled';
      if not found then continue; end if;
    elsif s.discipline='doubles' and s.engine_doubles_match_id is not null and s.engine_match_id is null then
      select status into v_engine_status from public.tournament_doubles_matches
        where id=s.engine_doubles_match_id for update skip locked;
      if not found or v_engine_status is distinct from 'scheduled' then continue; end if;
      update public.tournament_doubles_matches
      set status='cancelled',completion_reason='national_dead_rubber',completed_at=now(),updated_at=now()
      where id=s.engine_doubles_match_id and status='scheduled';
      if not found then continue; end if;
    else
      -- Inconsistent or missing engine mapping: do not invent a cancellation.
      continue;
    end if;
    update public.national_team_fixture_match_slots
    set status='cancelled_dead_rubber',updated_at=now()
    where id=s.id and status='scheduled';
    if not found then raise exception 'National slot changed during cancellation'; end if;

    v_count:=v_count+1;
  end loop;

  perform public.finalize_national_fixture_result_v1(f.id);
  return v_count;
end;
$$;

-- Explicit service-only retry for a fixture whose scheduled engine row was busy.
-- No automatic scheduling is installed by this review.
CREATE FUNCTION public.ace_reconcile_national_fixture_candidate_v1(p_fixture_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 RETURN public.cancel_national_dead_rubbers_v1(p_fixture_id);
END $$;
REVOKE ALL ON FUNCTION public.ace_reconcile_national_fixture_candidate_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_reconcile_national_fixture_candidate_v1(uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.cancel_national_dead_rubbers_v1(uuid), public.finalize_national_fixture_result_v1(uuid) FROM PUBLIC,anon,authenticated;


-- SOURCE worker-heartbeat-review.sql (reviewed blob ad0118c4276f2f8f9b962b12b7c6fddb89d627f9)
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


-- SOURCE hosted-doubles-ticket-review.sql (reviewed blob 47a55927ef7465746cc51f420fce67e1ea07c325)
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
DO $post$ BEGIN
 IF (SELECT enabled FROM ace_doubles_review_private.control WHERE id) IS DISTINCT FROM false
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives)
 OR EXISTS(SELECT 1 FROM ace_doubles_review_private.selection)
 THEN RAISE EXCEPTION 'Candidate not empty and disabled'; END IF;
 IF has_schema_privilege('authenticated','ace_doubles_review_private','USAGE') OR has_schema_privilege('anon','ace_doubles_review_private','USAGE')
 OR has_function_privilege('authenticated','public.ace_doubles_claim_versioned_candidate_v1()','EXECUTE')
 OR has_function_privilege('anon','public.ace_doubles_claim_versioned_candidate_v1()','EXECUTE')
 OR NOT has_function_privilege('service_role','public.ace_doubles_claim_versioned_candidate_v1()','EXECUTE')
 OR has_function_privilege('service_role','public.ace_doubles_claim_candidate_v1()','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.get_completed_doubles_replay_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.get_completed_doubles_replay_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Candidate privilege contract failed'; END IF;
END $post$;
DO $hardened$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE worker_seen_at IS NOT NULL OR worker_paused OR enabled)
 OR NOT has_function_privilege('service_role','public.ace_doubles_worker_heartbeat_candidate_v1()','EXECUTE')
 OR has_function_privilege('authenticated','public.ace_doubles_worker_heartbeat_candidate_v1()','EXECUTE')
 OR has_function_privilege('anon','public.ace_doubles_worker_heartbeat_candidate_v1()','EXECUTE')
 OR NOT has_function_privilege('service_role','public.ace_reconcile_national_fixture_candidate_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','public.ace_reconcile_national_fixture_candidate_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.ace_reconcile_national_fixture_candidate_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','public.cancel_national_dead_rubbers_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.finalize_national_fixture_result_v1(uuid)','EXECUTE')
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid='ace_doubles_review_private.archives'::regclass AND tgname='pin_doubles_archive_fixture' AND tgenabled IN ('O','A'))
 THEN RAISE EXCEPTION 'Hardened candidate privilege or state contract failed'; END IF;
END $hardened$;
DO $preserved$ BEGIN
 IF (SELECT singles_control FROM ace_release_preserved) IS DISTINCT FROM (SELECT to_jsonb(c) FROM ace_runtime_private.live_control c WHERE id)
 OR (SELECT singles_job_count FROM ace_release_preserved) IS DISTINCT FROM (SELECT count(*) FROM ace_runtime_private.live_jobs)
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='ace_runtime_private.auto_eligible(uuid)'::regprocedure)) IS DISTINCT FROM 'af27995b450261af5791516eeb14ee5f'
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='ace_runtime_private.auto_select_tick()'::regprocedure)) IS DISTINCT FROM '8684929c3169069f16947956f48def73'
 OR md5((SELECT prosrc FROM pg_proc WHERE oid='ace_runtime_private.enqueue_hosted_tick(boolean)'::regprocedure)) IS DISTINCT FROM '7ea5ed8c4fa360a532e745484fc3c751'
 THEN RAISE EXCEPTION 'Existing singles state or automation changed'; END IF;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.hosted_control WHERE enabled OR endpoint IS NOT NULL OR ticket_hash IS NOT NULL OR running_hash IS NOT NULL)
 OR NOT has_function_privilege('service_role','public.ace_doubles_hosted_redeem_candidate_v1(text)','EXECUTE')
 OR NOT has_function_privilege('service_role','public.ace_doubles_hosted_release_candidate_v1(text)','EXECUTE')
 OR has_function_privilege('authenticated','public.ace_doubles_hosted_redeem_candidate_v1(text)','EXECUTE')
 OR has_function_privilege('anon','public.ace_doubles_hosted_redeem_candidate_v1(text)','EXECUTE')
 OR has_function_privilege('authenticated','public.ace_doubles_hosted_release_candidate_v1(text)','EXECUTE')
 OR has_function_privilege('anon','public.ace_doubles_hosted_release_candidate_v1(text)','EXECUTE')
 THEN RAISE EXCEPTION 'Hosted control or grants are unsafe'; END IF;
END $preserved$;
-- No cron schedule, endpoint configuration, selection or admission activation.
-- This artifact ends in rollback intentionally. A separate approved installation migration must replace this final rollback with a commit.
ROLLBACK;
