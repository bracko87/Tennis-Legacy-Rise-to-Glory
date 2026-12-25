-- Review only. Does not configure PostgREST or activate any hook.
BEGIN;
CREATE OR REPLACE FUNCTION private.assert_live_api_account_v1()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE claims jsonb; uid uuid;
BEGIN
 claims := coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb;
 IF claims->>'role' IS DISTINCT FROM 'authenticated' THEN RETURN; END IF;
 uid := auth.uid();
 IF uid IS NOT NULL THEN
   IF NOT pg_catalog.pg_try_advisory_xact_lock_shared(pg_catalog.hashtextextended('tennis-retirement:' || uid::text,0)) THEN
     RAISE SQLSTATE 'PT409' USING MESSAGE='Account temporarily unavailable; retry request';
   END IF;
 END IF;
 IF uid IS NULL OR NOT EXISTS(SELECT 1 FROM auth.users WHERE id=uid) THEN
   RAISE SQLSTATE 'PT401' USING MESSAGE='Account no longer available';
 END IF;
END;
$$;
REVOKE ALL ON FUNCTION private.assert_live_api_account_v1() FROM PUBLIC,anon,authenticated,service_role;
-- Activation requires separate review of hook permissions, configuration and API tests.
ROLLBACK;
