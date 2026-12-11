-- Disposable PostgreSQL fixture only. No Supabase credentials or real player data.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA ace_doubles_review_private;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
GRANT USAGE ON SCHEMA auth TO authenticated, anon;
CREATE FUNCTION public.fixture_id(n integer) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT md5(n::text)::uuid $$;

CREATE TABLE public.players (id uuid PRIMARY KEY,owner_user_id uuid,player_type text,world text,first_name text,last_name text,country_code text,moderation_status text DEFAULT 'approved',created_at timestamptz DEFAULT now());
CREATE TABLE public.player_daily_activity (player_id uuid,season integer,month smallint,day smallint,activity_type text,source text,note text,reference_id text);
CREATE TABLE public.player_travel_legs (id uuid,player_id uuid,status text,purpose text,source_location_type text,destination_location_type text,source_reference_id text,destination_reference_id text,destination_city text,destination_country_code text,departure_absolute_day integer,arrival_absolute_day integer,first_match_id uuid,first_doubles_match_id uuid);
CREATE TABLE public.tournament_entries (competition_id uuid,player_id uuid,entry_status text,draw_type text);
CREATE TABLE public.tournament_world_competitions (id uuid PRIMARY KEY,tournament_edition_id uuid,status text);
CREATE TABLE public.tournament_editions (id uuid PRIMARY KEY,tournament_series_id uuid,season_number integer,status text);
CREATE TABLE public.tournament_series (id uuid PRIMARY KEY,name text,city text,country_code text,category_code text,surface text,latitude double precision,longitude double precision);
CREATE TABLE public.tournament_schedule_slots (tournament_edition_id uuid,season_week smallint,phase text,slot_order smallint);
CREATE TABLE public.tournament_categories (code text PRIMARY KEY,qualification_rounds_max smallint,qualification_rest_day_first boolean,main_draw_rest_day_first boolean);
CREATE TABLE public.tournament_matches (id uuid PRIMARY KEY,competition_id uuid,draw_type text,round_number smallint,round_label text,scheduled_season_week integer,scheduled_day smallint,scheduled_start_minute smallint,player1_id uuid,player2_id uuid,winner_id uuid,status text);
CREATE TABLE public.tournament_doubles_teams (id uuid PRIMARY KEY,competition_id uuid,player1_id uuid,player2_id uuid,status text,entry_strength_snapshot integer DEFAULT 100,combined_ranking_points_snapshot integer DEFAULT 0,created_at timestamptz DEFAULT now());
CREATE TABLE public.tournament_doubles_matches (id uuid PRIMARY KEY,competition_id uuid,round_number smallint,round_label text,match_number smallint,scheduled_season_week integer,scheduled_day smallint,scheduled_start_minute smallint,court_number smallint,team1_id uuid,team2_id uuid,winner_team_id uuid,status text);
CREATE TABLE public.tournament_doubles_draw_publications (competition_id uuid);
CREATE TABLE public.national_team_fixtures (id uuid,window_id uuid,home_association_id uuid,away_association_id uuid,host_city text,host_country_code text,host_latitude double precision,host_longitude double precision,tie_start_absolute_day integer);
CREATE TABLE public.national_associations (id uuid,country_code text,world text,name text);
CREATE TABLE public.national_team_callups (fixture_id uuid,player_id uuid,status text);
CREATE TABLE public.player_tournament_transfer_preferences (player_id uuid,source_competition_id uuid,competition_id uuid,route_choice text);
CREATE TABLE public.player_location_state (player_id uuid,location_type text,source_reference_id text);
CREATE TABLE public.player_training_camp_bookings (id uuid,player_id uuid,program_id uuid,start_absolute_day integer,end_absolute_day integer,status text);
CREATE TABLE public.player_training_camp_programs (id uuid,location_id uuid);
CREATE TABLE public.player_training_camp_locations (id uuid,city text,country_code text,continent text,latitude double precision,longitude double precision);
CREATE TABLE public.player_calendar_commitments (player_id uuid,source_type text,source_id uuid,starts_absolute_day integer,ends_absolute_day integer,status text);
CREATE TABLE public.user_notifications (id uuid,user_id uuid,payload jsonb);
CREATE TABLE public.tournament_match_sets (match_id uuid,set_number smallint,player1_games smallint,player2_games smallint,status text);
CREATE TABLE public.fixture_clock (abs_day integer NOT NULL);
INSERT INTO public.fixture_clock VALUES (20);

CREATE FUNCTION public.absolute_game_day_v1(p_absolute_day integer)
RETURNS TABLE(season integer,month smallint,day smallint,season_week smallint)
LANGUAGE sql STABLE AS $$
  SELECT p_absolute_day/366+1,extract(month from date '2020-01-01'+(p_absolute_day%366))::smallint,
    extract(day from date '2020-01-01'+(p_absolute_day%366))::smallint,
    greatest(1,least(52,((p_absolute_day%366)-2)/7+1))::smallint
$$;
CREATE FUNCTION public.game_day_absolute_v1(p_season integer,p_month smallint,p_day smallint)
RETURNS integer LANGUAGE sql IMMUTABLE AS $$
 SELECT (p_season-1)*366+make_date(2020,p_month,p_day)-date '2020-01-01'
$$;
CREATE FUNCTION public.current_game_second_v1() RETURNS bigint LANGUAGE sql STABLE AS $$
 SELECT abs_day::bigint*86400 FROM public.fixture_clock
$$;
CREATE FUNCTION public.get_current_game_day_internal_v1()
RETURNS TABLE(season integer,month smallint,day smallint) LANGUAGE sql STABLE AS $$
 SELECT d.season,d.month,d.day FROM public.fixture_clock c CROSS JOIN LATERAL public.absolute_game_day_v1(c.abs_day) d
$$;
CREATE FUNCTION public.get_competition_window_v1(p_competition_id uuid)
RETURNS TABLE(start_absolute_day integer,end_absolute_day integer) LANGUAGE sql STABLE AS $$
 SELECT (ed.season_number-1)*366+2+(min(s.season_week)-1)*7,
        (ed.season_number-1)*366+2+(max(s.season_week)-1)*7+6
 FROM public.tournament_world_competitions wc
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_schedule_slots s ON s.tournament_edition_id=ed.id
 WHERE wc.id=p_competition_id GROUP BY ed.season_number
$$;
CREATE FUNCTION public.is_national_team_engine_competition_v1(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT false $$;
CREATE FUNCTION public.country_continent_v1(text) RETURNS text LANGUAGE sql STABLE AS $$ SELECT 'Asia'::text $$;
CREATE FUNCTION ace_doubles_review_private.singles_main_start_day_v1(p_competition_id uuid)
RETURNS integer LANGUAGE sql STABLE AS $$
 SELECT (ed.season_number-1)*366+2+(min(s.season_week)-1)*7
 FROM public.tournament_world_competitions wc
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_schedule_slots s ON s.tournament_edition_id=ed.id
 WHERE wc.id=p_competition_id AND s.phase IN ('full','main_draw') GROUP BY ed.season_number
$$;
CREATE FUNCTION public.tournament_match_game_second_v1(p_match_id uuid)
RETURNS bigint LANGUAGE sql STABLE AS $$
 SELECT (((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::bigint*86400+m.scheduled_start_minute*60)
 FROM public.tournament_matches m JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id WHERE m.id=p_match_id
$$;
CREATE FUNCTION public.doubles_match_game_second_v1(p_match_id uuid)
RETURNS bigint LANGUAGE sql STABLE AS $$
 SELECT (((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::bigint*86400+m.scheduled_start_minute*60)
 FROM public.tournament_doubles_matches m JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id WHERE m.id=p_match_id
$$;
-- The existing v1 dashboard is outside the hotfix's scope. Stub its
-- unrelated content, but invoke the real next-match helper from Dec 2.
CREATE FUNCTION public.get_overview_dashboard_v1() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE pid uuid;
BEGIN
 SELECT id INTO pid FROM public.players WHERE owner_user_id=auth.uid() AND player_type='human';
 IF pid IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
 RETURN jsonb_build_object('next_match',public.get_player_next_match_v1(pid),'career_news','[]'::jsonb,'game_news','[]'::jsonb,'fixture_preserved',true);
END $$;

INSERT INTO public.players(id,owner_user_id,player_type,world,first_name,last_name,country_code) VALUES
 (fixture_id(1),fixture_id(1001),'human','ATP','Test','Player','RS'),
 (fixture_id(2),NULL,'ai','ATP','Test','Partner','DE'),
 (fixture_id(3),NULL,'ai','ATP','Opponent','One','FR'),
 (fixture_id(4),NULL,'ai','ATP','Opponent','Two','GB'),
 (fixture_id(5),fixture_id(1005),'human','ATP','Other','Manager','US');
INSERT INTO public.tournament_categories VALUES ('challenger_100',0,false,false);
INSERT INTO public.tournament_series VALUES
 (fixture_id(10),'Fixture Doubles','Fujairah','AE','challenger_100','hard',25,56),
 (fixture_id(11),'Fixture Singles','Tenerife','ES','challenger_100','hard',28,-16),
 (fixture_id(12),'Fixture Accepted','Test City','DE','challenger_100','hard',50,10);
INSERT INTO public.tournament_editions VALUES (fixture_id(20),fixture_id(10),1,'active'),(fixture_id(21),fixture_id(11),1,'active'),(fixture_id(22),fixture_id(12),2,'active');
INSERT INTO public.tournament_world_competitions VALUES (fixture_id(30),fixture_id(20),'active'),(fixture_id(31),fixture_id(21),'active'),(fixture_id(32),fixture_id(22),'active');
INSERT INTO public.tournament_schedule_slots VALUES (fixture_id(20),4,'full',1),(fixture_id(21),5,'full',1),(fixture_id(22),1,'full',1);
INSERT INTO public.tournament_entries VALUES (fixture_id(31),fixture_id(1),'active','main_draw');
INSERT INTO public.tournament_doubles_teams(id,competition_id,player1_id,player2_id,status) VALUES
 (fixture_id(40),fixture_id(30),fixture_id(1),fixture_id(2),'active'),
 (fixture_id(41),fixture_id(30),fixture_id(3),fixture_id(4),'active'),
 (fixture_id(42),fixture_id(32),fixture_id(1),fixture_id(2),'active');
INSERT INTO public.tournament_doubles_draw_publications VALUES (fixture_id(30));
INSERT INTO public.tournament_doubles_matches VALUES
 (fixture_id(50),fixture_id(30),1,'Quarterfinal',1,4,4,600,2,fixture_id(40),fixture_id(41),NULL,'scheduled'),
 (fixture_id(51),fixture_id(30),2,'Semifinal',1,4,5,600,2,NULL,NULL,NULL,'scheduled'),
 (fixture_id(52),fixture_id(30),3,'Final',1,4,6,600,2,NULL,NULL,NULL,'scheduled');
INSERT INTO public.player_travel_legs(id,player_id,status,purpose,source_location_type,destination_location_type,destination_reference_id,destination_city,destination_country_code,departure_absolute_day,arrival_absolute_day,first_doubles_match_id)
VALUES (fixture_id(60),fixture_id(1),'planned','tournament','home','tournament',fixture_id(30)::text,'Fujairah','AE',25,25,fixture_id(50));
