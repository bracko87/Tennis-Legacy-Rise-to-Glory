-- Review only: install on disposable local database first.
BEGIN;
ALTER TABLE ace_runtime_private.live_jobs ADD COLUMN engine_version text NOT NULL DEFAULT 'ace-official-career-review-0.8.2' CHECK (engine_version IN ('ace-official-career-review-0.8.2','ace-official-career-rebalance-0.9.0'));
CREATE OR REPLACE FUNCTION ace_runtime_private.guard_simulation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
DECLARE st text; assigned_version text;
BEGIN
 -- Serialize with the original preparation routine and admission.
 PERFORM 1 FROM public.tournament_matches WHERE id=NEW.match_id FOR UPDATE;
 SELECT status, engine_version INTO st, assigned_version FROM ace_runtime_private.live_jobs WHERE match_id=NEW.match_id;
 IF st='active' OR (st='settling' AND NEW.engine_version IS DISTINCT FROM assigned_version) THEN RAISE EXCEPTION 'Ace owns this match'; END IF;
 RETURN NEW;
END;$function$
;
CREATE OR REPLACE FUNCTION public.ace_live_commit_v1(p_match_id uuid, p_token uuid, p_expected_revision integer, p_expected_digest text, p_checkpoint jsonb, p_projection jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
DECLARE j ace_runtime_private.live_jobs%rowtype; r integer; d text; done boolean; delta integer; reveal timestamptz;
BEGIN
 SELECT * INTO STRICT j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id FOR UPDATE;
 PERFORM ace_runtime_private.check_lease(j,p_token,p_expected_revision,p_expected_digest);
 IF j.projection IS NOT NULL THEN RAISE EXCEPTION 'Already ready to settle'; END IF;
 r:=(p_checkpoint->>'revision')::integer;d:=p_checkpoint->>'sha256';done:=p_checkpoint->'state'->>'status'='completed';
 delta:=(p_checkpoint->'state'->>'totalPoints')::integer-coalesce((j.checkpoint->'state'->>'totalPoints')::integer,0);
 IF r IS DISTINCT FROM j.revision+1 OR p_checkpoint->>'matchId' IS DISTINCT FROM p_match_id::text OR p_checkpoint->'state'->>'version' IS DISTINCT FROM j.engine_version OR d IS NULL OR d!~'^[0-9a-f]{64}$' OR done IS NULL OR delta IS NULL OR octet_length(p_checkpoint::text)>4000000 OR (p_checkpoint->'state'->>'gameNumber')::integer IS DISTINCT FROM r OR (r=0 AND delta<>0) OR (r>0 AND delta<4) THEN RAISE EXCEPTION 'Invalid checkpoint envelope'; END IF;
 IF done IS DISTINCT FROM (p_projection IS NOT NULL) THEN RAISE EXCEPTION 'Projection completion mismatch'; END IF;
 IF done AND (p_projection->'metadata'->>'checkpoint_sha256' IS DISTINCT FROM d OR p_projection->>'engine_version' IS DISTINCT FROM j.engine_version OR (p_projection->>'winner_side')::integer IS DISTINCT FROM (p_checkpoint->'state'->>'winner')::integer OR (p_projection->>'winner_side')::integer NOT IN (0,1) OR (p_projection->>'total_points')::integer IS DISTINCT FROM (p_checkpoint->'state'->>'totalPoints')::integer OR public.validate_match_replay_events_v1(p_projection->'events',(p_projection->>'replay_duration_seconds')::integer) IS DISTINCT FROM true) THEN RAISE EXCEPTION 'Invalid replay projection'; END IF;
 reveal:=clock_timestamp()+make_interval(secs=>delta*5);
 UPDATE ace_runtime_private.live_jobs SET previous_public=CASE WHEN j.checkpoint IS NULL THEN j.previous_public ELSE ace_runtime_private.public_score(j.checkpoint) END,checkpoint=p_checkpoint,revision=r,projection=p_projection,reveal_at=reveal,next_at=reveal+CASE WHEN done THEN interval '0 seconds' ELSE interval '8 seconds' END,lease_token=NULL,lease_until=NULL WHERE match_id=p_match_id;
 RETURN jsonb_build_object('status',CASE WHEN done THEN 'awaiting_settlement' ELSE 'active' END,'revision',r,'reveal_at',reveal);
END;$function$
;
CREATE OR REPLACE FUNCTION public.ace_live_claim_v1()
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
DECLARE j ace_runtime_private.live_jobs%rowtype; cmds jsonb;
BEGIN
 UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp() WHERE id;
 PERFORM ace_runtime_private.sync_clock_freeze();
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE worker_paused) OR NOT ace_runtime_private.clock_running() THEN RETURN NULL; END IF;
 SELECT * INTO j FROM ace_runtime_private.live_jobs WHERE status='active' AND clock_paused_at IS NULL AND next_at<=clock_timestamp() AND (lease_until IS NULL OR lease_until<=clock_timestamp()) ORDER BY next_at,match_id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NULL; END IF;
 UPDATE ace_runtime_private.live_jobs SET lease_token=gen_random_uuid(),lease_until=clock_timestamp()+interval '60 seconds' WHERE match_id=j.match_id RETURNING * INTO j;
 SELECT coalesce(jsonb_agg(jsonb_build_object('side',side,'patch',patch) ORDER BY side),'[]') INTO cmds FROM ace_runtime_private.live_coaching WHERE match_id=j.match_id AND revision=j.revision;
 RETURN jsonb_build_object('match_id',j.match_id,'engine_version',j.engine_version,'snapshot',j.snapshot,'revision',j.revision,'checkpoint',j.checkpoint,'lease_token',j.lease_token,'coaching',cmds,'ready_to_settle',j.projection IS NOT NULL);
END;$function$;
CREATE FUNCTION ace_runtime_private.prevent_engine_version_change() RETURNS trigger LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'pg_temp' AS $function$
BEGIN
 IF NEW.engine_version IS DISTINCT FROM OLD.engine_version THEN RAISE EXCEPTION 'Match engine version is immutable'; END IF;
 RETURN NEW;
END;$function$;
REVOKE ALL ON FUNCTION ace_runtime_private.prevent_engine_version_change() FROM PUBLIC;
CREATE TRIGGER live_jobs_engine_version_immutable BEFORE UPDATE OF engine_version ON ace_runtime_private.live_jobs FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.prevent_engine_version_change();
-- Activation changes the default for future admissions only; existing jobs are immutable.
-- Rollback: ALTER TABLE ace_runtime_private.live_jobs ALTER COLUMN engine_version SET DEFAULT 'ace-official-career-review-0.8.2';
COMMIT;
