-- Local review only. Preserve traffic rows and counters.
BEGIN;
CREATE OR REPLACE FUNCTION private.detach_retired_account_analytics_v1(p_user uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL OR current_database() <> 'tennis_inactivity_test' THEN
   RAISE EXCEPTION 'Local private execution only';
 END IF;
 IF p_user IS NULL THEN RAISE EXCEPTION 'Account required'; END IF;
 UPDATE public.site_analytics_daily_sessions SET user_id=NULL WHERE user_id=p_user;
 UPDATE public.site_analytics_daily_visitors SET user_id=NULL WHERE user_id=p_user;
END;
$$;
REVOKE ALL ON FUNCTION private.detach_retired_account_analytics_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
ROLLBACK;
