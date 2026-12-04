-- Isolated candidate only; requires N03 archive SQL and verified scheduler snapshot resolver.
CREATE TABLE ace_doubles_review_private.control(id boolean PRIMARY KEY CHECK(id),enabled boolean NOT NULL DEFAULT false);
INSERT INTO ace_doubles_review_private.control VALUES(true,false);
CREATE TABLE ace_doubles_review_private.selection(match_id uuid PRIMARY KEY);
CREATE TABLE ace_doubles_review_private.jobs(
 match_id uuid PRIMARY KEY REFERENCES public.tournament_doubles_matches(id), snapshot jsonb NOT NULL,
 status text NOT NULL CHECK(status IN ('reserved','stored','settled')),
 lease_token uuid,lease_until timestamptz, CHECK((lease_token IS NULL)=(lease_until IS NULL))
);
ALTER TABLE ace_doubles_review_private.control ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_doubles_review_private.selection ENABLE ROW LEVEL SECURITY;
ALTER TABLE ace_doubles_review_private.jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA ace_doubles_review_private FROM PUBLIC,anon,authenticated,service_role;
-- Call exclusively at the existing scheduler's final safe-start call site.
-- resolve_snapshot is intentionally a required dependency, not a production stub.
CREATE FUNCTION ace_doubles_review_private.route_due_v1(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype; a public.tournament_doubles_teams%rowtype;b public.tournament_doubles_teams%rowtype;ids uuid[];snap jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id) THEN RETURN jsonb_build_object('status','already_owned'); END IF;
 IF m.status<>'scheduled' OR m.winner_team_id IS NOT NULL THEN RETURN jsonb_build_object('status','not_ready'); END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 IF m.scheduled_start_minute IS NULL OR public.doubles_match_game_second_v1(m.id) IS NULL OR public.doubles_match_game_second_v1(m.id)>public.current_game_second_v1() THEN RETURN jsonb_build_object('status','not_due'); END IF;
 SELECT * INTO STRICT a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id;
 SELECT * INTO STRICT b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 OR a.world<>b.world THEN RAISE EXCEPTION 'Invalid participants'; END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_doubles_matches d JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id WHERE d.id<>m.id AND d.status='in_progress' AND (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids OR (d.competition_id=m.competition_id AND d.court_number=m.court_number))) THEN RETURN jsonb_build_object('status','held_active_doubles'); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
CREATE FUNCTION public.ace_doubles_claim_candidate_v1() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;t uuid;
BEGIN
 SELECT * INTO j FROM ace_doubles_review_private.jobs WHERE status='reserved' AND (lease_until IS NULL OR lease_until<=clock_timestamp()) ORDER BY match_id FOR UPDATE SKIP LOCKED LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 t:=gen_random_uuid();
 UPDATE ace_doubles_review_private.jobs SET lease_token=t,lease_until=clock_timestamp()+interval '60 seconds' WHERE match_id=j.match_id;
 RETURN jsonb_build_object('match_id',j.match_id,'token',t,'snapshot',j.snapshot);
END $$;
CREATE FUNCTION public.ace_doubles_commit_candidate_v1(p_match_id uuid,p_token uuid,p_archive jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;
BEGIN
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status<>'reserved' OR p_token IS NULL OR j.lease_token IS DISTINCT FROM p_token OR j.lease_until<=clock_timestamp() THEN RAISE EXCEPTION 'Invalid or expired lease'; END IF;
 IF p_archive->'rules' IS DISTINCT FROM j.snapshot->'rules' THEN RAISE EXCEPTION 'Snapshot rules mismatch'; END IF;
 res:=public.ace_doubles_store_candidate_v1(p_match_id,p_archive);
 UPDATE ace_doubles_review_private.jobs SET status='stored',lease_token=NULL,lease_until=NULL,snapshot='{}'::jsonb WHERE match_id=p_match_id;
 RETURN res;
END $$;
CREATE FUNCTION public.ace_doubles_finish_candidate_v1(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status NOT IN ('stored','settled') THEN RAISE EXCEPTION 'Archive not stored'; END IF;
 res:=public.ace_doubles_settle_candidate_v1(p_match_id);
 UPDATE ace_doubles_review_private.jobs SET status='settled' WHERE match_id=p_match_id;
 RETURN res;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.route_due_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.ace_doubles_claim_candidate_v1(),public.ace_doubles_commit_candidate_v1(uuid,uuid,jsonb),public.ace_doubles_finish_candidate_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_claim_candidate_v1(),public.ace_doubles_commit_candidate_v1(uuid,uuid,jsonb),public.ace_doubles_finish_candidate_v1(uuid) TO service_role;
-- Prevent bypass of leased worker entry points.
REVOKE EXECUTE ON FUNCTION public.ace_doubles_store_candidate_v1(uuid,jsonb),public.ace_doubles_settle_candidate_v1(uuid) FROM service_role;
