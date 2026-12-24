-- Review only. Do not schedule until relay and delivery tests pass.
BEGIN;
ALTER TABLE private.tennis_inactivity_email_queue_v1
 ADD COLUMN IF NOT EXISTS claim_until timestamptz,
 ADD COLUMN IF NOT EXISTS claim_token uuid,
 ADD COLUMN IF NOT EXISTS attempts integer NOT NULL DEFAULT 0;
CREATE OR REPLACE FUNCTION public.claim_tennis_inactivity_emails_v1()
RETURNS TABLE(job_id bigint, token uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, private AS $$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN RAISE EXCEPTION 'Forbidden'; END IF;
 PERFORM private.queue_tennis_inactivity_emails_v1();
 RETURN QUERY
 WITH candidates AS (
 SELECT q.id FROM private.tennis_inactivity_email_queue_v1 q
 JOIN private.tennis_account_inactivity_v1 a ON a.user_id=q.user_id
 WHERE q.status IN ('pending','failed') AND q.attempts<5
 AND (q.claim_until IS NULL OR q.claim_until<now())
 AND NOT a.auto_manager_protected AND a.last_activity_at=q.activity_reference
 AND a.inactivity_days>=q.threshold_days AND a.inactivity_days<60
 AND q.threshold_days=CASE WHEN a.inactivity_days>=55 THEN 55 WHEN a.inactivity_days>=45 THEN 45 WHEN a.inactivity_days>=30 THEN 30 ELSE 15 END
 ORDER BY q.id LIMIT 10 FOR UPDATE OF q SKIP LOCKED
 )
 UPDATE private.tennis_inactivity_email_queue_v1 q SET claim_until=now()+interval '15 minutes',claim_token=gen_random_uuid(),attempts=q.attempts+1
 FROM candidates c WHERE q.id=c.id RETURNING q.id,q.claim_token;
END $$;
CREATE OR REPLACE FUNCTION public.get_tennis_inactivity_email_v1(p_id bigint,p_token uuid)
RETURNS TABLE(email text, threshold_days integer, inactivity_days integer)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, private AS $$
 SELECT a.email::text,q.threshold_days,a.inactivity_days
 FROM private.tennis_inactivity_email_queue_v1 q JOIN private.tennis_account_inactivity_v1 a ON a.user_id=q.user_id
 WHERE auth.role()='service_role' AND q.id=p_id AND q.claim_token=p_token AND q.claim_until>now()
 AND q.status IN ('pending','failed') AND NOT a.auto_manager_protected AND a.last_activity_at=q.activity_reference
 AND a.inactivity_days>=q.threshold_days AND a.inactivity_days<60
 AND q.threshold_days=CASE WHEN a.inactivity_days>=55 THEN 55 WHEN a.inactivity_days>=45 THEN 45 WHEN a.inactivity_days>=30 THEN 30 ELSE 15 END
$$;
CREATE OR REPLACE FUNCTION public.finish_tennis_inactivity_email_v1(p_id bigint,p_token uuid,p_sent boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, private AS $$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN RAISE EXCEPTION 'Forbidden'; END IF;
 UPDATE private.tennis_inactivity_email_queue_v1 SET status=CASE WHEN p_sent THEN 'sent' ELSE 'failed' END,
 sent_at=CASE WHEN p_sent THEN now() ELSE NULL END,claim_token=NULL,claim_until=CASE WHEN p_sent THEN NULL ELSE now()+interval '1 hour' END
 WHERE id=p_id AND claim_token=p_token AND status IN ('pending','failed');
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION public.claim_tennis_inactivity_emails_v1(),public.get_tennis_inactivity_email_v1(bigint,uuid),public.finish_tennis_inactivity_email_v1(bigint,uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_tennis_inactivity_emails_v1(),public.get_tennis_inactivity_email_v1(bigint,uuid),public.finish_tennis_inactivity_email_v1(bigint,uuid,boolean) TO service_role;
COMMIT;
