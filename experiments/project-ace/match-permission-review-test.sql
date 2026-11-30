-- Isolated rehearsal only. No production installation.
BEGIN;
DO $guard$
BEGIN
 IF current_database()<>'ace_review' OR NOT EXISTS(SELECT 1 FROM ace_migration_fixture.guard WHERE marker='ace-disposable-ci-v025') THEN RAISE EXCEPTION 'disposable review required'; END IF;
END $guard$;
CREATE SCHEMA ace_permission_fixture;
CREATE TABLE ace_permission_fixture.tournament_matches(id integer PRIMARY KEY);
CREATE TABLE ace_permission_fixture.tournament_match_sets(id integer PRIMARY KEY);
CREATE TABLE ace_permission_fixture.tournament_match_player_stats(id integer PRIMARY KEY);
GRANT USAGE ON SCHEMA ace_permission_fixture TO authenticated,anon,ace_review_worker;
DO $setup$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['tournament_matches','tournament_match_sets','tournament_match_player_stats'] LOOP
 EXECUTE format('ALTER TABLE ace_permission_fixture.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY authenticated_read ON ace_permission_fixture.%I FOR SELECT TO authenticated USING (true)',t);
 EXECUTE format('GRANT SELECT,TRUNCATE ON ace_permission_fixture.%I TO authenticated',t);
 EXECUTE format('GRANT SELECT,INSERT,UPDATE,DELETE,TRUNCATE ON ace_permission_fixture.%I TO ace_review_worker',t);
 EXECUTE format('CREATE POLICY server_access ON ace_permission_fixture.%I FOR ALL TO ace_review_worker USING (true) WITH CHECK (true)',t);
 EXECUTE format('INSERT INTO ace_permission_fixture.%I VALUES(1)',t);
 END LOOP;
END $setup$;
-- A rollback-only positive control: RLS does not protect against TRUNCATE.
SET LOCAL ROLE authenticated;
SAVEPOINT before_truncate;
TRUNCATE ace_permission_fixture.tournament_matches;
ROLLBACK TO SAVEPOINT before_truncate;
RESET ROLE;
-- Exact scoped correction, mirroring the three observed direct grants.
REVOKE TRUNCATE ON ace_permission_fixture.tournament_matches,ace_permission_fixture.tournament_match_sets,ace_permission_fixture.tournament_match_player_stats FROM authenticated;
SET LOCAL ROLE authenticated;
DO $check$
DECLARE t text; n int;
BEGIN
 FOREACH t IN ARRAY ARRAY['tournament_matches','tournament_match_sets','tournament_match_player_stats'] LOOP
 EXECUTE format('SELECT count(*) FROM ace_permission_fixture.%I',t) INTO n;
 IF n<>1 THEN RAISE EXCEPTION 'read regression'; END IF;
 BEGIN
 EXECUTE format('TRUNCATE ace_permission_fixture.%I',t);
 RAISE EXCEPTION 'unexpected truncate access';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 IF has_any_column_privilege(current_user,'ace_permission_fixture.'||t,'INSERT') OR has_any_column_privilege(current_user,'ace_permission_fixture.'||t,'UPDATE') OR has_table_privilege(current_user,'ace_permission_fixture.'||t,'DELETE,TRUNCATE') THEN RAISE EXCEPTION 'unexpected write grant'; END IF;
 END LOOP;
END $check$;
RESET ROLE;
SET LOCAL ROLE ace_review_worker;
INSERT INTO ace_permission_fixture.tournament_matches VALUES(2);
UPDATE ace_permission_fixture.tournament_matches SET id=3 WHERE id=2;
DELETE FROM ace_permission_fixture.tournament_matches WHERE id=3;
INSERT INTO ace_permission_fixture.tournament_match_sets VALUES(2);
INSERT INTO ace_permission_fixture.tournament_match_player_stats VALUES(2);
RESET ROLE;
DO $verify$
BEGIN
 IF (SELECT count(*) FROM ace_permission_fixture.tournament_matches)<>1 OR (SELECT count(*) FROM ace_permission_fixture.tournament_match_sets)<>2 OR (SELECT count(*) FROM ace_permission_fixture.tournament_match_player_stats)<>2 THEN RAISE EXCEPTION 'server writes failed'; END IF;
 RAISE NOTICE 'PASS authenticated reads preserved, truncate denied, server writes preserved';
END $verify$;
-- Additional negative controls: a direct REVOKE is not sufficient when
-- privileges arrive through PUBLIC, inherited roles or column-level grants.
CREATE ROLE ace_permission_inherited_fixture NOLOGIN;
GRANT ace_permission_inherited_fixture TO authenticated WITH INHERIT TRUE, SET TRUE;
GRANT TRUNCATE ON ace_permission_fixture.tournament_matches TO ace_permission_inherited_fixture;
GRANT TRUNCATE ON ace_permission_fixture.tournament_match_sets TO PUBLIC;
GRANT UPDATE(id) ON ace_permission_fixture.tournament_match_player_stats TO authenticated;
DO $negative$
BEGIN
 IF NOT has_table_privilege('authenticated','ace_permission_fixture.tournament_matches','TRUNCATE') OR NOT has_table_privilege('authenticated','ace_permission_fixture.tournament_match_sets','TRUNCATE') OR NOT has_any_column_privilege('authenticated','ace_permission_fixture.tournament_match_player_stats','UPDATE') THEN
  RAISE EXCEPTION 'effective privilege negative control missing';
 END IF;
 IF NOT has_table_privilege('anon','ace_permission_fixture.tournament_match_sets','TRUNCATE') THEN RAISE EXCEPTION 'PUBLIC privilege control missing'; END IF;
 IF has_table_privilege('authenticated','ace_permission_fixture.tournament_match_player_stats','UPDATE') THEN RAISE EXCEPTION 'column-only control not isolated'; END IF;
 IF NOT pg_has_role('authenticated','ace_permission_inherited_fixture','SET') OR NOT pg_has_role('authenticated','ace_permission_inherited_fixture','USAGE') THEN RAISE EXCEPTION 'membership controls missing'; END IF;
END $negative$;
REVOKE TRUNCATE ON ace_permission_fixture.tournament_matches FROM ace_permission_inherited_fixture;
REVOKE TRUNCATE ON ace_permission_fixture.tournament_match_sets FROM PUBLIC;
REVOKE UPDATE(id) ON ace_permission_fixture.tournament_match_player_stats FROM authenticated;
DO $final$
DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['tournament_matches','tournament_match_sets','tournament_match_player_stats'] LOOP
  IF has_table_privilege('authenticated','ace_permission_fixture.'||t,'TRUNCATE,DELETE') OR has_any_column_privilege('authenticated','ace_permission_fixture.'||t,'INSERT,UPDATE') OR has_table_privilege('anon','ace_permission_fixture.'||t,'TRUNCATE,DELETE') OR has_any_column_privilege('anon','ace_permission_fixture.'||t,'INSERT,UPDATE') THEN RAISE EXCEPTION 'effective client write permission remains'; END IF;
  IF NOT has_table_privilege('authenticated','ace_permission_fixture.'||t,'SELECT') THEN RAISE EXCEPTION 'read access regression'; END IF;
 END LOOP;
 RAISE NOTICE 'PASS direct revoke, RLS truncate positive control, inherited/PUBLIC/column grant negative controls, effective rights and server access preservation';
END $final$;
ROLLBACK;
