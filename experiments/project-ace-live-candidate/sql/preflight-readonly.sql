-- Run only against an explicitly selected target; no mutation.
BEGIN READ ONLY;
WITH expected(name,body_md5) AS (VALUES
 ('get_match_engine_profile_v1','6d4a8f1aa84103dffa42c611681cd6c8'),
 ('calculate_tournament_match_weather_v1','0abaa8d35375dcc378cb9da2038083a7'),
 ('get_match_engine_profile_for_match_v2','0f8b316de83e5557b854c03d2b4f5dab'),
 ('get_player_active_injury_effects_v1','efeb069be3ea165999a690581a20a95f'),
 ('get_effective_match_tactic_internal_v2','f90417670be891e5b7b3cca88c4798d2'),
 ('tournament_match_absolute_day_v2','de0a5e1cc08f287443ec8ff81baf3bcb'),
 ('player_tournament_blocked_by_health_v1','09ca0e4919b5b7cf75712e44079c9b48'),
 ('tournament_match_feeders_ready_v1','39bbd461bbe93c8fba2a449bc6400d7d'),
 ('validate_match_replay_events_v1','0d2cee60cefe662514836870925dc98f'),
 ('prepare_tournament_match_simulation_core_v1','904a8e58ecf0192650a8aab0378e16ee'),
 ('finalize_match_replay_v1','eb77554206a5449f0685a6a9f37cf52e'),
 ('start_due_match_replays_v1','cc315a2d96589a98a2d07e62edef08fc'),
 ('process_match_replay_clock_v1','89c21dfab6a531008143e72d1843f4c2'),
 ('get_tournament_match_replay_v1','bd2c84fcf4f4229dcd013766e4c04a65'),
 ('finalize_due_match_replays_v1','9738b11fff4381b1c4e63668bc97a431')), actual AS (SELECT p.proname,md5(p.prosrc) AS body_md5 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public')
SELECT e.name,e.body_md5,count(a.proname) AS overloads,coalesce(bool_and(a.body_md5=e.body_md5),false) AND count(a.proname)=1 AS exact_match FROM expected e LEFT JOIN actual a ON a.proname=e.name GROUP BY e.name,e.body_md5 ORDER BY e.name;
SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid) AS args,md5(p.prosrc) AS body_md5 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN ('process_due_match_engine_v1','register_tournament_match_simulation_v1','lock_match_simulation_payload_v1','is_national_team_engine_competition_v1','resolve_tournament_travel_no_show_v1');
SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid) args,md5(p.prosrc) body_md5,p.prosecdef,pg_get_userbyid(p.proowner) owner,p.proacl
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','control_center_private') AND (p.prosrc ILIKE '%prepare_tournament_match_simulation_core_v1%' OR p.prosrc ILIKE '%register_tournament_match_simulation_v1%' OR p.prosrc ILIKE '%start_due_match_replays_v1%' OR p.proname IN ('ensure_safe_singles_start_v1','process_due_match_engine_v1','get_game_clock_v1')) ORDER BY n.nspname,p.proname;
SELECT c.relname,t.tgname,pg_get_triggerdef(t.oid),md5(f.prosrc) AS trigger_body_md5 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc f ON f.oid=t.tgfoid WHERE n.nspname='public' AND c.relname IN ('tournament_matches','tournament_match_simulations') AND NOT t.tgisinternal ORDER BY c.relname,t.tgname;
COMMIT;
