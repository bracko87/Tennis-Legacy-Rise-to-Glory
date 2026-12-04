-- Doubles production expansion. Preserve all Ace singles runtime and jobs.
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
SELECT pg_advisory_xact_lock(171106,20261117);
DO $guard$ DECLARE x record; BEGIN
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status<>'settled') OR EXISTS(SELECT 1 FROM public.tournament_doubles_matches WHERE status='in_progress') THEN RAISE EXCEPTION 'Doubles runtime must be drained before changing routing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.archives WHERE match_id='1fcc2829-03e5-438f-ac62-7ecc4655f465' AND settled) THEN RAISE EXCEPTION 'Successful pilot missing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM cron.job WHERE jobname='ace-doubles-worker-tick' AND active) OR NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.hosted_control WHERE id AND enabled) THEN RAISE EXCEPTION 'Hosted worker not configured'; END IF;
 FOR x IN SELECT * FROM (VALUES
 ('ace_doubles_review_private.enqueue_hosted_tick_v1(boolean)','2295fbe9d70f551ef622fed4032105cd'),
 ('ace_doubles_review_private.resolve_snapshot_v1(uuid)','bfdbf5cdb7b75f01a15bbbe2afb227c0'),
 ('ace_doubles_review_private.route_due_v1(uuid)','373f7c61a78e1daa9c27d8d83a65db9e'),
 ('public.clear_tournament_doubles_match_tactic_v1(uuid,uuid)','cb81f49c648cd664725fa992f7be6fca'),
 ('public.save_tournament_doubles_match_tactic_v1(uuid,uuid,text,text,text,text,text,text,text,text)','3b352289be5abda4d29e4d8a471d102d')
 ) v(signature,hash) LOOP
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(x.signature)) IS DISTINCT FROM x.hash THEN RAISE EXCEPTION 'Function drift: %',x.signature; END IF;
 END LOOP;
END $guard$;
ALTER TABLE ace_doubles_review_private.control ADD COLUMN auto_enabled boolean NOT NULL DEFAULT false;
CREATE TABLE ace_doubles_review_private.category_scoring_policy(
 category_code text PRIMARY KEY,
 no_ad boolean NOT NULL,
 deciding_set text NOT NULL CHECK(deciding_set IN ('matchTiebreak','fullSet'))
);
ALTER TABLE ace_doubles_review_private.category_scoring_policy ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ace_doubles_review_private.category_scoring_policy FROM PUBLIC,anon,authenticated,service_role;
-- Explicit in-game scoring policy. Full-set Grand Slam format uses existing seven-point set tiebreak logic.
INSERT INTO ace_doubles_review_private.category_scoring_policy VALUES
 ('challenger_100',true,'matchTiebreak'),('challenger_125',true,'matchTiebreak'),
 ('tour_250',true,'matchTiebreak'),('tour_500',true,'matchTiebreak'),
 ('masters_1000',true,'matchTiebreak'),('grand_slam_2000',false,'fullSet'),
 ('national_team',true,'matchTiebreak');
CREATE FUNCTION ace_doubles_review_private.auto_enroll_match_v1(p_match_id uuid) RETURNS boolean
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE m record; p ace_doubles_review_private.category_scoring_policy%rowtype;
BEGIN
 SELECT d.id,d.competition_id,d.round_number,d.status,d.team1_id,d.team2_id,s.category_code
 INTO m FROM public.tournament_doubles_matches d
 JOIN public.tournament_world_competitions w ON w.id=d.competition_id
 JOIN public.tournament_editions e ON e.id=w.tournament_edition_id
 JOIN public.tournament_series s ON s.id=e.tournament_series_id
 WHERE d.id=p_match_id;
 IF NOT FOUND OR m.status<>'scheduled' OR m.team1_id IS NULL OR m.team2_id IS NULL OR m.team1_id=m.team2_id THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=m.id) THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.scoring_formats f WHERE f.competition_id=m.competition_id AND f.round_number=m.round_number) THEN
  SELECT * INTO p FROM ace_doubles_review_private.category_scoring_policy
   WHERE category_code=CASE WHEN ace_doubles_review_private.is_national_archive_context_v1(m.id) THEN 'national_team' ELSE m.category_code END;
  IF NOT FOUND THEN RETURN false; END IF;
  INSERT INTO ace_doubles_review_private.scoring_formats(competition_id,round_number,no_ad,deciding_set)
   VALUES(m.competition_id,m.round_number,p.no_ad,p.deciding_set) ON CONFLICT DO NOTHING;
 END IF;
 INSERT INTO ace_doubles_review_private.selection(match_id) VALUES(m.id) ON CONFLICT DO NOTHING;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.auto_enroll_match_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION ace_doubles_review_private.enqueue_hosted_tick_v1(p_probe boolean DEFAULT false)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
DECLARE h ace_doubles_review_private.hosted_control%rowtype;c ace_doubles_review_private.control%rowtype;ticket text;request_id bigint;v_now bigint:=public.current_game_second_v1();
BEGIN
 SELECT * INTO STRICT h FROM ace_doubles_review_private.hosted_control WHERE id FOR UPDATE;
 IF NOT h.enabled OR h.endpoint IS NULL OR h.running_until>clock_timestamp() OR h.ticket_expires_at>clock_timestamp() THEN RETURN NULL; END IF;
 SELECT * INTO STRICT c FROM ace_doubles_review_private.control WHERE id;
 IF c.worker_paused THEN RETURN NULL; END IF;
 IF NOT p_probe AND c.enabled AND c.auto_enabled THEN
  PERFORM ace_doubles_review_private.auto_enroll_match_v1(m.id)
   FROM public.tournament_doubles_matches m
   WHERE m.status='scheduled' AND m.team1_id IS NOT NULL AND m.team2_id IS NOT NULL
    AND m.scheduled_start_minute IS NOT NULL
    AND public.doubles_match_game_second_v1(m.id)<=v_now+900
    AND NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection s WHERE s.match_id=m.id)
    AND NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=m.id)
   ORDER BY public.doubles_match_game_second_v1(m.id),m.id LIMIT 100;
 END IF;
 IF p_probe THEN
  IF c.enabled OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status IN ('reserved','stored')) THEN RAISE EXCEPTION 'Hosted probe requires disabled, drained admission'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs WHERE status IN ('reserved','stored'))
  AND NOT (c.enabled AND EXISTS(SELECT 1 FROM ace_doubles_review_private.selection s JOIN public.tournament_doubles_matches m ON m.id=s.match_id WHERE m.status='scheduled' AND public.doubles_match_game_second_v1(m.id)<=v_now+900 AND NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=m.id))) THEN RETURN NULL;
 END IF;
 ticket:=encode(extensions.gen_random_bytes(32),'hex');
 UPDATE ace_doubles_review_private.hosted_control SET ticket_hash=encode(sha256(convert_to(ticket,'UTF8')),'hex'),ticket_expires_at=clock_timestamp()+interval '30 seconds',running_hash=NULL,running_until=NULL WHERE id;
 SELECT net.http_post(url:=h.endpoint,headers:=jsonb_build_object('Content-Type','application/json','x-ace-doubles-ticket',ticket),body:='{}'::jsonb,timeout_milliseconds:=90000) INTO request_id;
 RETURN request_id;
END $function$;

CREATE OR REPLACE FUNCTION ace_doubles_review_private.resolve_snapshot_v1(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
DECLARE m public.tournament_doubles_matches%rowtype;a public.tournament_doubles_teams%rowtype;b public.tournament_doubles_teams%rowtype;
 f ace_doubles_review_private.scoring_formats%rowtype;p public.players%rowtype;k public.player_skills%rowtype;
 ids uuid[];pid uuid;surface_name text;match_sec bigint;now_sec bigint;eq jsonb;ta jsonb;skills jsonb;eq_out jsonb;profiles jsonb:='[]';n text;v numeric;
BEGIN
 SELECT * INTO m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF NOT FOUND OR m.status<>'scheduled' OR m.winner_team_id IS NOT NULL OR m.scheduled_start_minute IS NULL OR m.court_number IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO f FROM ace_doubles_review_private.scoring_formats WHERE competition_id=m.competition_id AND round_number=m.round_number;
 IF NOT FOUND THEN RETURN NULL; END IF;
 match_sec:=public.doubles_match_game_second_v1(m.id);now_sec:=public.current_game_second_v1();
 IF match_sec IS NULL OR now_sec IS NULL OR now_sec<match_sec THEN RETURN NULL; END IF;
 SELECT * INTO a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id AND status='active' FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id AND status='active' FOR SHARE;
 IF NOT FOUND OR a.world<>b.world THEN RETURN NULL; END IF;
 ids:=ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id];
 IF (SELECT count(DISTINCT x) FROM unnest(ids) x)<>4 THEN RETURN NULL; END IF;
 SELECT lower(ts.surface) INTO surface_name FROM public.tournament_world_competitions wc JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id WHERE wc.id=m.competition_id;
 IF surface_name IS NULL OR surface_name NOT IN ('hard','clay','grass','carpet') THEN RETURN NULL; END IF;
 -- A national match requires the existing revealed and nonterminal fixture link.
 IF ace_doubles_review_private.is_national_archive_context_v1(m.id) THEN
  IF (SELECT count(*) FROM public.national_team_fixture_match_slots x WHERE x.engine_doubles_match_id=m.id)<>1 OR NOT EXISTS(
   SELECT 1 FROM public.national_team_fixture_match_slots x
   JOIN public.national_team_fixtures nf ON nf.id=x.fixture_id
   JOIN public.national_team_engine_competitions c ON c.fixture_id=nf.id AND c.competition_id=m.competition_id
   JOIN public.national_team_lineups hl ON hl.fixture_id=nf.id AND hl.association_id=nf.home_association_id
   JOIN public.national_team_lineups al ON al.fixture_id=nf.id AND al.association_id=nf.away_association_id
   WHERE x.engine_doubles_match_id=m.id AND x.status='scheduled' AND x.winner_association_id IS NULL AND nf.status IN ('ready','in_progress')
   AND hl.status IN ('locked','auto_locked') AND al.status IN ('locked','auto_locked') AND hl.revealed_at_game_second IS NOT NULL AND al.revealed_at_game_second IS NOT NULL
   AND ARRAY[x.home_player1_id,x.home_player2_id,x.away_player1_id,x.away_player2_id]=ids
  ) THEN RETURN NULL; END IF;
 END IF;
 FOREACH pid IN ARRAY ids LOOP
  SELECT * INTO p FROM public.players WHERE id=pid;
  IF NOT FOUND OR p.world<>a.world OR p.player_type NOT IN ('human','ai') THEN RETURN NULL; END IF;
  IF p.player_type='human' AND NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=p.owner_user_id AND u.is_anonymous=false) THEN RETURN NULL; END IF;
  IF public.player_tournament_blocked_by_health_v1(pid,(now_sec/86400)::int) IS DISTINCT FROM false THEN RETURN NULL; END IF;
  SELECT * INTO k FROM public.player_skills WHERE player_id=pid;
  IF NOT FOUND THEN RETURN NULL; END IF;
  skills:='{}';eq_out:='{}';
  FOREACH n IN ARRAY ARRAY['serve','return_skill','volley','forehand','backhand','movement','stamina','focus','smash','fatigue'] LOOP
   v:=(to_jsonb(k)->>n)::numeric;
   IF v IS NULL OR v NOT BETWEEN 0 AND 100 THEN RETURN NULL; END IF;
   skills:=skills||jsonb_build_object(n,v);
  END LOOP;
  eq:=public.get_equipment_match_modifiers_readonly_v2(pid,surface_name);
  IF jsonb_typeof(eq) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  FOREACH n IN ARRAY ARRAY['serve_pct','return_pct','rally_pct','net_pct','movement_pct','stamina_pct','focus_pct'] LOOP
   v:=coalesce((eq->>n)::numeric,0);
   IF v NOT BETWEEN -50 AND 50 THEN RETURN NULL; END IF;
   eq_out:=eq_out||jsonb_build_object(n,v);
  END LOOP;
  ta:=public.get_effective_doubles_match_tactic_internal_v1(pid,m.id);
  IF jsonb_typeof(ta) IS DISTINCT FROM 'object' OR NOT (ta ?& ARRAY['approach','rally','serve','returnGame','courtPosition','target','risk']) THEN RETURN NULL; END IF;
  profiles:=profiles||jsonb_build_array(jsonb_build_object('id',pid,'skills',skills,'equipment',eq_out,'tactic',jsonb_build_object(
   'approach',ta->'approach','rally',ta->'rally','serve',ta->'serve','returnGame',ta->'returnGame','courtPosition',ta->'courtPosition','target',ta->'target','risk',ta->'risk')));
 END LOOP;
 RETURN jsonb_build_object('match_id',m.id,'teamIds',jsonb_build_array(a.id,b.id),'surface',surface_name,
 'seed',floor(random()*4294967296)::bigint,'rules',jsonb_build_object('noAd',f.no_ad,'decidingSet',f.deciding_set,'firstServer',floor(random()*4)::int,'decidingReceiver',jsonb_build_array(0,0)),
 'teams',jsonb_build_array(jsonb_build_array(profiles->0,profiles->1),jsonb_build_array(profiles->2,profiles->3)));
END $function$;

CREATE OR REPLACE FUNCTION ace_doubles_review_private.route_due_v1(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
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
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE enabled) THEN RETURN public.simulate_doubles_match_v1(p_match_id); END IF;
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE id AND auto_enabled) THEN
  IF NOT ace_doubles_review_private.auto_enroll_match_v1(p_match_id) THEN RETURN jsonb_build_object('status','format_unconfigured'); END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection WHERE match_id=p_match_id) THEN RETURN public.simulate_doubles_match_v1(p_match_id);
 END IF;
 -- Selected candidate matches must wait for a live worker, never fall back.
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.control WHERE id AND NOT worker_paused AND worker_seen_at>clock_timestamp()-interval '30 seconds') THEN RETURN jsonb_build_object('status','worker_unavailable'); END IF;
 -- No reservation until a trusted snapshot resolver returns an eligible snapshot.
 snap:=ace_doubles_review_private.resolve_snapshot_v1(p_match_id);
 IF snap IS NULL OR snap->>'match_id' IS DISTINCT FROM p_match_id::text THEN RETURN jsonb_build_object('status','snapshot_unavailable'); END IF;
 INSERT INTO ace_doubles_review_private.jobs(match_id,snapshot,status) VALUES(p_match_id,snap,'reserved');
 UPDATE public.tournament_doubles_matches SET status='in_progress',started_at=coalesce(started_at,now()),updated_at=now() WHERE id=p_match_id;
 RETURN jsonb_build_object('status','reserved');
END $function$;

CREATE OR REPLACE FUNCTION public.clear_tournament_doubles_match_tactic_v1(p_player_id uuid, p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_state jsonb;
begin
  PERFORM public.assert_my_tennis_guest_access_v1();
  if v_uid is null then raise exception 'Authentication required.'; end if;

  v_state:=public.get_tournament_doubles_match_tactic_v1(p_player_id,p_match_id);
  if not coalesce((v_state->>'editable')::boolean,false) then
    raise exception 'Doubles tactics are locked for this match.';
  end if;
  -- Serialize authorized tactic changes with the match snapshot at reservation.
  PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
  v_state:=public.get_tournament_doubles_match_tactic_v1(p_player_id,p_match_id);
  IF NOT coalesce((v_state->>'editable')::boolean,false) THEN RAISE EXCEPTION 'Doubles tactics are locked for this match.'; END IF;

  delete from public.player_doubles_match_tactics
  where owner_user_id=v_uid
    and player_id=p_player_id
    and match_id=p_match_id;

  return public.get_tournament_doubles_match_tactic_v1(p_player_id,p_match_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.save_tournament_doubles_match_tactic_v1(p_player_id uuid, p_match_id uuid, p_tactic_preset text, p_tactic_approach text, p_tactic_rally text, p_tactic_serve text, p_tactic_return text, p_tactic_court_position text, p_tactic_target text, p_tactic_risk text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_state jsonb;
begin
  PERFORM public.assert_my_tennis_guest_access_v1();
  if v_uid is null then raise exception 'Authentication required.'; end if;

  v_state:=public.get_tournament_doubles_match_tactic_v1(p_player_id,p_match_id);
  if not coalesce((v_state->>'editable')::boolean,false) then
    raise exception 'Doubles tactics are locked for this match.';
  end if;
  -- Serialize authorized tactic changes with the match snapshot at reservation.
  PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
  v_state:=public.get_tournament_doubles_match_tactic_v1(p_player_id,p_match_id);
  IF NOT coalesce((v_state->>'editable')::boolean,false) THEN RAISE EXCEPTION 'Doubles tactics are locked for this match.'; END IF;

  if p_tactic_preset not in ('Balanced','Attack','Counterpunch','Serve + 1','Defensive / Grind','Net Attack','Custom')
     or p_tactic_approach not in ('Defensive','Balanced','Aggressive')
     or p_tactic_rally not in ('Shorten points','Balanced rallies','Extend rallies')
     or p_tactic_serve not in ('Safe first serve','Balanced','Power serving','Serve + 1')
     or p_tactic_return not in ('Safe return','Balanced','Aggressive return','Attack second serve')
     or p_tactic_court_position not in ('Deep baseline','Normal baseline','Inside baseline','Net attack')
     or p_tactic_target not in ('Automatic','Backhand','Forehand','Movement','Stamina','Second serve')
     or p_tactic_risk not in ('Safe','Balanced','Aggressive') then
    raise exception 'Invalid doubles tactic selection.';
  end if;

  insert into public.player_doubles_match_tactics(
    owner_user_id,player_id,match_id,
    tactic_preset,tactic_approach,tactic_rally,tactic_serve,
    tactic_return,tactic_court_position,tactic_target,tactic_risk
  )
  values(
    v_uid,p_player_id,p_match_id,
    p_tactic_preset,p_tactic_approach,p_tactic_rally,p_tactic_serve,
    p_tactic_return,p_tactic_court_position,p_tactic_target,p_tactic_risk
  )
  on conflict(player_id,match_id) do update
  set owner_user_id=excluded.owner_user_id,
      tactic_preset=excluded.tactic_preset,
      tactic_approach=excluded.tactic_approach,
      tactic_rally=excluded.tactic_rally,
      tactic_serve=excluded.tactic_serve,
      tactic_return=excluded.tactic_return,
      tactic_court_position=excluded.tactic_court_position,
      tactic_target=excluded.tactic_target,
      tactic_risk=excluded.tactic_risk,
      updated_at=now();

  return public.get_tournament_doubles_match_tactic_v1(p_player_id,p_match_id);
end;
$function$;

DO $verify$ DECLARE n int; BEGIN
 IF ace_doubles_review_private.auto_enroll_match_v1('1fcc2829-03e5-438f-ac62-7ecc4655f465') THEN RAISE EXCEPTION 'Completed match reenrolled'; END IF;
 IF has_schema_privilege('authenticated','ace_doubles_review_private','USAGE') OR has_function_privilege('authenticated','ace_doubles_review_private.auto_enroll_match_v1(uuid)','EXECUTE') OR has_function_privilege('anon','ace_doubles_review_private.auto_enroll_match_v1(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Unsafe enrollment grant'; END IF;
 -- Enroll all presently scheduled matches; no reservation, simulation, or settlement here.
 PERFORM ace_doubles_review_private.auto_enroll_match_v1(m.id) FROM public.tournament_doubles_matches m
 WHERE m.status='scheduled' AND m.team1_id IS NOT NULL AND m.team2_id IS NOT NULL;
 SELECT count(*) INTO n FROM public.tournament_doubles_matches m WHERE m.status='scheduled' AND m.team1_id IS NOT NULL AND m.team2_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.selection s JOIN ace_doubles_review_private.scoring_formats f ON f.competition_id=m.competition_id AND f.round_number=m.round_number WHERE s.match_id=m.id);
 IF n<>0 THEN RAISE EXCEPTION '% current matches lack scoring configuration',n; END IF;
 IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.scoring_formats f JOIN public.tournament_doubles_matches m ON m.competition_id=f.competition_id AND m.round_number=f.round_number WHERE m.id='a770247e-58c2-4e84-ab34-275fd3459c07' AND f.no_ad AND f.deciding_set='matchTiebreak') THEN RAISE EXCEPTION 'ATP next final not configured'; END IF;
 IF (SELECT count(*) FROM ace_doubles_review_private.jobs WHERE status='settled')<>1 OR (SELECT count(*) FROM ace_doubles_review_private.archives WHERE settled)<>1 THEN RAISE EXCEPTION 'Pilot records changed'; END IF;
 UPDATE ace_doubles_review_private.control SET auto_enabled=true WHERE id AND enabled AND NOT worker_paused;
 IF NOT FOUND THEN RAISE EXCEPTION 'Doubles admission was disabled'; END IF;
END $verify$;
