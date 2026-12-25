-- Review migration: test on isolated database first.
BEGIN;
ALTER TABLE public.players ADD COLUMN IF NOT EXISTS registered_retired_at timestamptz;
ALTER TABLE public.players DROP CONSTRAINT players_owner_by_type_check;
ALTER TABLE public.players ADD CONSTRAINT players_owner_by_type_check CHECK (
 (registered_retired_at IS NULL AND (
  (player_type='human' AND owner_user_id IS NOT NULL AND guest_history_erased_at IS NULL)
  OR (player_type='ai' AND owner_user_id IS NULL AND guest_history_erased_at IS NULL)
  OR (player_type='human' AND owner_user_id IS NULL AND guest_history_erased_at IS NOT NULL AND moderation_status='rejected' AND first_name='Retired' AND last_name='Guest' AND image_path IS NULL AND home_city IS NULL)
 ))
 OR (registered_retired_at IS NOT NULL AND player_type='human' AND owner_user_id IS NULL AND guest_history_erased_at IS NULL AND moderation_status='rejected' AND first_name='Retired' AND last_name='Player' AND image_path IS NULL AND home_city IS NULL)
);
-- No existing player is changed. No deletion function or scheduler installed.
-- Before deployment, audit all player selection paths and UPDATE permissions;
-- ensure detached retired players cannot enter tournaments or be reclaimed.
ROLLBACK;
