\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Wrong database'; END IF; END $$;
BEGIN;
CREATE TEMP TABLE fixture_users(id uuid PRIMARY KEY);
CREATE TEMP TABLE fixture_players(id uuid PRIMARY KEY,owner_user_id uuid REFERENCES fixture_users ON DELETE CASCADE,first_name text,last_name text,moderation_status text,registered_retired_at timestamptz);
CREATE TEMP TABLE fixture_results(id integer PRIMARY KEY,player_id uuid REFERENCES fixture_players ON DELETE RESTRICT,points integer);
CREATE TEMP TABLE fixture_preferences(user_id uuid REFERENCES fixture_users ON DELETE CASCADE);
CREATE TEMP TABLE fixture_protected(user_id uuid REFERENCES fixture_users ON DELETE RESTRICT);
CREATE FUNCTION pg_temp.retire_fixture(u uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 UPDATE fixture_players SET owner_user_id=NULL,first_name='Retired',last_name='Player',moderation_status='rejected',registered_retired_at=now() WHERE owner_user_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'No career'; END IF;
 DELETE FROM fixture_users WHERE id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'No account'; END IF;
END $$;
DO $$
DECLARE u uuid := '00000000-0000-0000-0000-000000000001'; p uuid := '00000000-0000-0000-0000-000000000002';
BEGIN
 INSERT INTO fixture_users VALUES(u);
 INSERT INTO fixture_players VALUES(p,u,'Test','Player','approved',NULL);
 INSERT INTO fixture_results VALUES(1,p,100);
 INSERT INTO fixture_preferences VALUES(u);
 INSERT INTO fixture_protected VALUES(u);
 BEGIN
 PERFORM pg_temp.retire_fixture(u);
 RAISE EXCEPTION 'Restricted dependency was ignored';
 EXCEPTION WHEN foreign_key_violation OR restrict_violation THEN NULL;
 END;
 IF NOT EXISTS(SELECT 1 FROM fixture_players WHERE id=p AND owner_user_id=u AND moderation_status='approved') THEN RAISE EXCEPTION 'Atomic rollback failed'; END IF;
 DELETE FROM fixture_protected WHERE user_id=u;
 PERFORM pg_temp.retire_fixture(u);
 IF EXISTS(SELECT 1 FROM fixture_users WHERE id=u) THEN RAISE EXCEPTION 'Account remains'; END IF;
 IF EXISTS(SELECT 1 FROM fixture_preferences WHERE user_id=u) THEN RAISE EXCEPTION 'Preferences remain'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fixture_players WHERE id=p AND owner_user_id IS NULL AND registered_retired_at IS NOT NULL AND moderation_status='rejected') THEN RAISE EXCEPTION 'Retirement failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fixture_results WHERE player_id=p AND points=100) THEN RAISE EXCEPTION 'Historical result lost'; END IF;
END $$;
SELECT 'PASS: synthetic atomic retirement and historical preservation' AS result;
ROLLBACK;
