-- Account-scoped display setting; existing RLS and grants remain unchanged.
-- No game clock, competition schedules, or timestamps are modified.
ALTER TABLE public.user_interface_preferences_v1
  ADD COLUMN IF NOT EXISTS time_zone text NOT NULL DEFAULT 'auto';

ALTER TABLE public.user_interface_preferences_v1
  ADD CONSTRAINT user_interface_preferences_v1_time_zone_check CHECK (
    CASE WHEN time_zone = 'auto' THEN true
      WHEN length(time_zone) <= 128
        AND (time_zone = 'UTC' OR time_zone ~ '^[A-Za-z_]+(/[A-Za-z0-9_+-]+)+$')
      THEN pg_catalog.timezone(time_zone, timestamptz '2000-01-01 00:00:00+00') IS NOT NULL
      ELSE false
    END
  );
