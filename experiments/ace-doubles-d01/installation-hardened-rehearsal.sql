\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
\ir installation-guard.sql
\ir installation-baseline-fingerprints.sql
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
CREATE TEMP TABLE ace_preflight AS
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
-- The existing Ace installation must be disabled and empty of live jobs.
DO $ace$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE admission_enabled) OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs) THEN RAISE EXCEPTION 'Ace must be disabled and drained on the local target'; END IF;
END $ace$;
\ir archive-settlement-review.sql
\ir routing-worker-review.sql
\ir snapshot-conflict-review.sql
\ir operations-concurrency-review.sql
\ir operator-recovery-review.sql
\ir model-version-review.sql
\ir scheduler-attachment-review.sql
\ir singles-cross-conflict-attachment-review.sql
\ir national-ace-runtime-review.sql
\ir national-coaching-review.sql
\ir replay-authorization-hardening-review.sql
\ir national-dead-rubber-hardening-review.sql
\ir worker-heartbeat-review.sql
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
ROLLBACK;
-- Verify rollback against the same connection. No successful install is retained.
\ir installation-baseline-fingerprints.sql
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
DO $rollback$ BEGIN
 IF to_regnamespace('ace_doubles_review_private') IS NOT NULL OR to_regprocedure('public.get_completed_doubles_replay_v1(uuid)') IS NOT NULL
 OR to_regprocedure('ace_runtime_private.national_singles_admission_guard_v1(uuid)') IS NOT NULL
 OR to_regprocedure('public.ace_doubles_worker_heartbeat_candidate_v1()') IS NOT NULL
 OR to_regprocedure('public.ace_reconcile_national_fixture_candidate_v1(uuid)') IS NOT NULL
 THEN RAISE EXCEPTION 'Rollback verification failed'; END IF;
END $rollback$;
SELECT 'PASS: rollback-only hardened schema attachment; no matches simulated' AS result;
