-- Standalone synthetic regression; no production connection required.
BEGIN;
CREATE TEMP TABLE retirement_fixture (
 player_type text NOT NULL, owner_user_id uuid, guest_history_erased_at timestamptz,
 registered_retired_at timestamptz, moderation_status text NOT NULL,
 first_name text NOT NULL,last_name text NOT NULL,image_path text,home_city text,
 CHECK ((registered_retired_at IS NULL AND (
 (player_type='human' AND owner_user_id IS NOT NULL AND guest_history_erased_at IS NULL)
 OR (player_type='ai' AND owner_user_id IS NULL AND guest_history_erased_at IS NULL)
 OR (player_type='human' AND owner_user_id IS NULL AND guest_history_erased_at IS NOT NULL AND moderation_status='rejected' AND first_name='Retired' AND last_name='Guest' AND image_path IS NULL AND home_city IS NULL)))
 OR (registered_retired_at IS NOT NULL AND player_type='human' AND owner_user_id IS NULL AND guest_history_erased_at IS NULL AND moderation_status='rejected' AND first_name='Retired' AND last_name='Player' AND image_path IS NULL AND home_city IS NULL))
);
INSERT INTO retirement_fixture VALUES
 ('human','00000000-0000-0000-0000-000000000001',NULL,NULL,'approved','Test','Human',NULL,NULL),
 ('ai',NULL,NULL,NULL,'approved','Test','AI',NULL,NULL),
 ('human',NULL,now(),NULL,'rejected','Retired','Guest',NULL,NULL),
 ('human',NULL,NULL,now(),'rejected','Retired','Player',NULL,NULL);
DO $$ BEGIN
 BEGIN
 INSERT INTO retirement_fixture VALUES ('human',NULL,NULL,NULL,'approved','Test','Invalid',NULL,NULL);
 RAISE EXCEPTION 'Invalid detached human accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
 INSERT INTO retirement_fixture VALUES ('ai',NULL,NULL,now(),'rejected','Retired','Player',NULL,NULL);
 RAISE EXCEPTION 'Invalid retired AI accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
SELECT 'PASS: synthetic retirement constraint cases' AS result;
ROLLBACK;
