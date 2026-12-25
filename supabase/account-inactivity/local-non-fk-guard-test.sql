BEGIN;
CREATE SCHEMA auth;
CREATE SCHEMA private;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT NULL::uuid $$;
CREATE TABLE public.fixture_unmanaged_reference(account uuid);
CREATE OR REPLACE FUNCTION private.find_unmanaged_account_reference_v1(p_user uuid)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE r record; hit boolean;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Private server context required'; END IF;
 FOR r IN SELECT n.nspname AS ns,c.relname AS tbl,a.attname AS col
 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','private','control_center_private','tennis_vote_private')
 AND c.relkind IN ('r','p') AND a.attnum>0 AND NOT a.attisdropped AND a.atttypid='uuid'::regtype
 AND NOT EXISTS(SELECT 1 FROM pg_constraint k WHERE k.conrelid=c.oid AND k.contype='f' AND a.attnum=ANY(k.conkey))
 ORDER BY 1,2,3
 LOOP
 EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I WHERE %I=$1)',r.ns,r.tbl,r.col) INTO hit USING p_user;
 IF hit THEN RETURN format('unmanaged_reference:%s.%s.%s',r.ns,r.tbl,r.col); END IF;
 END LOOP;
 RETURN NULL;
END;
$$;

DO $$
DECLARE u uuid := '00000000-0000-0000-0000-000000000001';
BEGIN
 IF private.find_unmanaged_account_reference_v1(u) IS NOT NULL THEN RAISE EXCEPTION 'Unexpected reference'; END IF;
 INSERT INTO public.fixture_unmanaged_reference VALUES(u);
 IF private.find_unmanaged_account_reference_v1(u) IS DISTINCT FROM 'unmanaged_reference:public.fixture_unmanaged_reference.account' THEN RAISE EXCEPTION 'Missing unmanaged reference'; END IF;
END $$;
SELECT 'PASS: unmanaged UUID reference guard' AS result;
ROLLBACK;
