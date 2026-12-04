-- Isolated operational release overlay, after model-version-review.sql.
ALTER TABLE ace_doubles_review_private.control ADD COLUMN worker_seen_at timestamptz, ADD COLUMN worker_paused boolean NOT NULL DEFAULT false;
CREATE FUNCTION public.ace_doubles_worker_heartbeat_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c ace_doubles_review_private.control%rowtype;
BEGIN
 UPDATE ace_doubles_review_private.control SET worker_seen_at=clock_timestamp() WHERE id RETURNING * INTO STRICT c;
 RETURN jsonb_build_object('paused',c.worker_paused,'admission_enabled',c.enabled);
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
 -- Selected candidate matches must wait for a live worker, never fall back.
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE id AND NOT worker_paused AND worker_seen_at>clock_timestamp()-interval '30 seconds') THEN RETURN jsonb_build_object('status','worker_unavailable'); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $$;
-- Pause only prevents fresh claims; stored jobs remain drainable when resumed.
CREATE OR REPLACE FUNCTION public.ace_doubles_claim_versioned_candidate_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE j jsonb;model text;
BEGIN
 PERFORM 1 FROM ace_doubles_review_private.control WHERE id AND NOT worker_paused FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 j:=public.ace_doubles_claim_candidate_v1();
 IF j IS NULL THEN RETURN NULL; END IF;
 SELECT profile_model INTO STRICT model FROM ace_doubles_review_private.jobs WHERE match_id=(j->>'match_id')::uuid;
 RETURN j||jsonb_build_object('profile_model',model);
END $$;
REVOKE ALL ON FUNCTION public.ace_doubles_worker_heartbeat_candidate_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_doubles_worker_heartbeat_candidate_v1() TO service_role;
REVOKE ALL ON FUNCTION ace_doubles_review_private.route_due_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
