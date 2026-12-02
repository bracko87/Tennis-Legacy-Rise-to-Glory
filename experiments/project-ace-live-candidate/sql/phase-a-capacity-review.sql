-- Phase A1: bounded concurrent runtime; installation retains one-match limit.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $gate$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling'))
 OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection)
 OR EXISTS(SELECT 1 FROM ace_runtime_private.hosted_tick_tickets)
 THEN RAISE EXCEPTION 'Drain the runtime and pending tickets before capacity migration'; END IF;
END $gate$;
ALTER TABLE ace_runtime_private.live_control ADD COLUMN max_active_matches integer NOT NULL DEFAULT 1 CHECK(max_active_matches BETWEEN 1 AND 5);
ALTER TABLE ace_runtime_private.live_jobs ADD COLUMN capacity_slot integer CHECK(capacity_slot BETWEEN 1 AND 5);
ALTER TABLE ace_runtime_private.live_jobs ADD CONSTRAINT ace_active_slot_required CHECK(status='complete' OR capacity_slot IS NOT NULL);
CREATE UNIQUE INDEX ace_unique_active_slot ON ace_runtime_private.live_jobs(capacity_slot) WHERE status IN ('active','settling');
DROP INDEX ace_runtime_private.ace_one_active_canary;
CREATE OR REPLACE FUNCTION ace_runtime_private.admit(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_matches%rowtype; snap jsonb; game_sec bigint; gate jsonb; slot integer; capacity integer;
BEGIN
 -- The existing due-engine holds the match row first. Never wait for the scheduler's global lock while holding it.
 IF NOT pg_try_advisory_xact_lock(171106,20261117) THEN RETURN jsonb_build_object('status','ace_waiting_scheduler'); END IF;
 SELECT * INTO STRICT m FROM public.tournament_matches WHERE id=p_match_id FOR UPDATE;
 -- Do not wait on a season/clock operator while holding a match row.
 BEGIN
  PERFORM 1 FROM public.game_clock WHERE id=1 FOR SHARE NOWAIT;
 EXCEPTION WHEN lock_not_available THEN RETURN jsonb_build_object('status','ace_clock_busy'); END;
 PERFORM 1 FROM ace_runtime_private.live_control WHERE id FOR SHARE;
 IF NOT ace_runtime_private.is_selected(p_match_id) THEN RAISE EXCEPTION 'Ace admission disabled'; END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE NOT worker_paused AND worker_seen_at>clock_timestamp()-interval '30 seconds') THEN RETURN jsonb_build_object('status','ace_worker_unavailable'); END IF;
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id) THEN RETURN jsonb_build_object('status','ace_owned','match_id',p_match_id); END IF;
 IF m.status<>'scheduled' OR m.winner_id IS NOT NULL OR m.player1_id IS NULL OR m.player2_id IS NULL OR m.court_number IS NULL OR m.scheduled_start_minute IS NULL OR EXISTS(SELECT 1 FROM public.tournament_match_simulations WHERE match_id=p_match_id) THEN RAISE EXCEPTION 'Ace admission not eligible'; END IF;
 SELECT max_active_matches INTO STRICT capacity FROM ace_runtime_private.live_control WHERE id;
 IF (SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling'))>=capacity THEN RETURN jsonb_build_object('status','ace_capacity_wait'); END IF;
 SELECT n INTO slot FROM generate_series(1,capacity) n WHERE NOT EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs j WHERE j.capacity_slot=n AND j.status IN ('active','settling')) ORDER BY n LIMIT 1;
 IF slot IS NULL THEN RETURN jsonb_build_object('status','ace_capacity_wait'); END IF;
 IF NOT ace_runtime_private.clock_running() THEN RETURN jsonb_build_object('status','ace_clock_paused'); END IF;
 SELECT game_total_seconds INTO game_sec FROM public.get_game_clock_v1() LIMIT 1;
 IF game_sec IS NULL OR public.tournament_match_absolute_day_v2(p_match_id) IS NULL OR public.tournament_match_absolute_day_v2(p_match_id)::bigint*86400+m.scheduled_start_minute::bigint*60>game_sec THEN RETURN jsonb_build_object('status','ace_not_due'); END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_matches a WHERE a.id<>m.id AND a.status='in_progress' AND (m.player1_id IN (a.player1_id,a.player2_id) OR m.player2_id IN (a.player1_id,a.player2_id) OR (m.competition_id=a.competition_id AND m.court_number=a.court_number))) THEN RETURN jsonb_build_object('status','ace_active_conflict'); END IF;
 gate:=public.ensure_safe_singles_start_v1(p_match_id,game_sec);
 IF gate->>'status' IS DISTINCT FROM 'ready' THEN RETURN jsonb_build_object('status','ace_schedule_wait','gate',gate); END IF;
 snap:=ace_runtime_private.resolve_snapshot(p_match_id);
 INSERT INTO ace_runtime_private.live_jobs(match_id,snapshot,capacity_slot) VALUES(p_match_id,snap,slot);
 UPDATE public.tournament_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','ace_admitted','match_id',p_match_id);
END;$$;
CREATE OR REPLACE FUNCTION ace_runtime_private.enqueue_hosted_tick(p_probe boolean DEFAULT false) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE ticket text; request_id bigint; control ace_runtime_private.live_control%rowtype; due_count integer; issue_count integer; first_request bigint;
BEGIN
 -- Bound outstanding capabilities by the configured capacity; each still authorizes only one claim.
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
 SELECT count(*) INTO due_count FROM ace_runtime_private.live_jobs
 WHERE status='active' AND clock_paused_at IS NULL AND next_at<=clock_timestamp()
 AND (lease_until IS NULL OR lease_until<=clock_timestamp());
 issue_count:=greatest(0,least(control.max_active_matches,greatest(1,due_count))-
   (SELECT count(*)::integer FROM ace_runtime_private.hosted_tick_tickets));
 IF p_probe THEN issue_count:=greatest(0,1-(SELECT count(*)::integer FROM ace_runtime_private.hosted_tick_tickets)); END IF;
 FOR n IN 1..issue_count LOOP
  ticket:=encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO ace_runtime_private.hosted_tick_tickets(ticket_hash,expires_at,probe)
  VALUES(encode(extensions.digest(ticket,'sha256'),'hex'),clock_timestamp()+interval '30 seconds',p_probe IS TRUE);
  SELECT net.http_post(
    url:='https://cwfznmroiqcyhfkfcrow.supabase.co/functions/v1/ace-live-worker-tick',
    headers:=jsonb_build_object('Content-Type','application/json','x-ace-tick-ticket',ticket),
    body:='{}'::jsonb,timeout_milliseconds:=15000
  ) INTO request_id;
  first_request:=coalesce(first_request,request_id);
 END LOOP;
 RETURN first_request;
END;$$;
-- Existing grants are retained; private functions must remain inaccessible.
DO $verify$ BEGIN
 IF (SELECT max_active_matches FROM ace_runtime_private.live_control WHERE id)<>1
 OR has_function_privilege('authenticated','ace_runtime_private.admit(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','ace_runtime_private.enqueue_hosted_tick(boolean)','EXECUTE')
 THEN RAISE EXCEPTION 'Capacity installation gate failed'; END IF;
END $verify$;
COMMIT;
