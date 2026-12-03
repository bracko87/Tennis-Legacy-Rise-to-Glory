-- Isolated hosted-worker candidate. Requires worker-heartbeat-review.sql and pg_net.
-- No cron scheduling or endpoint activation in this file.
CREATE TABLE ace_doubles_review_private.hosted_control(
 id boolean PRIMARY KEY CHECK(id),enabled boolean NOT NULL DEFAULT false,
 endpoint text CHECK(endpoint IS NULL OR endpoint ~ '^https://[a-z0-9]{20}[.]supabase[.]co/functions/v1/ace-doubles-worker-tick$'),
 ticket_hash text,ticket_expires_at timestamptz,
 running_hash text,running_until timestamptz,
 CHECK((ticket_hash IS NULL)=(ticket_expires_at IS NULL)),
 CHECK((running_hash IS NULL)=(running_until IS NULL))
);
INSERT INTO ace_doubles_review_private.hosted_control(id) VALUES(true);
ALTER TABLE ace_doubles_review_private.hosted_control ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.hosted_control FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION ace_doubles_review_private.enqueue_hosted_tick_v1(p_probe boolean DEFAULT false) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE h ace_doubles_review_private.hosted_control%rowtype;c ace_doubles_review_private.control%rowtype;ticket text;request_id bigint;
BEGIN
 SELECT * INTO STRICT h FROM ace_doubles_review_private.hosted_control WHERE id FOR UPDATE;
 IF NOT h.enabled OR h.endpoint IS NULL OR h.running_until>clock_timestamp() OR h.ticket_expires_at>clock_timestamp() THEN RETURN NULL; END IF;
 SELECT * INTO STRICT c FROM ace_doubles_review_private.control WHERE id;
 IF c.worker_paused THEN RETURN NULL; END IF;
 IF p_probe THEN
  IF c.enabled OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status IN ('reserved','stored')) THEN RAISE EXCEPTION 'Hosted probe requires disabled, drained admission'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status IN ('reserved','stored'))
  AND NOT (c.enabled AND EXISTS(SELECT 1 FROM ace_doubles_review_private.selection s JOIN public.tournament_doubles_matches m ON m.id=s.match_id WHERE m.status='scheduled' AND NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=m.id))) THEN RETURN NULL;
 END IF;
 ticket:=encode(extensions.gen_random_bytes(32),'hex');
 UPDATE ace_doubles_review_private.hosted_control SET ticket_hash=encode(sha256(convert_to(ticket,'UTF8')),'hex'),ticket_expires_at=clock_timestamp()+interval '30 seconds',running_hash=NULL,running_until=NULL WHERE id;
 SELECT net.http_post(url:=h.endpoint,headers:=jsonb_build_object('Content-Type','application/json','x-ace-doubles-ticket',ticket),body:='{}'::jsonb,timeout_milliseconds:=90000) INTO request_id;
 RETURN request_id;
END $$;
CREATE FUNCTION public.ace_doubles_hosted_redeem_candidate_v1(p_ticket text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE h ace_doubles_review_private.hosted_control%rowtype;digest text;
BEGIN
 IF p_ticket IS NULL OR p_ticket !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('authorized',false); END IF;
 digest:=encode(sha256(convert_to(p_ticket,'UTF8')),'hex');
 SELECT * INTO STRICT h FROM ace_doubles_review_private.hosted_control WHERE id FOR UPDATE;
 IF NOT h.enabled OR h.ticket_hash IS DISTINCT FROM digest OR h.ticket_expires_at IS NULL OR h.ticket_expires_at<=clock_timestamp()
 OR h.running_until>clock_timestamp() THEN RETURN jsonb_build_object('authorized',false); END IF;
 UPDATE ace_doubles_review_private.hosted_control SET ticket_hash=NULL,ticket_expires_at=NULL,running_hash=digest,running_until=clock_timestamp()+interval '120 seconds' WHERE id;
 RETURN jsonb_build_object('authorized',true);
END $$;
CREATE FUNCTION public.ace_doubles_hosted_release_candidate_v1(p_ticket text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF p_ticket IS NULL OR p_ticket !~ '^[0-9a-f]{64}$' THEN RETURN false; END IF;
 UPDATE ace_doubles_review_private.hosted_control SET running_hash=NULL,running_until=NULL WHERE id AND running_hash=encode(sha256(convert_to(p_ticket,'UTF8')),'hex');
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.enqueue_hosted_tick_v1(boolean),public.ace_doubles_hosted_redeem_candidate_v1(text),public.ace_doubles_hosted_release_candidate_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_hosted_redeem_candidate_v1(text),public.ace_doubles_hosted_release_candidate_v1(text) TO service_role;
