-- Isolated operational safety extension after N03-C. Never apply to production as-is.
ALTER TABLE ace_doubles_review_private.jobs ADD COLUMN attempts integer NOT NULL DEFAULT 0 CHECK(attempts>=0);
ALTER TABLE ace_doubles_review_private.jobs DROP CONSTRAINT jobs_status_check;
ALTER TABLE ace_doubles_review_private.jobs ADD CONSTRAINT jobs_status_check CHECK(status IN ('reserved','stored','settled','quarantined'));
ALTER TABLE ace_doubles_review_private.archives ADD COLUMN settled_game_second bigint;
CREATE OR REPLACE FUNCTION public.ace_doubles_claim_candidate_v1() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;t uuid;
BEGIN
 SELECT * INTO j FROM ace_doubles_review_private.jobs WHERE status='reserved' AND attempts<3 AND (lease_until IS NULL OR lease_until<=clock_timestamp()) ORDER BY match_id FOR UPDATE SKIP LOCKED LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 t:=gen_random_uuid();
 UPDATE ace_doubles_review_private.jobs SET attempts=attempts+1,lease_token=t,lease_until=clock_timestamp()+interval '60 seconds' WHERE match_id=j.match_id;
 RETURN jsonb_build_object('match_id',j.match_id,'token',t,'snapshot',j.snapshot);
END $$;
CREATE OR REPLACE FUNCTION public.ace_doubles_finish_candidate_v1(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j ace_doubles_review_private.jobs%rowtype;res jsonb;v_now bigint;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 IF j.status NOT IN ('stored','settled') THEN RAISE EXCEPTION 'Archive not stored'; END IF;
 res:=public.ace_doubles_settle_candidate_v1(p_match_id);
 IF res->>'status'='completed' THEN
 SELECT game_total_seconds INTO v_now FROM public.get_game_clock_v1() LIMIT 1;
 IF v_now IS NULL THEN RAISE EXCEPTION 'Game clock unavailable'; END IF;
 UPDATE ace_doubles_review_private.archives SET settled_game_second=v_now WHERE match_id=p_match_id;
 END IF;
 UPDATE ace_doubles_review_private.jobs SET status='settled' WHERE match_id=p_match_id;
 RETURN res;
END $$;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.route_due_v1(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype; a public.tournament_doubles_teams%rowtype;b public.tournament_doubles_teams%rowtype;ids uuid[];snap jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id) THEN RETURN jsonb_build_object('status','already_owned'); END IF;
 IF m.status<>'scheduled' OR m.winner_team_id IS NOT NULL THEN RETURN jsonb_build_object('status','not_ready'); END IF;

 IF m.scheduled_start_minute IS NULL OR public.doubles_match_game_second_v1(m.id) IS NULL OR public.doubles_match_game_second_v1(m.id)>public.current_game_second_v1() THEN RETURN jsonb_build_object('status','not_due'); END IF;
 SELECT * INTO STRICT a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id;
 SELECT * INTO STRICT b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 OR a.world<>b.world THEN RAISE EXCEPTION 'Invalid participants'; END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_doubles_matches d JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id WHERE d.id<>m.id AND d.status='in_progress' AND (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids OR (d.competition_id=m.competition_id AND d.court_number=m.court_number))) THEN RETURN jsonb_build_object('status','held_active_doubles'); END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_matches s WHERE s.status='in_progress' AND (s.player1_id=ANY(ids) OR s.player2_id=ANY(ids) OR (s.competition_id=m.competition_id AND s.court_number=m.court_number))) THEN RETURN jsonb_build_object('status','held_active_singles'); END IF;
 IF EXISTS(
 SELECT 1 FROM public.tournament_doubles_matches d JOIN ace_doubles_review_private.archives ar ON ar.match_id=d.id AND ar.settled
 JOIN public.tournament_doubles_teams x ON x.id=d.team1_id JOIN public.tournament_doubles_teams y ON y.id=d.team2_id
 WHERE d.id<>m.id AND d.status='completed' AND (
 (ARRAY[x.player1_id,x.player2_id,y.player1_id,y.player2_id]&&ids AND public.current_game_second_v1()<coalesce(ar.settled_game_second,ar.reveal_game_second)+coalesce((SELECT ds.minimum_recovery_minutes FROM public.tournament_doubles_settings ds JOIN public.tournament_editions ed ON ed.tournament_series_id=ds.tournament_series_id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=ed.id WHERE wc.id=d.competition_id),180)*60)
 OR (d.competition_id=m.competition_id AND d.court_number=m.court_number AND public.current_game_second_v1()<coalesce(ar.settled_game_second,ar.reveal_game_second)+900)
 )) THEN RETURN jsonb_build_object('status','held_recovery'); END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.singles_conflict_v1(p_match_id uuid,p_game_second bigint) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_matches s CROSS JOIN public.tournament_doubles_matches d
 JOIN public.tournament_doubles_teams a ON a.id=d.team1_id JOIN public.tournament_doubles_teams b ON b.id=d.team2_id
 LEFT JOIN ace_doubles_review_private.archives ar ON ar.match_id=d.id
 WHERE s.id=p_match_id AND (
 (ARRAY[s.player1_id,s.player2_id]&&ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id]
  AND (d.status='in_progress' OR (d.status='completed' AND ar.settled AND p_game_second<coalesce(ar.settled_game_second,ar.reveal_game_second)+coalesce((SELECT ds.minimum_recovery_minutes FROM public.tournament_doubles_settings ds JOIN public.tournament_editions ed ON ed.tournament_series_id=ds.tournament_series_id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=ed.id WHERE wc.id=d.competition_id),180)*60)))
 OR (s.competition_id=d.competition_id AND s.court_number=d.court_number
  AND (d.status='in_progress' OR (d.status='completed' AND ar.settled AND p_game_second<coalesce(ar.settled_game_second,ar.reveal_game_second)+900)))
 ))
$$;
CREATE FUNCTION public.ace_doubles_watchdog_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE v_quarantine int;
BEGIN
 UPDATE ace_doubles_review_private.jobs SET status='quarantined',lease_token=NULL,lease_until=NULL
 WHERE status='reserved' AND attempts>=3 AND (lease_until IS NULL OR lease_until<=clock_timestamp());
 GET DIAGNOSTICS v_quarantine=ROW_COUNT;
 RETURN jsonb_build_object('quarantined_now',v_quarantine,'quarantined_total',(SELECT count(*) FROM ace_doubles_review_private.jobs WHERE status='quarantined'));
END $$;
CREATE FUNCTION public.ace_doubles_due_settlement_candidate_v1() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce(jsonb_agg(x.match_id ORDER BY x.match_id),'[]'::jsonb) FROM (
 SELECT j.match_id FROM ace_doubles_review_private.jobs j JOIN ace_doubles_review_private.archives a ON a.match_id=j.match_id
 WHERE j.status='stored' AND NOT a.settled AND a.reveal_game_second<=public.current_game_second_v1() ORDER BY j.match_id LIMIT 25
 ) x
$$;
REVOKE ALL ON FUNCTION public.ace_doubles_watchdog_candidate_v1(),public.ace_doubles_due_settlement_candidate_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_watchdog_candidate_v1(),public.ace_doubles_due_settlement_candidate_v1() TO service_role;
