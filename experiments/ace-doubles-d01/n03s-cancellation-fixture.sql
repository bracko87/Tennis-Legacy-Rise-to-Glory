-- Disposable test fixture with genuine function bodies under test.
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE FUNCTION public.n03s_id(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
CREATE TABLE public.national_team_fixture_formats(code text PRIMARY KEY,matches_to_win int,allow_dead_rubber_cancel boolean);
CREATE TABLE public.national_team_windows(id uuid PRIMARY KEY,season_number int);
CREATE TABLE public.national_team_fixtures(id uuid PRIMARY KEY,window_id uuid,division_id uuid,home_association_id uuid,away_association_id uuid,format_code text,status text,home_match_wins int DEFAULT 0,away_match_wins int DEFAULT 0,winner_association_id uuid,completion_reason text,completed_game_day int,updated_at timestamptz);
CREATE TABLE public.national_team_fixture_match_slots(id uuid PRIMARY KEY,fixture_id uuid,slot_order int,discipline text,status text,engine_match_id uuid,engine_doubles_match_id uuid,winner_association_id uuid,updated_at timestamptz);
CREATE TABLE public.tournament_matches(id uuid PRIMARY KEY,status text,completed_at timestamptz,updated_at timestamptz);
CREATE TABLE public.tournament_doubles_matches(id uuid PRIMARY KEY,status text,completion_reason text,completed_at timestamptz,updated_at timestamptz);
CREATE TABLE public.national_team_division_standings(division_id uuid,season_number int,association_id uuid,ties_played int,ties_won int,ties_lost int,matches_won int,matches_lost int,standings_points int,updated_at timestamptz,PRIMARY KEY(division_id,season_number,association_id));
CREATE TABLE public.n03s_events(association_id uuid,event_type text,details jsonb,season_number int);
CREATE FUNCTION public.national_team_current_abs_day_v1() RETURNS int LANGUAGE sql STABLE AS $$ SELECT 20 $$;
CREATE FUNCTION public.national_team_record_event_v1(uuid,text,jsonb,int) RETURNS void LANGUAGE sql AS $$ INSERT INTO public.n03s_events VALUES($1,$2,$3,$4) $$;
INSERT INTO public.national_team_fixture_formats VALUES('five_match_standard',3,true);
INSERT INTO public.national_team_windows VALUES(n03s_id(90),1);
INSERT INTO public.national_team_fixtures(id,window_id,division_id,home_association_id,away_association_id,format_code,status,home_match_wins,away_match_wins)
 VALUES(n03s_id(40),n03s_id(90),n03s_id(80),n03s_id(50),n03s_id(51),'five_match_standard','in_progress',3,0);
INSERT INTO public.national_team_fixture_match_slots(id,fixture_id,slot_order,discipline,status,winner_association_id)
 SELECT n03s_id(i),n03s_id(40),i,'singles','completed',n03s_id(50) FROM generate_series(1,3) i;
INSERT INTO public.tournament_matches VALUES(n03s_id(11),'in_progress',NULL,NULL);
INSERT INTO public.tournament_doubles_matches VALUES(n03s_id(12),'scheduled',NULL,NULL,NULL);
INSERT INTO public.national_team_fixture_match_slots(id,fixture_id,slot_order,discipline,status,engine_match_id,engine_doubles_match_id)
 VALUES(n03s_id(4),n03s_id(40),4,'singles','scheduled',n03s_id(11),NULL),(n03s_id(5),n03s_id(40),5,'doubles','scheduled',NULL,n03s_id(12));
