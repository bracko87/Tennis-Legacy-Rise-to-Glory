-- Read-only inventory, not proof of vulnerability. Review policy helpers and RPCs separately.
SELECT schemaname,tablename,policyname,cmd FROM pg_policies WHERE schemaname='public' AND (coalesce(qual,'')||coalesce(with_check,'')) ~* 'auth\.(uid|jwt)\(' ORDER BY tablename,policyname;
SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid) AS arguments FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.prosecdef AND p.prokind='f' AND p.prosrc ~* 'auth\.(uid|jwt)\(' ORDER BY 1,2;
