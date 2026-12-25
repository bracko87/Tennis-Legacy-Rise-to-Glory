BEGIN;
CREATE SCHEMA auth;
CREATE SCHEMA private;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT (current_setting('request.jwt.claims',true)::jsonb->>'sub')::uuid $$;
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

DO $$
DECLARE u uuid := '00000000-0000-0000-0000-000000000001';
BEGIN
 INSERT INTO auth.users VALUES(u);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u)::text,true);
 PERFORM private.assert_live_api_account_v1();
 DELETE FROM auth.users WHERE id=u;
 BEGIN
 PERFORM private.assert_live_api_account_v1();
 RAISE EXCEPTION 'Deleted account accepted';
 EXCEPTION WHEN SQLSTATE 'PT401' THEN NULL;
 END;
 PERFORM set_config('request.jwt.claims','{"role":"anon"}',true);
 PERFORM private.assert_live_api_account_v1();
 PERFORM set_config('request.jwt.claims','{"role":"service_role"}',true);
 PERFORM private.assert_live_api_account_v1();
END $$;
SELECT 'PASS: API account guard unit cases' AS result;
ROLLBACK;
