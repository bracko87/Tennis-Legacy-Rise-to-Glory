-- REVIEW ONLY. This file does not register or activate a cron job.
-- Install only after the disabled Ace runtime and the authenticated Edge Function
-- are independently reviewed. A dedicated random ACE_SCHEDULER_TOKEN must be
-- configured in Edge secrets and in Vault under ace_live_scheduler_token.
-- Never use a frontend token or expose a service role key to the caller.
CREATE FUNCTION ace_runtime_private.enqueue_hosted_tick() RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE secret_value text; request_id bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling'))
    AND NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control c CROSS JOIN ace_runtime_private.live_selection s WHERE c.admission_enabled) THEN
  RETURN NULL;
 END IF;
 SELECT decrypted_secret INTO STRICT secret_value FROM vault.decrypted_secrets WHERE name='ace_live_scheduler_token';
 IF length(secret_value)<32 THEN RAISE EXCEPTION 'Invalid scheduler credential'; END IF;
 SELECT net.http_post(
   url:='https://cwfznmroiqcyhfkfcrow.supabase.co/functions/v1/ace-live-worker-tick',
   headers:=jsonb_build_object('Content-Type','application/json','x-ace-scheduler-token',secret_value),
   body:='{}'::jsonb,timeout_milliseconds:=15000
 ) INTO request_id;
 RETURN request_id;
END;
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.enqueue_hosted_tick() FROM PUBLIC,anon,authenticated,service_role;
-- Future separately approved scheduling command:
-- SELECT cron.schedule('ace-live-worker-tick','2 seconds','SELECT ace_runtime_private.enqueue_hosted_tick()');
-- Stop admissions, drain active jobs, and then unschedule before rollback.
