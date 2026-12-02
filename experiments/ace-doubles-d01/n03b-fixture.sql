-- Extension of disposable N03 fixture, never production.
ALTER TABLE public.tournament_doubles_matches ADD COLUMN scheduled_start_minute int, ADD COLUMN court_number int;
UPDATE public.tournament_doubles_matches SET status='scheduled',scheduled_start_minute=600,court_number=1 WHERE id IN (n03_id(21),n03_id(22));
CREATE FUNCTION public.current_game_second_v1() RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT sec FROM public.n03_clock $$;
CREATE FUNCTION public.doubles_match_game_second_v1(uuid) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT 10000::bigint $$;
CREATE TABLE public.n03_legacy_calls(match_id uuid PRIMARY KEY);
CREATE FUNCTION public.simulate_doubles_match_v1(p_match_id uuid) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.tournament_doubles_matches WHERE id=p_match_id AND status='scheduled') THEN RETURN '{"status":"not_ready"}'; END IF;
 INSERT INTO public.n03_legacy_calls VALUES(p_match_id); RETURN '{"status":"completed"}'; END $$;
CREATE FUNCTION ace_doubles_review_private.resolve_snapshot_v1(p_match_id uuid) RETURNS jsonb LANGUAGE sql STABLE AS $$
 SELECT jsonb_build_object('match_id',p_match_id,'surface','hard','seed',8,'teamIds',jsonb_build_array(m.team1_id,m.team2_id),'rules',jsonb_build_object('noAd',true,'decidingSet','matchTiebreak','firstServer',0,'decidingReceiver',jsonb_build_array(0,0)),
 'teams',jsonb_build_array(
 (SELECT jsonb_agg(jsonb_build_object('id',p,'skills',jsonb_build_object('serve',65,'return_skill',65,'volley',65,'forehand',65,'backhand',65,'movement',65,'stamina',65,'focus',65,'smash',65,'fatigue',0)) ORDER BY ord) FROM unnest(ARRAY[a.player1_id,a.player2_id]) WITH ORDINALITY AS x(p,ord)),
 (SELECT jsonb_agg(jsonb_build_object('id',p,'skills',jsonb_build_object('serve',65,'return_skill',65,'volley',65,'forehand',65,'backhand',65,'movement',65,'stamina',65,'focus',65,'smash',65,'fatigue',0)) ORDER BY ord) FROM unnest(ARRAY[b.player1_id,b.player2_id]) WITH ORDINALITY AS x(p,ord))))
 FROM public.tournament_doubles_matches m JOIN public.tournament_doubles_teams a ON a.id=m.team1_id JOIN public.tournament_doubles_teams b ON b.id=m.team2_id WHERE m.id=p_match_id
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.resolve_snapshot_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
