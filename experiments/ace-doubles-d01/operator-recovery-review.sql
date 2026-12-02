-- N03-H review only, after N03-G; not a migration.
ALTER TABLE ace_doubles_review_private.jobs ADD COLUMN recovery_count int NOT NULL DEFAULT 0 CHECK(recovery_count BETWEEN 0 AND 1);
CREATE TABLE ace_doubles_review_private.recovery_audit(
 request_id uuid PRIMARY KEY,match_id uuid NOT NULL REFERENCES ace_doubles_review_private.jobs(match_id),
 reason text NOT NULL,operator_role text NOT NULL,requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 previous_attempts int NOT NULL, UNIQUE(match_id)
);
ALTER TABLE ace_doubles_review_private.recovery_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.recovery_audit FROM PUBLIC,anon,authenticated,service_role;
-- Read-only operator view. Never returns seeds, tactics, events, or lease credentials.
CREATE FUNCTION ace_doubles_review_private.operator_status_v1() RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT jsonb_build_object('admission_enabled',coalesce((SELECT enabled FROM ace_doubles_review_private.control WHERE id),false),
 'counts',jsonb_build_object('reserved',count(*) FILTER(WHERE j.status='reserved'),'stored',count(*) FILTER(WHERE j.status='stored'),'settled',count(*) FILTER(WHERE j.status='settled'),'quarantined',count(*) FILTER(WHERE j.status='quarantined')),
 'expired_leases',count(*) FILTER(WHERE j.status='reserved' AND j.lease_until<=clock_timestamp()),
 'quarantined',coalesce(jsonb_agg(jsonb_build_object('match_id',j.match_id,'attempts',j.attempts,'recovery_count',j.recovery_count,'match_status',m.status)) FILTER(WHERE j.status='quarantined'),'[]'::jsonb))
 FROM ace_doubles_review_private.jobs j JOIN public.tournament_doubles_matches m ON m.id=j.match_id
$$;
-- Explicit operator-only retry. Caller must be database owner; no public RPC or service role grant.
-- Keep original snapshot and exclusive ownership. A second recovery requires separate investigation.
CREATE FUNCTION ace_doubles_review_private.recover_quarantined_v1(p_match_id uuid,p_request_id uuid,p_reason text) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m public.tournament_doubles_matches%rowtype;j ace_doubles_review_private.jobs%rowtype;
 a ace_doubles_review_private.recovery_audit%rowtype;ids uuid[];snapshot_ids uuid[];national boolean;
BEGIN
 IF p_request_id IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 500 THEN RAISE EXCEPTION 'Recovery request requires a reason and ID'; END IF;
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 SELECT * INTO STRICT j FROM ace_doubles_review_private.jobs WHERE match_id=p_match_id FOR UPDATE;
 SELECT * INTO a FROM ace_doubles_review_private.recovery_audit WHERE request_id=p_request_id;
 IF FOUND THEN
  IF a.match_id IS DISTINCT FROM p_match_id OR a.reason IS DISTINCT FROM btrim(p_reason) THEN RAISE EXCEPTION 'Recovery request ID already used'; END IF;
  RETURN jsonb_build_object('status','already_rearmed','match_id',p_match_id);
 END IF;
 IF j.status<>'quarantined' OR j.recovery_count<>0 OR j.attempts<3 OR j.lease_token IS NOT NULL OR j.lease_until IS NOT NULL THEN RAISE EXCEPTION 'Job not recoverable'; END IF;
 IF m.status<>'in_progress' OR m.winner_team_id IS NOT NULL OR EXISTS(SELECT 1 FROM ace_doubles_review_private.archives WHERE match_id=p_match_id) THEN RAISE EXCEPTION 'Match or archive changed'; END IF;
 IF j.snapshot->>'match_id' IS DISTINCT FROM p_match_id::text OR j.snapshot->'teamIds' IS DISTINCT FROM jsonb_build_array(m.team1_id,m.team2_id) THEN RAISE EXCEPTION 'Snapshot identity mismatch'; END IF;
 SELECT ARRAY[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id] INTO ids FROM public.tournament_doubles_teams t1 CROSS JOIN public.tournament_doubles_teams t2 WHERE t1.id=m.team1_id AND t2.id=m.team2_id AND t1.competition_id=m.competition_id AND t2.competition_id=m.competition_id;
 snapshot_ids:=ARRAY[(j.snapshot#>>'{teams,0,0,id}')::uuid,(j.snapshot#>>'{teams,0,1,id}')::uuid,(j.snapshot#>>'{teams,1,0,id}')::uuid,(j.snapshot#>>'{teams,1,1,id}')::uuid];
 IF ids IS NULL OR ids IS DISTINCT FROM snapshot_ids OR (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 THEN RAISE EXCEPTION 'Participants changed'; END IF;
 national:=m.schedule_reason='national_team' OR EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id);
 IF national AND ((SELECT count(*) FROM public.national_team_fixture_match_slots x WHERE x.engine_doubles_match_id=m.id)<>1 OR NOT EXISTS(
 SELECT 1 FROM public.national_team_fixture_match_slots x JOIN public.national_team_fixtures f ON f.id=x.fixture_id JOIN public.national_team_engine_competitions c ON c.fixture_id=f.id AND c.competition_id=m.competition_id
 WHERE x.engine_doubles_match_id=m.id AND x.status='scheduled' AND x.winner_association_id IS NULL AND f.status IN ('ready','in_progress') AND ARRAY[x.home_player1_id,x.home_player2_id,x.away_player1_id,x.away_player2_id]=ids
 )) THEN RAISE EXCEPTION 'National match no longer eligible'; END IF;
 INSERT INTO ace_doubles_review_private.recovery_audit(request_id,match_id,reason,operator_role,previous_attempts) VALUES(p_request_id,p_match_id,btrim(p_reason),current_user,j.attempts);
 UPDATE ace_doubles_review_private.jobs SET status='reserved',attempts=0,recovery_count=1 WHERE match_id=p_match_id;
 RETURN jsonb_build_object('status','rearmed','match_id',p_match_id);
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.operator_status_v1(),ace_doubles_review_private.recover_quarantined_v1(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
