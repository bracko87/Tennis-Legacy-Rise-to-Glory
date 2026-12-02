\set ON_ERROR_STOP on
-- Run only against a disposable database.
BEGIN;
CREATE SCHEMA auth;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
CREATE TABLE public.tournament_draw_publications (competition_id uuid PRIMARY KEY, qualifying_seed_count smallint NOT NULL);
CREATE TABLE public.tournament_qualifier_slots (
 competition_id uuid, bracket_slot smallint, resolved boolean, filled_player_id uuid
);
CREATE TABLE public.tournament_entries (competition_id uuid, player_id uuid, ranking_position_snapshot integer);
CREATE TABLE public.fixture_draw (
 competition_id uuid, draw_type text, round_number smallint, match_number smallint,
 player1_id uuid, player2_id uuid, player1_seed smallint, player2_seed smallint,
 match_status text
);
CREATE FUNCTION public.get_tournament_draw_v1(p_competition_id uuid)
RETURNS SETOF public.fixture_draw LANGUAGE sql STABLE AS $$
 SELECT * FROM public.fixture_draw WHERE competition_id=p_competition_id
$$;
\ir ../supabase/migrations/20261202081500_tournament_qualifier_draw_display_v1.sql
-- Six slots: two pending, two filled, one resolved with no winner, one pending.
INSERT INTO public.tournament_draw_publications VALUES ('00000000-0000-0000-0000-000000000001', 2);
INSERT INTO public.tournament_qualifier_slots VALUES
 ('00000000-0000-0000-0000-000000000001',1,false,null),
 ('00000000-0000-0000-0000-000000000001',3,false,null),
 ('00000000-0000-0000-0000-000000000001',5,true,'00000000-0000-0000-0000-000000000011'),
 ('00000000-0000-0000-0000-000000000001',7,true,'00000000-0000-0000-0000-000000000014'),
 ('00000000-0000-0000-0000-000000000001',9,true,null),
 ('00000000-0000-0000-0000-000000000001',12,false,null);
INSERT INTO public.tournament_entries
SELECT '00000000-0000-0000-0000-000000000001'::uuid, ('00000000-0000-0000-0000-0000000000'||lpad(n::text,2,'0'))::uuid, n
FROM generate_series(11,14) n;
INSERT INTO public.fixture_draw VALUES
 ('00000000-0000-0000-0000-000000000001','qualification',1,1,'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000013',null,null,'completed'),
 ('00000000-0000-0000-0000-000000000001','qualification',1,2,'00000000-0000-0000-0000-000000000012','00000000-0000-0000-0000-000000000014',2,null,'completed'),
 ('00000000-0000-0000-0000-000000000001','main_draw',1,1,null,'00000000-0000-0000-0000-000000000021',null,1,'scheduled'),
 ('00000000-0000-0000-0000-000000000001','main_draw',1,2,null,'00000000-0000-0000-0000-000000000022',null,2,'scheduled'),
 ('00000000-0000-0000-0000-000000000001','main_draw',1,3,'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000023',null,null,'completed'),
 ('00000000-0000-0000-0000-000000000001','main_draw',1,4,'00000000-0000-0000-0000-000000000014','00000000-0000-0000-0000-000000000024',null,null,'scheduled'),
 ('00000000-0000-0000-0000-000000000001','main_draw',1,5,null,'00000000-0000-0000-0000-000000000025',null,3,'bye'),
 ('00000000-0000-0000-0000-000000000001','main_draw',1,6,'00000000-0000-0000-0000-000000000026',null,null,null,'scheduled'),
 ('00000000-0000-0000-0000-000000000001','main_draw',2,2,'00000000-0000-0000-0000-000000000011',null,null,null,'scheduled'),
 ('00000000-0000-0000-0000-000000000002','main_draw',1,1,null,'00000000-0000-0000-0000-000000000011',null,null,'scheduled');
DO $$
BEGIN
 IF has_function_privilege('anon','public.get_tournament_draw_display_v1(uuid)','EXECUTE') THEN RAISE EXCEPTION 'anon must not execute'; END IF;
 IF NOT has_function_privilege('authenticated','public.get_tournament_draw_display_v1(uuid)','EXECUTE') THEN RAISE EXCEPTION 'authenticated must execute'; END IF;
 BEGIN
  PERFORM public.get_tournament_draw_display_v1('00000000-0000-0000-0000-000000000001');
  RAISE EXCEPTION 'missing authentication check';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000099',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d jsonb; r jsonb;
BEGIN
 d := public.get_tournament_draw_display_v1('00000000-0000-0000-0000-000000000001');
 IF jsonb_array_length(d) <> 9 THEN RAISE EXCEPTION 'draw row count'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(d) x WHERE (x->>'player1_pending_qualifier')::boolean OR (x->>'player2_pending_qualifier')::boolean) <> 3 THEN RAISE EXCEPTION 'pending slots'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(d) x WHERE x->>'draw_type'='main_draw' AND x->>'round_number'='1' AND x->>'match_number'='6';
 IF r->>'player2_pending_qualifier' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'second side pending'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(d) x WHERE x->>'draw_type'='main_draw' AND x->>'match_number'='5';
 IF r->>'player1_pending_qualifier' IS DISTINCT FROM 'false' OR r->>'match_status' IS DISTINCT FROM 'bye' THEN RAISE EXCEPTION 'genuine bye'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(d) x WHERE x->>'draw_type'='main_draw' AND x->>'round_number'='2';
 IF r->>'player1_qualifier' IS DISTINCT FROM 'true' OR r->>'player2_pending_qualifier' IS DISTINCT FROM 'false' OR r->>'player1_seed' IS NOT NULL THEN RAISE EXCEPTION 'later round marker'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(d) x WHERE x->>'draw_type'='qualification' AND x->>'match_number'='1';
 IF r->>'player1_seed' IS DISTINCT FROM '1' OR r->>'player1_qualifier' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'original seed not restored'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(d) x WHERE x->>'draw_type'='qualification' AND x->>'match_number'='2';
 IF r->>'player1_seed' IS DISTINCT FROM '2' OR r->>'player2_seed' IS NOT NULL THEN RAISE EXCEPTION 'wrong seed assigned to unseeded qualifier'; END IF;
 d := public.get_tournament_draw_display_v1('00000000-0000-0000-0000-000000000002');
 IF d->0->>'player2_qualifier' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'cross-competition qualifier leak'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
