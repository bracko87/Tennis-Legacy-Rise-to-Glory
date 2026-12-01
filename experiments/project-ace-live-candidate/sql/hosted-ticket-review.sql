-- Hosted scheduler capability: single-use, short-lived and scoped to one
-- existing due-work claim. No permanent scheduler credential traverses pg_net.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $gate$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE admission_enabled)
    OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete') THEN
   RAISE EXCEPTION 'Install hosted ticket transport only with admission disabled and no active jobs';
 END IF;
END $gate$;
CREATE TABLE ace_runtime_private.hosted_tick_tickets(
 ticket_hash text PRIMARY KEY CHECK(ticket_hash ~ '^[0-9a-f]{64}$'),
 expires_at timestamptz NOT NULL,
 probe boolean NOT NULL
);
ALTER TABLE ace_runtime_private.hosted_tick_tickets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_runtime_private.hosted_tick_tickets FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION ace_runtime_private.enqueue_hosted_tick(p_probe boolean DEFAULT false) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE ticket text; request_id bigint; control ace_runtime_private.live_control%rowtype;
BEGIN
 -- Limit outstanding capabilities to one; do not hold match or control row locks
 -- while the asynchronous network worker is running.
 IF NOT pg_try_advisory_xact_lock(171106,20261201) THEN RETURN NULL; END IF;
 SELECT * INTO STRICT control FROM ace_runtime_private.live_control WHERE id;
 IF p_probe IS TRUE THEN
   IF control.admission_enabled OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
      OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection) THEN
     RAISE EXCEPTION 'Hosted probe requires a completely idle, disabled runtime';
   END IF;
 ELSE
   IF control.worker_paused THEN RETURN NULL; END IF;
   IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling'))
      AND NOT (control.admission_enabled AND EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)) THEN
     RETURN NULL;
   END IF;
   IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status='active'
       AND clock_paused_at IS NULL AND next_at<=clock_timestamp()
       AND (lease_until IS NULL OR lease_until<=clock_timestamp()))
      AND control.worker_seen_at>clock_timestamp()-interval '15 seconds' THEN RETURN NULL; END IF;
 END IF;
 DELETE FROM ace_runtime_private.hosted_tick_tickets WHERE expires_at<=clock_timestamp();
 IF EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets) THEN RETURN NULL; END IF;
 ticket:=encode(extensions.gen_random_bytes(32),'hex');
 INSERT INTO ace_runtime_private.hosted_tick_tickets(ticket_hash,expires_at,probe)
 VALUES(encode(extensions.digest(ticket,'sha256'),'hex'),clock_timestamp()+interval '30 seconds',p_probe IS TRUE);
 SELECT net.http_post(
   url:='https://cwfznmroiqcyhfkfcrow.supabase.co/functions/v1/ace-live-worker-tick',
   headers:=jsonb_build_object('Content-Type','application/json','x-ace-tick-ticket',ticket),
   body:='{}'::jsonb,timeout_milliseconds:=15000
 ) INTO request_id;
 RETURN request_id;
END;$$;

CREATE FUNCTION public.ace_live_hosted_claim_v1(p_ticket text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE is_probe boolean; job jsonb;
BEGIN
 IF p_ticket IS NULL OR length(p_ticket)<>64 OR p_ticket !~ '^[0-9a-f]{64}$' THEN
   RETURN jsonb_build_object('authorized',false);
 END IF;
 DELETE FROM ace_runtime_private.hosted_tick_tickets
 WHERE ticket_hash=encode(extensions.digest(p_ticket,'sha256'),'hex')
   AND expires_at>clock_timestamp()
 RETURNING probe INTO is_probe;
 IF NOT FOUND THEN RETURN jsonb_build_object('authorized',false); END IF;
 IF is_probe AND (EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE admission_enabled)
     OR EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status<>'complete')
     OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)) THEN
   RETURN jsonb_build_object('authorized',false);
 END IF;
 job:=public.ace_live_claim_v1();
 RETURN jsonb_build_object('authorized',true,'job',job);
END;$$;
REVOKE ALL ON FUNCTION ace_runtime_private.enqueue_hosted_tick(boolean),public.ace_live_hosted_claim_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_live_hosted_claim_v1(text) TO service_role;
-- Do not schedule cron or enable admission in this migration.
COMMIT;
