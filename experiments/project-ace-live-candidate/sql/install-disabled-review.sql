BEGIN;
DO $$ BEGIN
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='prepare_tournament_match_simulation_core_v1' AND md5(p.prosrc)='904a8e58ecf0192650a8aab0378e16ee')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: prepare_tournament_match_simulation_core_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='ensure_safe_singles_start_v1' AND md5(p.prosrc)='61ae20a24a60f41bb714dab37b3b4ed1')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: ensure_safe_singles_start_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='finalize_match_replay_v1' AND md5(p.prosrc)='eb77554206a5449f0685a6a9f37cf52e')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: finalize_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='get_tournament_match_replay_v1' AND md5(p.prosrc)='bd2c84fcf4f4229dcd013766e4c04a65')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: get_tournament_match_replay_v1'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='start_due_match_replays_v1' AND md5(p.prosrc)='cc315a2d96589a98a2d07e62edef08fc')<>1 THEN RAISE EXCEPTION 'Archive fingerprint mismatch: start_due_match_replays_v1'; END IF;
END $$;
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
CREATE TRIGGER ace_freeze_clock BEFORE UPDATE OF season ON public.game_clock FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.freeze_on_clock_change();
CREATE TRIGGER ace_sync_physical_clock AFTER UPDATE OF season,is_paused,speed_multiplier ON public.game_clock FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.sync_on_clock_change();
CREATE TRIGGER ace_sync_maintenance_clock AFTER UPDATE OF status ON control_center_private.tennis_season_maintenance_control_v1 FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.sync_on_clock_change();
CREATE TRIGGER ace_sync_boundary_clock AFTER UPDATE OF enabled,source_season,stop_at_total_seconds ON public.season_transition_boundary_guard_v1 FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.sync_on_clock_change();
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
CREATE TRIGGER ace_guard_legacy_insert BEFORE INSERT ON public.tournament_match_simulations FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.guard_simulation();
CREATE FUNCTION ace_runtime_private.guard_match() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM ace_runtime_private.live_jobs WHERE match_id=OLD.id AND status='active') THEN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'Cannot delete active Ace match'; END IF;
  IF NEW.status IS DISTINCT FROM 'in_progress' OR NEW.winner_id IS DISTINCT FROM OLD.winner_id OR NEW.player1_id IS DISTINCT FROM OLD.player1_id OR NEW.player2_id IS DISTINCT FROM OLD.player2_id OR NEW.competition_id IS DISTINCT FROM OLD.competition_id OR NEW.court_number IS DISTINCT FROM OLD.court_number OR NEW.scheduled_day IS DISTINCT FROM OLD.scheduled_day OR NEW.scheduled_season_week IS DISTINCT FROM OLD.scheduled_season_week OR NEW.scheduled_start_minute IS DISTINCT FROM OLD.scheduled_start_minute THEN RAISE EXCEPTION 'Cannot alter active Ace match'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
END;$$;
CREATE TRIGGER ace_guard_active_match BEFORE UPDATE OR DELETE ON public.tournament_matches FOR EACH ROW EXECUTE FUNCTION ace_runtime_private.guard_match();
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
GRANT EXECUTE ON FUNCTION public.ace_live_claim_v1(),public.ace_live_commit_v1(uuid,uuid,integer,text,jsonb,jsonb),public.ace_live_settle_v1(uuid,uuid,integer,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.ace_live_get_v1(uuid),public.ace_live_coach_v1(uuid,uuid,integer,jsonb) TO authenticated;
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
CREATE OR REPLACE FUNCTION public.prepare_tournament_match_simulation_core_v1(p_match_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  sim jsonb; existing public.tournament_match_simulations%rowtype; r jsonb; w jsonb; m public.tournament_matches%rowtype;
  v_day integer; p1_block boolean; p2_block boolean; v_winner uuid; v_r1 integer; v_r2 integer;
  v_owner uuid; v_blocked uuid;
begin
  select * into existing from public.tournament_match_simulations where match_id=p_match_id;
  if existing.match_id is not null then return jsonb_build_object('status',existing.simulation_status,'match_id',p_match_id,'already_exists',true); end if;
  select * into m from public.tournament_matches where id=p_match_id for update;
  if m.id is null then raise exception 'Match not found.'; end if;
  if not public.tournament_match_feeders_ready_v1(p_match_id) then
    return jsonb_build_object('status','awaiting_feeders','match_id',p_match_id);
  end if;
  if m.status<>'scheduled' or m.player1_id is null or m.player2_id is null then raise exception 'Scheduled match with two players required.'; end if;
  v_day:=public.tournament_match_absolute_day_v2(p_match_id);
  p1_block:=public.player_tournament_blocked_by_health_v1(m.player1_id,v_day);
  p2_block:=public.player_tournament_blocked_by_health_v1(m.player2_id,v_day);
  if p1_block or p2_block then
    if p1_block and not p2_block then v_winner:=m.player2_id;
    elsif p2_block and not p1_block then v_winner:=m.player1_id;
    else
      select coalesce(min(return_day),v_day+999) into v_r1 from (
        select tournament_return_absolute_day as return_day from public.player_injuries where player_id=m.player1_id and status in('active','recovering') and v_day<tournament_return_absolute_day
        union all select tournament_return_absolute_day from public.player_illnesses where player_id=m.player1_id and status in('active','recovering') and v_day<tournament_return_absolute_day
      ) q;
      select coalesce(min(return_day),v_day+999) into v_r2 from (
        select tournament_return_absolute_day as return_day from public.player_injuries where player_id=m.player2_id and status in('active','recovering') and v_day<tournament_return_absolute_day
        union all select tournament_return_absolute_day from public.player_illnesses where player_id=m.player2_id and status in('active','recovering') and v_day<tournament_return_absolute_day
      ) q;
      v_winner:=case when v_r1<=v_r2 then m.player1_id else m.player2_id end;
    end if;
    update public.tournament_matches set status='completed',winner_id=v_winner,started_at=coalesce(started_at,now()),completed_at=now(),actual_duration_minutes=null,completion_reason='health_walkover',updated_at=now() where id=p_match_id;
    for v_blocked in select x.pid from (values (m.player1_id,p1_block),(m.player2_id,p2_block)) x(pid,blocked) where x.blocked loop
      select owner_user_id into v_owner from public.players where id=v_blocked;
      if v_owner is not null then
        perform public.emit_notification_v1(v_owner,v_blocked,'player.health.medical_walkover','Medical walkover',
          'You were medically unavailable for this match, so the opponent advanced by walkover.',
          '/game/injuries',jsonb_build_object('match_id',p_match_id,'completion_reason','health_walkover','match_absolute_day',v_day),
          'health-walkover:'||p_match_id::text||':'||v_blocked::text);
      end if;
    end loop;
    return jsonb_build_object('status','walkover','reason','health_unavailable','match_id',p_match_id,'winner_id',v_winner,'player1_blocked',p1_block,'player2_blocked',p2_block);
  end if;
  if ace_runtime_private.is_selected(p_match_id) then
    return ace_runtime_private.admit(p_match_id);
  end if;
  w:=public.ensure_tournament_match_weather_v1(p_match_id);sim:=public.simulate_tournament_match_v2(p_match_id,null);
  sim:=jsonb_set(sim,'{metadata}',coalesce(sim->'metadata','{}'::jsonb)||jsonb_build_object('weather',w,'engine_scope',jsonb_build_object('tactics',true,'playing_style',true,'weather',true,'injuries',true,'illness',true,'equipment',false,'staff',false)));
  r:=public.register_tournament_match_simulation_v1(p_match_id,sim->>'engine_version',sim->>'engine_seed',(sim->>'winner_id')::uuid,sim->'final_score',sim->'sets',sim->'player1_stats',sim->'player2_stats',sim->'events',(sim->>'replay_duration_seconds')::integer,(sim->>'total_points')::integer,(sim->>'total_games')::integer,sim->'metadata');
  return r||jsonb_build_object('engine_version',sim->>'engine_version');
end;
$$;
CREATE OR REPLACE FUNCTION public.ensure_safe_singles_start_v1(p_match_id uuid, p_game_second bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE
 target record;
 rule public.tournament_match_scheduling_rules%rowtype;
 v_phase_first_week integer;
 v_phase_last_week integer;
 v_phase_first_day integer;
 v_phase_last_day integer;
 v_original_day integer;
 v_original_abs bigint;
 v_day integer;
 v_first_candidate integer;
 v_start integer;
 v_abs bigint;
 v_game_abs_min bigint:=greatest(0,p_game_second/60);
 v_clock_speed numeric:=1;
 v_court integer;
 v_court_offset integer;
 v_max_courts integer;
 v_pref_court integer;
 v_duration integer;
 v_blocked boolean;
 v_conflict_count integer:=0;
 v_moved_count integer:=0;
BEGIN
 SELECT m.*,ed.season_number,ts.category_code
 INTO target
 FROM public.tournament_matches m
 JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE m.id=p_match_id
 FOR UPDATE OF m;

 IF target.id IS NULL OR target.status<>'scheduled'
    OR target.player1_id IS NULL OR target.player2_id IS NULL THEN
   RETURN jsonb_build_object('status','not_eligible');
 END IF;

 IF ace_runtime_private.conflict(p_match_id) THEN
   RETURN jsonb_build_object('status','blocked','reason','active_ace_conflict');
 END IF;

 SELECT r.* INTO rule FROM public.tournament_match_scheduling_rules r
 WHERE r.category_code=target.category_code;
 SELECT coalesce(speed_multiplier,1) INTO v_clock_speed FROM public.game_clock WHERE id=1;
 v_clock_speed:=greatest(0.001,coalesce(v_clock_speed,1));
 v_max_courts:=greatest(1,coalesce(rule.court_count,1));
 v_pref_court:=greatest(1,least(v_max_courts,coalesce(target.court_number,1)));

 SELECT min(sl.season_week),max(sl.season_week)
 INTO v_phase_first_week,v_phase_last_week
 FROM public.tournament_world_competitions wc
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
 WHERE wc.id=target.competition_id AND sl.phase=target.draw_type;

 v_phase_first_week:=coalesce(v_phase_first_week,target.scheduled_season_week);
 v_phase_last_week:=coalesce(v_phase_last_week,target.scheduled_season_week);
 v_phase_first_day:=(target.season_number-1)*366+2+(v_phase_first_week-1)*7;
 v_phase_last_day:=(target.season_number-1)*366+2+(v_phase_last_week-1)*7+6;
 v_original_day:=(target.season_number-1)*366+2+(target.scheduled_season_week-1)*7+(target.scheduled_day-1);
 v_original_abs:=v_original_day::bigint*1440+coalesce(target.scheduled_start_minute,600);

 SELECT coalesce(public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points),
                 target.estimated_duration_minutes,150) INTO v_duration
 FROM public.tournament_match_simulations sim WHERE sim.match_id=target.id;
 v_duration:=coalesce(v_duration,target.estimated_duration_minutes,150);

 -- Keep the scheduled match in its qualification/main phase; existing historic
 -- results and live matches are never touched.
 FOR v_day IN greatest(v_original_day,v_phase_first_day)..v_phase_last_day LOOP
   v_first_candidate:=case when v_day=v_original_day then
                          greatest(600,coalesce(target.scheduled_start_minute,600))
                          else 600 end;

   FOR v_start IN SELECT generate_series(v_first_candidate,1290,30) LOOP
      v_abs:=v_day::bigint*1440+v_start;
      IF v_abs<>v_original_abs AND v_abs<=v_game_abs_min+10 THEN CONTINUE; END IF;

      FOR v_court_offset IN 0..v_max_courts-1 LOOP
        v_court:=((v_pref_court-1+v_court_offset)%v_max_courts)+1;
        SELECT EXISTS (
          SELECT 1
          FROM public.tournament_matches x
          JOIN public.tournament_world_competitions wc2 ON wc2.id=x.competition_id
          JOIN public.tournament_editions ed2 ON ed2.id=wc2.tournament_edition_id
          LEFT JOIN public.tournament_match_simulations sx ON sx.match_id=x.id
          CROSS JOIN LATERAL (
             SELECT ((ed2.season_number-1)*366+2+(x.scheduled_season_week-1)*7+(x.scheduled_day-1))::bigint AS day_abs
          ) day_pos
          CROSS JOIN LATERAL (
             SELECT day_pos.day_abs*1440+coalesce(x.scheduled_start_minute,600) AS start_abs,
               coalesce(x.actual_duration_minutes,
                        CASE WHEN sx.match_id IS NOT NULL
                          THEN public.simulated_tennis_duration_minutes_v1(sx.total_games,sx.total_points) END,
                        x.estimated_duration_minutes,150)::integer AS minutes_long
          ) occupancy
          CROSS JOIN LATERAL (
             SELECT greatest(occupancy.start_abs+occupancy.minutes_long,
               CASE WHEN x.status='in_progress' AND sx.live_ends_at>now()
                 THEN v_game_abs_min+ceil(extract(epoch from(sx.live_ends_at-now()))*v_clock_speed/60)::bigint
                 ELSE occupancy.start_abs END) AS projected_end_abs
          ) occupied_until
          WHERE x.id<>target.id AND x.status IN ('scheduled','in_progress','completed')
            AND x.scheduled_start_minute IS NOT NULL
            AND x.player1_id IS NOT NULL AND x.player2_id IS NOT NULL
            AND occupancy.start_abs<=v_abs
            AND (occupancy.start_abs<v_abs OR x.status IN ('in_progress','completed') OR x.id<target.id)
            AND (
              (x.competition_id=target.competition_id
               AND x.court_number=v_court
               AND v_abs<occupied_until.projected_end_abs+15)
              OR
              (
               ((x.player1_id IS NOT NULL AND x.player1_id IN (target.player1_id,target.player2_id))
                 OR (x.player2_id IS NOT NULL AND x.player2_id IN (target.player1_id,target.player2_id)))
               AND
               ( (x.competition_id<>target.competition_id AND day_pos.day_abs=v_day)
                 OR v_abs<occupied_until.projected_end_abs+60
               )
              )
            )
        ) INTO v_blocked;

        IF NOT v_blocked THEN
          IF v_abs=v_original_abs AND v_court=v_pref_court THEN
            RETURN jsonb_build_object('status','ready','duration_minutes',v_duration);
          END IF;
          UPDATE public.tournament_matches
          SET scheduled_season_week=(1+((v_day-((target.season_number-1)*366+2))/7))::integer,
              scheduled_day=(((v_day-((target.season_number-1)*366+2))%7)+1)::smallint,
              scheduled_start_minute=v_start::smallint,
              court_number=v_court::smallint,
              updated_at=now()
          WHERE id=target.id AND status='scheduled';
          RETURN jsonb_build_object('status','rescheduled','old_day',v_original_day,
                 'new_day',v_day,'old_minute',target.scheduled_start_minute,
                 'new_minute',v_start,'court',v_court,'duration_minutes',v_duration);
        END IF;
        v_conflict_count:=v_conflict_count+1;
      END LOOP;
   END LOOP;
 END LOOP;

 -- Fail closed. Do not start an impossible or overlapping match.
 PERFORM public.raise_system_incident_v1(
   'process:tennis-match-scheduling','high',
   'No safe match slot before tournament phase ends',
   format('Match %s cannot be fitted in the configured phase without player/court conflict.',target.id),
   'business:tennis-match-slot:'||target.id::text,
   jsonb_build_object('competition_id',target.competition_id,'match_id',target.id,
      'phase',target.draw_type,'original_week',target.scheduled_season_week,
      'phase_first_week',v_phase_first_week,'phase_last_week',v_phase_last_week,
      'conflicts_examined',v_conflict_count)
 );
 RETURN jsonb_build_object('status','blocked','reason','no_safe_slot_in_phase');
END;
$$;
COMMIT;
