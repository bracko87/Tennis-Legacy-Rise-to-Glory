-- Isolated review only. No production scheduler.
BEGIN;
CREATE OR REPLACE FUNCTION private.assert_tennis_inactive_removal_v1(p_user uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $$
DECLARE fk record; has_row boolean;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL THEN
  RAISE EXCEPTION 'Private server context required';
 END IF;
 PERFORM 1 FROM auth.users WHERE id=p_user AND is_anonymous IS FALSE FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Registered identity required'; END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_account_inactivity_v1 WHERE user_id=p_user AND NOT auto_manager_protected AND inactivity_days>=60)
 OR EXISTS(SELECT 1 FROM private.tennis_four_auto_accounts_v1 WHERE owner_user_id=p_user AND enabled)
 THEN RAISE EXCEPTION 'Account is not eligible'; END IF;
 IF EXISTS(SELECT 1 FROM storage.objects WHERE owner_id=p_user::text OR owner=p_user)
 OR EXISTS(SELECT 1 FROM public.app_admins WHERE user_id=p_user)
 THEN RAISE EXCEPTION 'Storage or administrator review required'; END IF;
 -- This final guard runs AFTER a separately reviewed retirement/retention
 -- procedure. Every remaining non-Auth foreign key blocks deletion.
 FOR fk IN SELECT c.conrelid,c.conkey,c.confkey,c.confdeltype,n.nspname,r.relname,a.attname col,b.attname parent_col
 FROM pg_constraint c JOIN pg_class r ON r.oid=c.conrelid JOIN pg_namespace n ON n.oid=r.relnamespace
 JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=c.conkey[1]
 JOIN pg_attribute b ON b.attrelid=c.confrelid AND b.attnum=c.confkey[1]
 WHERE c.contype='f' AND c.confrelid='auth.users'::regclass
 LOOP
 IF cardinality(fk.conkey)<>1 OR cardinality(fk.confkey)<>1 OR fk.parent_col<>'id' THEN RAISE EXCEPTION 'Unsupported identity dependency'; END IF;
 IF fk.nspname='auth' AND fk.confdeltype='c' AND fk.relname=ANY(ARRAY['identities','mfa_factors','mfa_recovery_code_sets','oauth_authorizations','oauth_consents','one_time_tokens','sessions','webauthn_challenges','webauthn_credentials']) THEN CONTINUE; END IF;
 EXECUTE format('SELECT EXISTS(SELECT 1 FROM %s WHERE %I=$1)',fk.conrelid::regclass,fk.col) INTO has_row USING p_user;
 IF has_row THEN RAISE EXCEPTION 'Unresolved dependency %.%.%',fk.nspname,fk.relname,fk.col; END IF;
 END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION private.assert_tennis_inactive_removal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
-- This guard does not delete anything. Non-FK references, concurrency,
-- financial retention and retirement execution still require validation.
ROLLBACK;
