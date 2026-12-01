-- Stage 1 only: private runtime and revoked RPCs. No existing game function replacement,
-- no gameplay triggers, no scheduler job and no admission. Generated from 02900ba.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $$ BEGIN
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='prepare_tournament_match_simulation_core_v1' AND md5(p.prosrc)='904a8e58ecf0192650a8aab0378e16ee')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: prepare_tournament_match_simulation_core_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='ensure_safe_singles_start_v1' AND md5(p.prosrc)='61ae20a24a60f41bb714dab37b3b4ed1')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: ensure_safe_singles_start_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='finalize_match_replay_v1' AND md5(p.prosrc)='eb77554206a5449f0685a6a9f37cf52e')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: finalize_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='get_tournament_match_replay_v1' AND md5(p.prosrc)='bd2c84fcf4f4229dcd013766e4c04a65')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: get_tournament_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='start_due_match_replays_v1' AND md5(p.prosrc)='cc315a2d96589a98a2d07e62edef08fc')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: start_due_match_replays_v1'; END IF;
END $$;
DO $stage$ BEGIN
 IF EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='ace_runtime_private') THEN RAISE EXCEPTION 'Ace runtime namespace already exists'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'ace_live_%') THEN RAISE EXCEPTION 'Unexpected existing Ace RPC'; END IF;
 IF EXISTS(SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND tgname LIKE 'ace_%') THEN RAISE EXCEPTION 'Unexpected existing Ace trigger'; END IF;
END $stage$;
-- REVIEW CANDIDATE. No activation on installation. One explicitly selected singles match at a time.
CREATE SCHEMA IF NOT EXISTS ace_runtime_private;
REVOKE ALL ON SCHEMA ace_runtime_private FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE ace_runtime_private.live_control(id boolean PRIMARY KEY DEFAULT true CHECK(id), admission_enabled boolean NOT NULL DEFAULT false, worker_paused boolean NOT NULL DEFAULT false, worker_seen_at timestamptz);
INSERT INTO ace_runtime_private.live_control(id) VALUES(true);
CREATE TABLE ace_runtime_private.live_selection(match_id uuid PRIMARY KEY REFERENCES public.tournament_matches(id) ON DELETE CASCADE, selected_at timestamptz NOT NULL DEFAULT clock_timestamp());
CREATE TABLE ace_runtime_private.live_jobs(
 match_id uuid PRIMARY KEY REFERENCES public.tournament_matches(id) ON DELETE CASCADE,
 snapshot jsonb,
 status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','settling','complete')),
 revision integer NOT NULL DEFAULT -1 CHECK(revision>=-1),
 checkpoint jsonb, projection jsonb, previous_public jsonb NOT NULL DEFAULT '{"revision":-1,"sets":[0,0],"games":[0,0],"total_points":0}',
 reveal_at timestamptz NOT NULL DEFAULT clock_timestamp(), next_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 lease_token uuid, lease_until timestamptz, clock_paused_at timestamptz,
 started_at timestamptz NOT NULL DEFAULT clock_timestamp(), settled_at timestamptz, finished_game_second bigint, receipt jsonb,
 CHECK((status='complete' AND snapshot IS NULL AND checkpoint IS NULL AND projection IS NULL AND receipt IS NOT NULL AND finished_game_second IS NOT NULL) OR (status IN ('active','settling') AND snapshot IS NOT NULL AND ((revision=-1)=(checkpoint IS NULL)))), CHECK((lease_token IS NULL)=(lease_until IS NULL))
);
CREATE UNIQUE INDEX ace_one_active_canary ON ace_runtime_private.live_jobs ((true)) WHERE status IN ('active','settling');
CREATE TABLE ace_runtime_private.live_coaching(match_id uuid REFERENCES ace_runtime_private.live_jobs(match_id) ON DELETE CASCADE, revision integer NOT NULL, side integer NOT NULL CHECK(side IN (0,1)), patch jsonb NOT NULL, PRIMARY KEY(match_id,revision,side));
ALTER TABLE ace_runtime_private.live_control ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_runtime_private.live_selection ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_runtime_private.live_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_runtime_private.live_coaching ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_runtime_private.live_control,ace_runtime_private.live_selection,ace_runtime_private.live_jobs,ace_runtime_private.live_coaching FROM PUBLIC,anon,authenticated,service_role;
-- Freeze real-time reveal and invalidate in-flight leases when the physical clock stops.
CREATE FUNCTION ace_runtime_private.clock_running() RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM public.game_clock WHERE id=1 AND NOT is_paused AND speed_multiplier>0)
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() WHERE speed_multiplier>0)
$$;
CREATE FUNCTION ace_runtime_private.sync_clock_freeze() RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE t timestamptz:=clock_timestamp();
BEGIN
 IF NOT ace_runtime_private.clock_running() THEN
  UPDATE ace_runtime_private.live_jobs SET clock_paused_at=t,lease_token=NULL,lease_until=NULL
   WHERE status='active' AND clock_paused_at IS NULL;
 ELSE
  UPDATE ace_runtime_private.live_jobs SET reveal_at=reveal_at+(t-clock_paused_at),next_at=next_at+(t-clock_paused_at),clock_paused_at=NULL
   WHERE status='active' AND clock_paused_at IS NOT NULL;
 END IF;
END;$$;
CREATE FUNCTION ace_runtime_private.freeze_on_clock_change() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF NEW.season IS DISTINCT FROM OLD.season AND EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling')) THEN
  RAISE EXCEPTION 'Drain active Ace matches before season cutover';
 END IF;
 RETURN NEW;
END;$$;
CREATE FUNCTION ace_runtime_private.sync_on_clock_change() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 PERFORM ace_runtime_private.sync_clock_freeze();
 RETURN NEW;
END;$$;
-- NULL means the existing Legacy watchdog rules still apply.
-- For an active Ace job, monitor actual worker health and progress, not the
-- absence of a precomputed replay row. Intentional clock pauses are not stalls.
CREATE FUNCTION ace_runtime_private.active_match_overdue(p_match_id uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT CASE
  WHEN j.clock_paused_at IS NOT NULL OR NOT ace_runtime_private.clock_running() OR c.worker_paused THEN false
  ELSE coalesce(c.worker_seen_at<now()-interval '60 seconds',true)
    OR j.next_at<now()-interval '5 minutes'
 END
 FROM ace_runtime_private.live_jobs j CROSS JOIN ace_runtime_private.live_control c
 WHERE j.match_id=p_match_id AND j.status IN ('active','settling')
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.active_match_overdue(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION ace_runtime_private.is_selected(p_match_id uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s CROSS JOIN ace_runtime_private.live_control c JOIN public.tournament_matches m ON m.id=s.match_id WHERE s.match_id=p_match_id AND c.admission_enabled AND m.scheduled_season_week<51
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() clk WHERE mod(clk.game_total_seconds,31622400::bigint)<359::bigint*86400)
 AND NOT EXISTS(SELECT 1 FROM public.players p LEFT JOIN auth.users u ON u.id=p.owner_user_id WHERE p.id IN (m.player1_id,m.player2_id) AND p.player_type='human' AND u.is_anonymous IS DISTINCT FROM false))
$$;
CREATE FUNCTION ace_runtime_private.conflict(p_match_id uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM public.tournament_matches target JOIN public.tournament_matches active ON active.id<>target.id JOIN ace_runtime_private.live_jobs j ON j.match_id=active.id CROSS JOIN LATERAL (SELECT game_total_seconds FROM public.get_game_clock_v1() LIMIT 1) clk WHERE target.id=p_match_id AND (
 ((target.player1_id IN (active.player1_id,active.player2_id) OR target.player2_id IN (active.player1_id,active.player2_id)) AND (j.status IN ('active','settling') OR clk.game_total_seconds<j.finished_game_second+3600)) OR
 (target.competition_id=active.competition_id AND target.court_number=active.court_number AND (j.status IN ('active','settling') OR clk.game_total_seconds<j.finished_game_second+900))))
$$;
CREATE FUNCTION ace_runtime_private.admit(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_matches%rowtype; snap jsonb; game_sec bigint; gate jsonb;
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
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling')) THEN RETURN jsonb_build_object('status','ace_capacity_wait'); END IF;
 IF NOT ace_runtime_private.clock_running() THEN RETURN jsonb_build_object('status','ace_clock_paused'); END IF;
 SELECT game_total_seconds INTO game_sec FROM public.get_game_clock_v1() LIMIT 1;
 IF game_sec IS NULL OR public.tournament_match_absolute_day_v2(p_match_id) IS NULL OR public.tournament_match_absolute_day_v2(p_match_id)::bigint*86400+m.scheduled_start_minute::bigint*60>game_sec THEN RETURN jsonb_build_object('status','ace_not_due'); END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_matches a WHERE a.id<>m.id AND a.status='in_progress' AND (m.player1_id IN (a.player1_id,a.player2_id) OR m.player2_id IN (a.player1_id,a.player2_id) OR (m.competition_id=a.competition_id AND m.court_number=a.court_number))) THEN RETURN jsonb_build_object('status','ace_active_conflict'); END IF;
 gate:=public.ensure_safe_singles_start_v1(p_match_id,game_sec);
 IF gate->>'status' IS DISTINCT FROM 'ready' THEN RETURN jsonb_build_object('status','ace_schedule_wait','gate',gate); END IF;
 snap:=ace_runtime_private.resolve_snapshot(p_match_id);
 INSERT INTO ace_runtime_private.live_jobs(match_id,snapshot) VALUES(p_match_id,snap);
 UPDATE public.tournament_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','ace_admitted','match_id',p_match_id);
END;$$;
CREATE FUNCTION ace_runtime_private.guard_simulation() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE st text;
BEGIN
 -- Serialize with the original preparation routine and admission.
 PERFORM 1 FROM public.tournament_matches WHERE id=NEW.match_id FOR UPDATE;
 SELECT status INTO st FROM ace_runtime_private.live_jobs WHERE match_id=NEW.match_id;
 IF st='active' OR (st='settling' AND NEW.engine_version IS DISTINCT FROM 'ace-official-career-review-0.8.2') THEN RAISE EXCEPTION 'Ace owns this match'; END IF;
 RETURN NEW;
END;$$;
CREATE FUNCTION ace_runtime_private.guard_match() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE match_id=OLD.id AND status='active') THEN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'Cannot delete active Ace match'; END IF;
  IF NEW.status IS DISTINCT FROM 'in_progress' OR NEW.winner_id IS DISTINCT FROM OLD.winner_id OR NEW.player1_id IS DISTINCT FROM OLD.player1_id OR NEW.player2_id IS DISTINCT FROM OLD.player2_id OR NEW.competition_id IS DISTINCT FROM OLD.competition_id OR NEW.court_number IS DISTINCT FROM OLD.court_number OR NEW.scheduled_day IS DISTINCT FROM OLD.scheduled_day OR NEW.scheduled_season_week IS DISTINCT FROM OLD.scheduled_season_week OR NEW.scheduled_start_minute IS DISTINCT FROM OLD.scheduled_start_minute THEN RAISE EXCEPTION 'Cannot alter active Ace match'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
END;$$;
CREATE FUNCTION ace_runtime_private.public_score(p jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT jsonb_build_object('revision',p->'revision','sets',p->'state'->'sets','games',p->'state'->'games','completed_sets',p->'state'->'completedSets','total_points',p->'state'->'totalPoints')
$$;
CREATE FUNCTION public.ace_live_claim_v1() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_runtime_private.live_jobs%rowtype; cmds jsonb;
BEGIN
 UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp() WHERE id;
 -- Also observe an automatic effective-clock stop without a table update.
 PERFORM ace_runtime_private.sync_clock_freeze();
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_control WHERE worker_paused) OR NOT ace_runtime_private.clock_running() THEN RETURN NULL; END IF;
 SELECT * INTO j FROM ace_runtime_private.live_jobs WHERE status='active' AND clock_paused_at IS NULL AND next_at<=clock_timestamp() AND (lease_until IS NULL OR lease_until<=clock_timestamp()) ORDER BY next_at,match_id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NULL; END IF;
 UPDATE ace_runtime_private.live_jobs SET lease_token=gen_random_uuid(),lease_until=clock_timestamp()+interval '60 seconds' WHERE match_id=j.match_id RETURNING * INTO j;
 SELECT coalesce(jsonb_agg(jsonb_build_object('side',side,'patch',patch) ORDER BY side),'[]') INTO cmds FROM ace_runtime_private.live_coaching WHERE match_id=j.match_id AND revision=j.revision;
 RETURN jsonb_build_object('match_id',j.match_id,'snapshot',j.snapshot,'revision',j.revision,'checkpoint',j.checkpoint,'lease_token',j.lease_token,'coaching',cmds,'ready_to_settle',j.projection IS NOT NULL);
END;$$;
CREATE FUNCTION ace_runtime_private.check_lease(j ace_runtime_private.live_jobs,p_token uuid,p_revision integer,p_digest text) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF j.status<>'active' OR j.clock_paused_at IS NOT NULL OR NOT ace_runtime_private.clock_running() OR p_token IS NULL OR j.lease_token IS DISTINCT FROM p_token OR j.lease_until<=clock_timestamp() OR j.revision IS DISTINCT FROM p_revision OR j.checkpoint->>'sha256' IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'Stale or invalid Ace lease'; END IF;
END;$$;
CREATE FUNCTION public.ace_live_commit_v1(p_match_id uuid,p_token uuid,p_expected_revision integer,p_expected_digest text,p_checkpoint jsonb,p_projection jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_runtime_private.live_jobs%rowtype; r integer; d text; done boolean; delta integer; reveal timestamptz;
BEGIN
 SELECT * INTO STRICT j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id FOR UPDATE;
 PERFORM ace_runtime_private.check_lease(j,p_token,p_expected_revision,p_expected_digest);
 IF j.projection IS NOT NULL THEN RAISE EXCEPTION 'Already ready to settle'; END IF;
 r:=(p_checkpoint->>'revision')::integer;d:=p_checkpoint->>'sha256';done:=p_checkpoint->'state'->>'status'='completed';
 delta:=(p_checkpoint->'state'->>'totalPoints')::integer-coalesce((j.checkpoint->'state'->>'totalPoints')::integer,0);
 IF r IS DISTINCT FROM j.revision+1 OR p_checkpoint->>'matchId' IS DISTINCT FROM p_match_id::text OR p_checkpoint->'state'->>'version' IS DISTINCT FROM 'ace-official-career-review-0.8.2' OR d IS NULL OR d!~'^[0-9a-f]{64}$' OR done IS NULL OR delta IS NULL OR octet_length(p_checkpoint::text)>4000000 OR (p_checkpoint->'state'->>'gameNumber')::integer IS DISTINCT FROM r OR (r=0 AND delta<>0) OR (r>0 AND delta<4) THEN RAISE EXCEPTION 'Invalid checkpoint envelope'; END IF;
 IF done IS DISTINCT FROM (p_projection IS NOT NULL) THEN RAISE EXCEPTION 'Projection completion mismatch'; END IF;
 IF done AND (p_projection->'metadata'->>'checkpoint_sha256' IS DISTINCT FROM d OR p_projection->>'engine_version' IS DISTINCT FROM 'ace-official-career-review-0.8.2' OR (p_projection->>'winner_side')::integer IS DISTINCT FROM (p_checkpoint->'state'->>'winner')::integer OR (p_projection->>'winner_side')::integer NOT IN (0,1) OR (p_projection->>'total_points')::integer IS DISTINCT FROM (p_checkpoint->'state'->>'totalPoints')::integer OR public.validate_match_replay_events_v1(p_projection->'events',(p_projection->>'replay_duration_seconds')::integer) IS DISTINCT FROM true) THEN RAISE EXCEPTION 'Invalid replay projection'; END IF;
 reveal:=clock_timestamp()+make_interval(secs=>delta*5);
 UPDATE ace_runtime_private.live_jobs SET previous_public=CASE WHEN j.checkpoint IS NULL THEN j.previous_public ELSE ace_runtime_private.public_score(j.checkpoint) END,checkpoint=p_checkpoint,revision=r,projection=p_projection,reveal_at=reveal,next_at=reveal+CASE WHEN done THEN interval '0 seconds' ELSE interval '8 seconds' END,lease_token=NULL,lease_until=NULL WHERE match_id=p_match_id;
 RETURN jsonb_build_object('status',CASE WHEN done THEN 'awaiting_settlement' ELSE 'active' END,'revision',r,'reveal_at',reveal);
END;$$;
CREATE FUNCTION public.ace_live_settle_v1(p_match_id uuid,p_token uuid,p_expected_revision integer,p_expected_digest text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_runtime_private.live_jobs%rowtype; m public.tournament_matches%rowtype; p jsonb; winner uuid; result jsonb; game_sec bigint;
BEGIN
 -- Same lock order as legacy preparation: match first, then queue.
 SELECT * INTO STRICT m FROM public.tournament_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status='complete' THEN RETURN jsonb_build_object('status','already_completed','match_id',p_match_id); END IF;
 PERFORM ace_runtime_private.check_lease(j,p_token,p_expected_revision,p_expected_digest);
 p:=j.projection;
 IF p IS NULL OR j.reveal_at>clock_timestamp() OR m.status<>'in_progress' OR m.player1_id IS DISTINCT FROM (j.snapshot->'players'->0->>'player_id')::uuid OR m.player2_id IS DISTINCT FROM (j.snapshot->'players'->1->>'player_id')::uuid OR EXISTS(SELECT 1 FROM public.tournament_match_simulations WHERE match_id=p_match_id) THEN RAISE EXCEPTION 'Ace settlement not eligible'; END IF;
 winner:=CASE (p->>'winner_side')::integer WHEN 0 THEN m.player1_id WHEN 1 THEN m.player2_id END;
 IF winner IS NULL THEN RAISE EXCEPTION 'Invalid winner'; END IF;
 UPDATE ace_runtime_private.live_jobs SET status='settling' WHERE match_id=p_match_id;
 INSERT INTO public.tournament_match_simulations(match_id,simulation_status,engine_version,engine_seed,replay_duration_seconds,total_points,total_games,final_winner_id,final_score,sets_payload,player1_stats,player2_stats,events_payload,metadata,live_started_at,live_ends_at)
 VALUES(p_match_id,'live',p->>'engine_version',j.snapshot->>'seed',(p->>'replay_duration_seconds')::integer,(p->>'total_points')::integer,(p->>'total_games')::integer,winner,p->'final_score',p->'sets',p->'player1_stats',p->'player2_stats',p->'events',p->'metadata',j.started_at,now());
 result:=public.finalize_match_replay_v1(p_match_id);
 IF result->>'status' IS DISTINCT FROM 'completed' THEN RAISE EXCEPTION 'Official finalizer failed: %',result; END IF;
 SELECT game_total_seconds INTO game_sec FROM public.get_game_clock_v1() LIMIT 1;
 IF game_sec IS NULL THEN RAISE EXCEPTION 'Missing settlement clock'; END IF;
 DELETE FROM ace_runtime_private.live_coaching WHERE match_id=p_match_id;
 DELETE FROM ace_runtime_private.live_selection WHERE match_id=p_match_id;
 UPDATE ace_runtime_private.live_jobs SET status='complete',settled_at=clock_timestamp(),finished_game_second=game_sec,receipt=jsonb_build_object('checkpoint_sha256',j.checkpoint->>'sha256','total_points',p->'total_points','total_games',p->'total_games','winner_id',winner),snapshot=NULL,checkpoint=NULL,projection=NULL,previous_public='{}',lease_token=NULL,lease_until=NULL WHERE match_id=p_match_id;
 RETURN result;
END;$$;
CREATE FUNCTION public.ace_live_get_v1(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_runtime_private.live_jobs%rowtype; m public.tournament_matches%rowtype; side integer; score jsonb; prior integer; total integer; visible integer; recent jsonb; last_point jsonb; view_at timestamptz; clock_stopped boolean;
BEGIN
 PERFORM public.assert_my_tennis_guest_access_v1();
 SELECT * INTO j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id;
 IF NOT FOUND THEN RETURN jsonb_build_object('status','unavailable'); END IF;
 IF j.status='complete' THEN RETURN jsonb_build_object('status','complete','match_id',p_match_id); END IF;
 SELECT * INTO STRICT m FROM public.tournament_matches WHERE id=p_match_id;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM public.players WHERE id=m.player1_id AND owner_user_id=auth.uid() AND player_type='human') THEN 0 WHEN EXISTS(SELECT 1 FROM public.players WHERE id=m.player2_id AND owner_user_id=auth.uid() AND player_type='human') THEN 1 END INTO side;
 view_at:=coalesce(j.clock_paused_at,clock_timestamp());
 clock_stopped:=j.clock_paused_at IS NOT NULL OR NOT ace_runtime_private.clock_running();
 score:=CASE WHEN j.checkpoint IS NULL OR j.reveal_at>view_at THEN j.previous_public ELSE ace_runtime_private.public_score(j.checkpoint) END;
 prior:=coalesce((j.previous_public->>'total_points')::integer,0);
 total:=coalesce((j.checkpoint->'state'->>'totalPoints')::integer,0);
 visible:=greatest(prior,least(total,total-ceil(greatest(0,extract(epoch from(j.reveal_at-view_at)))/5)::integer));
 SELECT coalesce(jsonb_agg(x.event ORDER BY x.n),'[]'::jsonb) INTO recent FROM (SELECT (e->>'number')::integer n,jsonb_build_object('number',e->'number','server',e->'server','winner',e->'winner','points',e->'points','tiebreak',e->'tiebreak','ace',e->'ace','df',e->'df','ue',e->'ue','game',e->'game','set',e->'set') event FROM jsonb_array_elements(coalesce(j.checkpoint->'state'->'events','[]')) e WHERE e->>'kind'='point' AND (e->>'number')::integer<=visible ORDER BY (e->>'number')::integer DESC LIMIT 8) x;
 last_point:=recent->(jsonb_array_length(recent)-1);
 RETURN score||jsonb_build_object('visible_total_points',visible,'recent_points',recent,'last_point',last_point,'status',j.status,'match_id',p_match_id,'own_side',side,'own_player_id',CASE side WHEN 0 THEN m.player1_id WHEN 1 THEN m.player2_id END,'clock_paused',clock_stopped,'coaching_open',NOT clock_stopped AND side IS NOT NULL AND j.status='active' AND j.projection IS NULL AND j.checkpoint IS NOT NULL AND j.reveal_at<=clock_timestamp() AND j.next_at>clock_timestamp() AND (j.lease_token IS NULL OR j.lease_until<=clock_timestamp()),'next_at',CASE WHEN NOT clock_stopped AND j.reveal_at<=clock_timestamp() AND j.projection IS NULL THEN j.next_at ELSE NULL END);
END;$$;
CREATE FUNCTION public.ace_live_coach_v1(p_match_id uuid,p_player_id uuid,p_expected_revision integer,p_patch jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_runtime_private.live_jobs%rowtype; m public.tournament_matches%rowtype; v_side integer; k text; v text; allowed jsonb:='{"approach":["Defensive","Balanced","Aggressive"],"rally":["Shorten points","Balanced rallies","Extend rallies"],"serve":["Safe first serve","Balanced","Power serving","Serve + 1"],"returnGame":["Safe return","Balanced","Attack second serve","Aggressive return"],"target":["Automatic","Backhand","Forehand","Movement","Stamina","Second serve"],"servePlacement":["Automatic","Wide","Body","T"],"returnPosition":["Normal","Closer","Deeper"],"courtPosition":["Normal baseline","Deep baseline","Inside baseline","Net attack"],"risk":["Balanced","Safe","Aggressive"]}'::jsonb;
BEGIN
 PERFORM public.assert_my_tennis_guest_access_v1();
 PERFORM 1 FROM public.players WHERE id=p_player_id AND owner_user_id=auth.uid() AND player_type='human' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Not player owner'; END IF;
 SELECT * INTO STRICT m FROM public.tournament_matches WHERE id=p_match_id;
 v_side:=CASE p_player_id WHEN m.player1_id THEN 0 WHEN m.player2_id THEN 1 END;
 IF v_side IS NULL THEN RAISE EXCEPTION 'Not participant'; END IF;
 SELECT * INTO STRICT j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status<>'active' OR j.clock_paused_at IS NOT NULL OR NOT ace_runtime_private.clock_running() OR j.projection IS NOT NULL OR j.revision<0 OR j.revision IS DISTINCT FROM p_expected_revision OR j.reveal_at>clock_timestamp() OR j.next_at<=clock_timestamp() OR (j.lease_until IS NOT NULL AND j.lease_until>clock_timestamp()) THEN RAISE EXCEPTION 'Coaching window closed'; END IF;
 IF p_patch IS NULL OR jsonb_typeof(p_patch)<>'object' OR p_patch='{}'::jsonb OR octet_length(p_patch::text)>2000 THEN RAISE EXCEPTION 'Invalid tactics patch'; END IF;
 FOR k,v IN SELECT key,value#>>'{}' FROM jsonb_each(p_patch) LOOP
  IF NOT coalesce((allowed->k) ? v,false) OR jsonb_typeof(p_patch->k)<>'string' THEN RAISE EXCEPTION 'Invalid tactic %',k; END IF;
 END LOOP;
 INSERT INTO ace_runtime_private.live_coaching(match_id,revision,side,patch) VALUES(p_match_id,j.revision,v_side,p_patch) ON CONFLICT(match_id,revision,side) DO UPDATE SET patch=ace_runtime_private.live_coaching.patch||excluded.patch;
 RETURN jsonb_build_object('status','accepted','revision',j.revision,'side',v_side);
END;$$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ace_runtime_private FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.ace_live_claim_v1(),public.ace_live_commit_v1(uuid,uuid,integer,text,jsonb,jsonb),public.ace_live_settle_v1(uuid,uuid,integer,text),public.ace_live_get_v1(uuid),public.ace_live_coach_v1(uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION ace_runtime_private.resolve_snapshot(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,ace_runtime_private,pg_temp AS $$
DECLARE m record; p uuid; day_abs integer; w jsonb; b jsonb; support jsonb; injury jsonb; hand text; ps jsonb:='[]'; snap jsonb;
BEGIN
 SELECT tm.*,wc.world,wc.status AS competition_status,ts.surface,ts.category_code INTO m
 FROM public.tournament_matches tm JOIN public.tournament_world_competitions wc ON wc.id=tm.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE tm.id=p_match_id;
 IF NOT FOUND OR m.status<>'scheduled' OR m.competition_status IN ('completed','canceled') OR m.player1_id IS NULL OR m.player2_id IS NULL OR m.player1_id=m.player2_id OR public.is_national_team_engine_competition_v1(m.competition_id) OR NOT public.tournament_match_feeders_ready_v1(p_match_id) THEN RAISE EXCEPTION 'Shadow match not eligible'; END IF;
 day_abs:=public.tournament_match_absolute_day_v2(p_match_id);
 IF day_abs IS NULL THEN RAISE EXCEPTION 'Match calendar unavailable'; END IF;
 w:=public.calculate_tournament_match_weather_v1(p_match_id);
 FOREACH p IN ARRAY ARRAY[m.player1_id,m.player2_id] LOOP
  IF public.player_tournament_blocked_by_health_v1(p,day_abs) THEN RAISE EXCEPTION 'Medical walkover: excluded from shadow scoring'; END IF;
  SELECT playing_hand INTO STRICT hand FROM public.players WHERE id=p;
  b:=public.get_match_engine_profile_v1(p,m.surface);
  support:=public.get_match_engine_profile_for_match_v2(p,m.surface,p_match_id);
  injury:=public.get_player_active_injury_effects_v1(p,day_abs);
  IF injury->>'can_compete' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Medical clearance unavailable'; END IF;
  -- Deliberately discard the already-adjusted Legacy ratings and all user IDs.
  ps:=ps||jsonb_build_array(jsonb_build_object('player_id',p,'base',b,'support',jsonb_build_object('player_id',support->'player_id','equipment_support',support->'equipment_support','equipment_missing',support->'equipment_missing','staff_support',support->'staff_support'),'injury',injury,'hand',hand,'tactics',public.get_effective_match_tactic_internal_v2(p,p_match_id)));
 END LOOP;
 snap:=jsonb_build_object('schema','ace-production-input-v1','match_id',p_match_id,'world',m.world,'surface',m.surface,'category',m.category_code,'seed',('x'||substr(md5(p_match_id::text||':ace-live-v1'),1,8))::bit(32)::bigint,'weather',w,'players',ps);
 RETURN snap;
END;$$;
REVOKE ALL ON FUNCTION ace_runtime_private.resolve_snapshot(uuid) FROM PUBLIC,anon,authenticated,service_role;
DO $stage$ BEGIN
 IF (SELECT count(*) FROM ace_runtime_private.live_control WHERE id AND NOT admission_enabled AND NOT worker_paused AND worker_seen_at IS NULL)<>1 THEN RAISE EXCEPTION 'Ace staging control is not inert'; END IF;
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs) OR EXISTS(SELECT 1 FROM ace_runtime_private.live_selection) OR EXISTS(SELECT 1 FROM ace_runtime_private.live_coaching) THEN RAISE EXCEPTION 'Unexpected Ace data'; END IF;
 IF (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='ace_runtime_private' AND c.relkind='r' AND c.relrowsecurity)<>4 THEN RAISE EXCEPTION 'Ace private RLS incomplete'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'ace_live_%')<>5 THEN RAISE EXCEPTION 'Ace RPC inventory mismatch'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'ace_live_%' AND (has_function_privilege('anon',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('service_role',p.oid,'EXECUTE'))) THEN RAISE EXCEPTION 'Staged RPC exposed'; END IF;
 IF has_schema_privilege('anon','ace_runtime_private','USAGE') OR has_schema_privilege('authenticated','ace_runtime_private','USAGE') OR has_schema_privilege('service_role','ace_runtime_private','USAGE') THEN RAISE EXCEPTION 'Staged private schema exposed'; END IF;
 IF EXISTS(SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND tgname LIKE 'ace_%') THEN RAISE EXCEPTION 'Ace routing already attached'; END IF;
END $stage$;
DO $$ BEGIN
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='prepare_tournament_match_simulation_core_v1' AND md5(p.prosrc)='904a8e58ecf0192650a8aab0378e16ee')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: prepare_tournament_match_simulation_core_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='ensure_safe_singles_start_v1' AND md5(p.prosrc)='61ae20a24a60f41bb714dab37b3b4ed1')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: ensure_safe_singles_start_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='finalize_match_replay_v1' AND md5(p.prosrc)='eb77554206a5449f0685a6a9f37cf52e')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: finalize_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='get_tournament_match_replay_v1' AND md5(p.prosrc)='bd2c84fcf4f4229dcd013766e4c04a65')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: get_tournament_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='start_due_match_replays_v1' AND md5(p.prosrc)='cc315a2d96589a98a2d07e62edef08fc')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: start_due_match_replays_v1'; END IF;
END $$;
COMMIT;
