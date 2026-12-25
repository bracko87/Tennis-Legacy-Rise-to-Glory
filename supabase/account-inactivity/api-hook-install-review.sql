-- REVIEW ONLY. External PostgREST configuration and live API tests required.
BEGIN;
CREATE SCHEMA tennis_retirement_api_private;
REVOKE ALL ON SCHEMA tennis_retirement_api_private FROM PUBLIC;
CREATE OR REPLACE FUNCTION tennis_retirement_api_private.assert_live_api_account_v1()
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
REVOKE ALL ON FUNCTION tennis_retirement_api_private.assert_live_api_account_v1() FROM PUBLIC,anon,authenticated,service_role;

GRANT USAGE ON SCHEMA tennis_retirement_api_private TO anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION tennis_retirement_api_private.assert_live_api_account_v1() TO anon,authenticated,service_role;
ALTER ROLE authenticator SET pgrst.db_pre_request = 'tennis_retirement_api_private.assert_live_api_account_v1';
-- Do not reload or commit during review.
ROLLBACK;
-- Proposed rollback after an approved installation: restore prior hook setting
-- (RESET only if no prior setting), revoke newly added grants only, reload config.
-- Never revoke pre-existing schema grants.
