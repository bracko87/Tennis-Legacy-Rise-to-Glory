-- Review only; no production installation.
BEGIN;
CREATE OR REPLACE FUNCTION public.record_my_tennis_presence_v1()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'control_center_private', 'pg_temp'
AS $function$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR auth.role() <> 'authenticated' THEN
    RAISE EXCEPTION 'Authenticated player required' USING errcode='42501';
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('tennis-retirement:' || v_user::text,0));
  IF NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id=v_user AND u.deleted_at IS NULL AND (NOT u.is_anonymous OR EXISTS (SELECT 1 FROM control_center_private.tennis_guest_trials_v1 g WHERE g.user_id=u.id AND g.converted_at IS NULL AND g.retired_at IS NULL AND g.expires_at>now()))) THEN RETURN; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.players p
    WHERE p.owner_user_id = v_user AND p.player_type='human' AND p.moderation_status IS DISTINCT FROM 'rejected'
  ) THEN
    RETURN;
  END IF;
  INSERT INTO control_center_private.tennis_active_player_presence_v1
    (user_id,last_activity_at,updated_at)
  VALUES (v_user,now(),now())
  ON CONFLICT (user_id) DO UPDATE
  SET last_activity_at=excluded.last_activity_at,
      updated_at=excluded.updated_at
  WHERE control_center_private.tennis_active_player_presence_v1.last_activity_at < now()-interval '15 seconds';
END;
$function$

ROLLBACK;
