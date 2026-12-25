-- Review only: no cron registration, email changes or deletion.
BEGIN;
CREATE OR REPLACE FUNCTION private.run_tennis_inactivity_audit_v1()
RETURNS TABLE(user_id uuid,inactivity_days integer,outcome text)
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE r record;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Private server context required'; END IF;
 FOR r IN SELECT i.user_id,i.inactivity_days FROM private.tennis_account_inactivity_v1 i
 WHERE NOT i.auto_manager_protected AND i.inactivity_days>=60 ORDER BY i.user_id
 LOOP
 RETURN QUERY SELECT r.user_id,r.inactivity_days::integer,private.execute_registered_retirement_v1(r.user_id,false);
 END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION private.run_tennis_inactivity_audit_v1() FROM PUBLIC,anon,authenticated,service_role;
ROLLBACK;
