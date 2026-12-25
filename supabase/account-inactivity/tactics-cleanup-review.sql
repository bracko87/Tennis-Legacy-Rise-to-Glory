BEGIN;
CREATE OR REPLACE FUNCTION private.cleanup_retired_account_tactics_v1(p_user uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE gate text;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL OR current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Local private execution only'; END IF;
 IF p_user IS NULL THEN RAISE EXCEPTION 'Account required'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:' || p_user::text,0)) THEN RAISE EXCEPTION 'Account busy'; END IF;
 gate := private.retire_inactive_registered_v1(p_user,false);
 IF gate IS DISTINCT FROM 'retirement_candidate_requires_dependency_review' THEN RAISE EXCEPTION 'Account not eligible: %',gate; END IF;
 DELETE FROM public.player_doubles_match_tactics WHERE owner_user_id=p_user;
 DELETE FROM public.player_tournament_match_tactics WHERE owner_user_id=p_user;
 DELETE FROM public.player_tournament_preparation_plans WHERE owner_user_id=p_user;
END;
$$;
REVOKE ALL ON FUNCTION private.cleanup_retired_account_tactics_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
ROLLBACK;
