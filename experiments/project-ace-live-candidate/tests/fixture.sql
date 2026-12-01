CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth; CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean NOT NULL DEFAULT false);
CREATE SCHEMA control_center_private;
CREATE TABLE control_center_private.tennis_guest_trials_v1(user_id uuid PRIMARY KEY REFERENCES auth.users(id),expires_at timestamptz NOT NULL,retired_at timestamptz,converted_at timestamptz);
CREATE FUNCTION public.assert_my_tennis_guest_access_v1() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
 v_user uuid := auth.uid();
 v_anon boolean;
BEGIN
 IF v_user IS NULL THEN
   RAISE EXCEPTION 'Authentication required' USING errcode='42501';
 END IF;
 SELECT u.is_anonymous INTO v_anon FROM auth.users u WHERE u.id=v_user;
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Account no longer exists' USING errcode='42501';
 END IF;
 IF v_anon IS TRUE AND NOT EXISTS(
   SELECT 1 FROM control_center_private.tennis_guest_trials_v1 g
   WHERE g.user_id=v_user AND g.expires_at>now()
     AND g.retired_at IS NULL AND g.converted_at IS NULL
 ) THEN
   RAISE EXCEPTION 'Guest trial expired or not enrolled' USING errcode='42501';
 END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.assert_my_tennis_guest_access_v1() FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO auth.users(id) VALUES ('00000000-0000-4000-8000-000000000011'),('00000000-0000-4000-8000-000000000012'),('00000000-0000-4000-8000-000000000013');
CREATE TABLE public.game_clock (
    id smallint DEFAULT 1 NOT NULL,
    season integer DEFAULT 1 NOT NULL,
    month smallint DEFAULT 1 NOT NULL,
    day smallint DEFAULT 1 NOT NULL,
    minute_of_day smallint DEFAULT 0 NOT NULL,
    speed_multiplier numeric(6,3) DEFAULT 2.000 NOT NULL,
    real_anchor_at timestamp with time zone DEFAULT now() NOT NULL,
    is_paused boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT game_clock_check CHECK (((day >= 1) AND (day <=
CASE
    WHEN (month = 2) THEN 29
    WHEN (month = ANY (ARRAY[4, 6, 9, 11])) THEN 30
    ELSE 31
END))),
    CONSTRAINT game_clock_id_check CHECK ((id = 1)),
    CONSTRAINT game_clock_minute_of_day_check CHECK (((minute_of_day >= 0) AND (minute_of_day <= 1439))),
    CONSTRAINT game_clock_month_check CHECK (((month >= 1) AND (month <= 12))),
    CONSTRAINT game_clock_season_check CHECK ((season >= 1)),
    CONSTRAINT game_clock_speed_multiplier_check CHECK ((speed_multiplier > (0)::numeric))
);
CREATE TABLE public.players (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    owner_user_id uuid,
    world text NOT NULL,
    first_name text NOT NULL,
    last_name text NOT NULL,
    country_code text NOT NULL,
    image_path text,
    moderation_status text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    preferred_surface text,
    playing_style text DEFAULT 'All-court'::text NOT NULL,
    home_city text,
    player_type text DEFAULT 'human'::text NOT NULL,
    ai_profile_number smallint,
    ai_starting_technical_total smallint,
    ai_starting_physical_total smallint,
    ai_skill_tier text,
    playing_hand text DEFAULT 'right'::text NOT NULL,
    guest_history_erased_at timestamp with time zone,
    CONSTRAINT players_ai_profile_number_check CHECK ((((player_type = 'human'::text) AND (ai_profile_number IS NULL) AND (ai_starting_technical_total IS NULL) AND (ai_starting_physical_total IS NULL)) OR ((player_type = 'ai'::text) AND ((ai_profile_number >= 1) AND (ai_profile_number <= 1000)) AND ((ai_starting_technical_total >= 350) AND (ai_starting_technical_total <= 480)) AND ((ai_starting_physical_total >= 176) AND (ai_starting_physical_total <= 212))))),
    CONSTRAINT players_ai_skill_tier_check CHECK ((((player_type = 'human'::text) AND (ai_skill_tier IS NULL)) OR ((player_type = 'ai'::text) AND (ai_skill_tier = ANY (ARRAY['elite'::text, 'human_equivalent'::text, 'competitive'::text, 'standard'::text]))))),
    CONSTRAINT players_country_code_check CHECK ((country_code ~ '^[A-Z]{2}$'::text)),
    CONSTRAINT players_first_name_check CHECK (((char_length(btrim(first_name)) >= 2) AND (char_length(btrim(first_name)) <= 60))),
    CONSTRAINT players_last_name_check CHECK (((char_length(btrim(last_name)) >= 2) AND (char_length(btrim(last_name)) <= 60))),
    CONSTRAINT players_moderation_status_check CHECK ((moderation_status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]))),
    CONSTRAINT players_owner_by_type_check CHECK ((((player_type = 'human'::text) AND (owner_user_id IS NOT NULL) AND (guest_history_erased_at IS NULL)) OR ((player_type = 'ai'::text) AND (owner_user_id IS NULL) AND (guest_history_erased_at IS NULL)) OR ((player_type = 'human'::text) AND (owner_user_id IS NULL) AND (guest_history_erased_at IS NOT NULL) AND (moderation_status = 'rejected'::text) AND (first_name = 'Retired'::text) AND (last_name = 'Guest'::text) AND (image_path IS NULL) AND (home_city IS NULL)))),
    CONSTRAINT players_player_type_check CHECK ((player_type = ANY (ARRAY['human'::text, 'ai'::text]))),
    CONSTRAINT players_playing_hand_check CHECK ((playing_hand = ANY (ARRAY['right'::text, 'left'::text]))),
    CONSTRAINT players_playing_style_check CHECK ((playing_style = ANY (ARRAY['Aggressive Baseliner'::text, 'Defensive Baseliner'::text, 'All-court'::text, 'Serve & Volley'::text]))),
    CONSTRAINT players_preferred_surface_check CHECK (((preferred_surface IS NULL) OR (preferred_surface = ANY (ARRAY['Hard'::text, 'Clay'::text, 'Grass'::text])))),
    CONSTRAINT players_world_check CHECK ((world = ANY (ARRAY['ATP'::text, 'WTA'::text])))
);
CREATE TABLE public.tournament_series (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    slug text NOT NULL,
    name text NOT NULL,
    city text NOT NULL,
    country_code text NOT NULL,
    category_code text NOT NULL,
    surface text NOT NULL,
    environment text NOT NULL,
    latitude double precision,
    longitude double precision,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    logo_url text,
    CONSTRAINT tournament_series_environment_check CHECK ((environment = ANY (ARRAY['indoor'::text, 'outdoor'::text]))),
    CONSTRAINT tournament_series_surface_check CHECK ((surface = ANY (ARRAY['hard'::text, 'clay'::text, 'grass'::text])))
);
CREATE TABLE public.tournament_editions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    tournament_series_id uuid NOT NULL,
    season_number integer NOT NULL,
    status text DEFAULT 'scheduled'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tournament_editions_season_number_check CHECK ((season_number > 0)),
    CONSTRAINT tournament_editions_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'registration_open'::text, 'registration_closed'::text, 'in_progress'::text, 'completed'::text, 'canceled'::text])))
);
CREATE TABLE public.tournament_world_competitions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    tournament_edition_id uuid NOT NULL,
    world text NOT NULL,
    status text DEFAULT 'scheduled'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tournament_world_competitions_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'registration_open'::text, 'registration_closed'::text, 'in_progress'::text, 'completed'::text, 'canceled'::text]))),
    CONSTRAINT tournament_world_competitions_world_check CHECK ((world = ANY (ARRAY['ATP'::text, 'WTA'::text])))
);
CREATE TABLE public.tournament_matches (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    competition_id uuid NOT NULL,
    draw_type text DEFAULT 'main_draw'::text NOT NULL,
    round_number smallint NOT NULL,
    round_label text NOT NULL,
    match_number smallint NOT NULL,
    bracket_size smallint NOT NULL,
    scheduled_season_week integer NOT NULL,
    scheduled_day smallint NOT NULL,
    player1_id uuid,
    player2_id uuid,
    winner_id uuid,
    status text DEFAULT 'scheduled'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    started_at timestamp with time zone,
    completed_at timestamp with time zone,
    scheduled_start_minute smallint,
    court_number smallint,
    estimated_duration_minutes smallint DEFAULT 150 NOT NULL,
    actual_duration_minutes smallint,
    schedule_reason text DEFAULT 'standard'::text NOT NULL,
    completion_reason text,
    CONSTRAINT tournament_matches_actual_duration_check CHECK (((actual_duration_minutes IS NULL) OR ((actual_duration_minutes >= 20) AND (actual_duration_minutes <= 480)))),
    CONSTRAINT tournament_matches_bracket_size_check CHECK ((bracket_size > 1)),
    CONSTRAINT tournament_matches_completion_reason_check CHECK (((completion_reason IS NULL) OR (completion_reason = ANY (ARRAY['health_walkover'::text, 'health_surrender'::text, 'travel_no_show'::text, 'guest_trial_expired'::text])))),
    CONSTRAINT tournament_matches_court_number_check CHECK (((court_number IS NULL) OR (court_number > 0))),
    CONSTRAINT tournament_matches_draw_type_check CHECK ((draw_type = ANY (ARRAY['main_draw'::text, 'qualification'::text]))),
    CONSTRAINT tournament_matches_estimated_duration_check CHECK (((estimated_duration_minutes >= 30) AND (estimated_duration_minutes <= 360))),
    CONSTRAINT tournament_matches_match_number_check CHECK ((match_number > 0)),
    CONSTRAINT tournament_matches_round_number_check CHECK ((round_number > 0)),
    CONSTRAINT tournament_matches_schedule_reason_check CHECK ((schedule_reason = ANY (ARRAY['standard'::text, 'travel_accommodation'::text, 'travel_risk'::text, 'national_team'::text]))),
    CONSTRAINT tournament_matches_scheduled_day_check CHECK (((scheduled_day >= 1) AND (scheduled_day <= 7))),
    CONSTRAINT tournament_matches_start_minute_check CHECK (((scheduled_start_minute IS NULL) OR ((scheduled_start_minute >= 0) AND (scheduled_start_minute <= 1439)))),
    CONSTRAINT tournament_matches_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'in_progress'::text, 'bye'::text, 'completed'::text, 'walkover'::text, 'cancelled'::text])))
);
CREATE TABLE public.tournament_match_simulations (
    match_id uuid NOT NULL,
    simulation_status text DEFAULT 'prepared'::text NOT NULL,
    engine_version text NOT NULL,
    engine_seed text NOT NULL,
    replay_schema_version smallint DEFAULT 1 NOT NULL,
    replay_duration_seconds integer NOT NULL,
    total_points integer DEFAULT 0 NOT NULL,
    total_games integer DEFAULT 0 NOT NULL,
    final_winner_id uuid NOT NULL,
    final_score jsonb DEFAULT '{}'::jsonb NOT NULL,
    sets_payload jsonb DEFAULT '[]'::jsonb NOT NULL,
    player1_stats jsonb DEFAULT '{}'::jsonb NOT NULL,
    player2_stats jsonb DEFAULT '{}'::jsonb NOT NULL,
    events_payload jsonb DEFAULT '[]'::jsonb NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    generated_at timestamp with time zone DEFAULT now() NOT NULL,
    live_started_at timestamp with time zone,
    live_ends_at timestamp with time zone,
    finalized_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tournament_match_simulations_events_payload_check CHECK ((jsonb_typeof(events_payload) = 'array'::text)),
    CONSTRAINT tournament_match_simulations_final_score_check CHECK ((jsonb_typeof(final_score) = 'object'::text)),
    CONSTRAINT tournament_match_simulations_metadata_check CHECK ((jsonb_typeof(metadata) = 'object'::text)),
    CONSTRAINT tournament_match_simulations_player1_stats_check CHECK ((jsonb_typeof(player1_stats) = 'object'::text)),
    CONSTRAINT tournament_match_simulations_player2_stats_check CHECK ((jsonb_typeof(player2_stats) = 'object'::text)),
    CONSTRAINT tournament_match_simulations_replay_duration_seconds_check CHECK (((replay_duration_seconds >= 480) AND (replay_duration_seconds <= 1800))),
    CONSTRAINT tournament_match_simulations_sets_payload_check CHECK ((jsonb_typeof(sets_payload) = 'array'::text)),
    CONSTRAINT tournament_match_simulations_simulation_status_check CHECK ((simulation_status = ANY (ARRAY['prepared'::text, 'live'::text, 'completed'::text, 'void'::text]))),
    CONSTRAINT tournament_match_simulations_total_games_check CHECK ((total_games >= 0)),
    CONSTRAINT tournament_match_simulations_total_points_check CHECK ((total_points >= 0))
);
CREATE TABLE public.tournament_match_player_stats (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    match_id uuid NOT NULL,
    player_id uuid NOT NULL,
    aces integer DEFAULT 0 NOT NULL,
    double_faults integer DEFAULT 0 NOT NULL,
    first_serves_in integer DEFAULT 0 NOT NULL,
    first_serves_total integer DEFAULT 0 NOT NULL,
    first_serve_points_won integer DEFAULT 0 NOT NULL,
    first_serve_points_played integer DEFAULT 0 NOT NULL,
    second_serve_points_won integer DEFAULT 0 NOT NULL,
    second_serve_points_played integer DEFAULT 0 NOT NULL,
    break_points_won integer DEFAULT 0 NOT NULL,
    break_points_total integer DEFAULT 0 NOT NULL,
    winners integer DEFAULT 0 NOT NULL,
    unforced_errors integer DEFAULT 0 NOT NULL,
    total_points_won integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tournament_match_player_stats_aces_check CHECK ((aces >= 0)),
    CONSTRAINT tournament_match_player_stats_break_points_total_check CHECK ((break_points_total >= 0)),
    CONSTRAINT tournament_match_player_stats_break_points_won_check CHECK ((break_points_won >= 0)),
    CONSTRAINT tournament_match_player_stats_double_faults_check CHECK ((double_faults >= 0)),
    CONSTRAINT tournament_match_player_stats_first_serve_points_played_check CHECK ((first_serve_points_played >= 0)),
    CONSTRAINT tournament_match_player_stats_first_serve_points_won_check CHECK ((first_serve_points_won >= 0)),
    CONSTRAINT tournament_match_player_stats_first_serves_in_check CHECK ((first_serves_in >= 0)),
    CONSTRAINT tournament_match_player_stats_first_serves_total_check CHECK ((first_serves_total >= 0)),
    CONSTRAINT tournament_match_player_stats_second_serve_points_played_check CHECK ((second_serve_points_played >= 0)),
    CONSTRAINT tournament_match_player_stats_second_serve_points_won_check CHECK ((second_serve_points_won >= 0)),
    CONSTRAINT tournament_match_player_stats_total_points_won_check CHECK ((total_points_won >= 0)),
    CONSTRAINT tournament_match_player_stats_unforced_errors_check CHECK ((unforced_errors >= 0)),
    CONSTRAINT tournament_match_player_stats_winners_check CHECK ((winners >= 0))
);
CREATE TABLE public.tournament_match_sets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    match_id uuid NOT NULL,
    set_number smallint NOT NULL,
    player1_games smallint DEFAULT 0 NOT NULL,
    player2_games smallint DEFAULT 0 NOT NULL,
    player1_tiebreak_points smallint,
    player2_tiebreak_points smallint,
    status text DEFAULT 'in_progress'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tournament_match_sets_player1_games_check CHECK (((player1_games >= 0) AND (player1_games <= 99))),
    CONSTRAINT tournament_match_sets_player2_games_check CHECK (((player2_games >= 0) AND (player2_games <= 99))),
    CONSTRAINT tournament_match_sets_set_number_check CHECK (((set_number >= 1) AND (set_number <= 5))),
    CONSTRAINT tournament_match_sets_status_check CHECK ((status = ANY (ARRAY['in_progress'::text, 'completed'::text])))
);
CREATE TABLE public.tournament_match_scheduling_rules (
    category_code text NOT NULL,
    court_count smallint NOT NULL,
    regular_slot_minutes smallint[] NOT NULL,
    late_slot_minutes smallint[] NOT NULL,
    final_start_minute smallint NOT NULL,
    default_match_duration_minutes smallint NOT NULL,
    post_match_departure_buffer_minutes smallint NOT NULL,
    pre_match_arrival_buffer_minutes smallint NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tournament_match_scheduling__default_match_duration_minut_check CHECK (((default_match_duration_minutes >= 30) AND (default_match_duration_minutes <= 360))),
    CONSTRAINT tournament_match_scheduling__post_match_departure_buffer__check CHECK (((post_match_departure_buffer_minutes >= 0) AND (post_match_departure_buffer_minutes <= 240))),
    CONSTRAINT tournament_match_scheduling__pre_match_arrival_buffer_min_check CHECK (((pre_match_arrival_buffer_minutes >= 0) AND (pre_match_arrival_buffer_minutes <= 240))),
    CONSTRAINT tournament_match_scheduling_rules_court_count_check CHECK ((court_count > 0)),
    CONSTRAINT tournament_match_scheduling_rules_final_start_minute_check CHECK (((final_start_minute >= 0) AND (final_start_minute <= 1439)))
);
CREATE TABLE public.tournament_schedule_slots (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    tournament_edition_id uuid NOT NULL,
    calendar_month smallint NOT NULL,
    month_week smallint NOT NULL,
    phase text DEFAULT 'full'::text NOT NULL,
    slot_order smallint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    season_week smallint NOT NULL,
    CONSTRAINT tournament_schedule_slots_calendar_month_check CHECK (((calendar_month >= 1) AND (calendar_month <= 12))),
    CONSTRAINT tournament_schedule_slots_month_week_check CHECK (((month_week >= 1) AND (month_week <= 5))),
    CONSTRAINT tournament_schedule_slots_phase_check CHECK ((phase = ANY (ARRAY['full'::text, 'qualification'::text, 'main_draw'::text]))),
    CONSTRAINT tournament_schedule_slots_season_week_check CHECK (((season_week >= 1) AND (season_week <= 52))),
    CONSTRAINT tournament_schedule_slots_slot_order_check CHECK ((slot_order > 0))
);
ALTER TABLE public.players ADD PRIMARY KEY(id);
ALTER TABLE public.tournament_series ADD PRIMARY KEY(id);
ALTER TABLE public.tournament_editions ADD PRIMARY KEY(id);
ALTER TABLE public.tournament_world_competitions ADD PRIMARY KEY(id);
ALTER TABLE public.tournament_matches ADD PRIMARY KEY(id);
ALTER TABLE public.game_clock ADD PRIMARY KEY(id);
ALTER TABLE public.tournament_match_simulations ADD PRIMARY KEY(match_id);
ALTER TABLE public.tournament_match_sets ADD UNIQUE(match_id,set_number);
ALTER TABLE public.tournament_match_player_stats ADD UNIQUE(match_id,player_id);
CREATE FUNCTION public.is_national_team_engine_competition_v1(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;
CREATE FUNCTION public.tournament_match_feeders_ready_v1(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION public.tournament_match_absolute_day_v2(uuid) RETURNS integer LANGUAGE sql AS $$ SELECT 20 $$;
CREATE FUNCTION public.player_tournament_blocked_by_health_v1(uuid,integer) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;
CREATE FUNCTION public.calculate_tournament_match_weather_v1(uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{"environment":"outdoor","temperature_c":34,"wind_kmh":12,"precipitation":"none","heat_index":0.3,"wind_index":0.12}'::jsonb $$;
CREATE FUNCTION public.get_player_active_injury_effects_v1(uuid,integer) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{"can_compete":true,"skill_modifiers":{}}'::jsonb $$;
CREATE FUNCTION public.get_effective_match_tactic_internal_v2(uuid,uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{"approach":"Balanced","rally":"Balanced rallies","serve":"Balanced","servePlacement":"Automatic","returnGame":"Balanced","returnPosition":"Normal","courtPosition":"Normal baseline","target":"Automatic","risk":"Balanced"}'::jsonb $$;
CREATE FUNCTION public.get_match_engine_profile_v1(uuid,text) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('player_id',$1,'name','Fixture '||right($1::text,1),'playing_style','All-court','ratings',jsonb_build_object('serve',70,'return',65,'rally',68),'technical',jsonb_build_object('serve',70,'forehand',65,'backhand',65),'physical',jsonb_build_object('fitness',72,'stamina',70,'movement',70),'condition',jsonb_build_object('fatigue',12,'sharpness',80,'morale',75,'confidence',75,'focus',70),'surface_multiplier',1.015) $$;
CREATE FUNCTION public.get_match_engine_profile_for_match_v2(uuid,text,uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('player_id',$1,'equipment_support',jsonb_build_object('effective_serve_pct',2,'effective_return_pct',0,'effective_rally_pct',0,'effective_net_pct',0),'equipment_missing',jsonb_build_object('racket',false,'shoes',false,'apparel',false),'staff_support',jsonb_build_object('match_multiplier',1.0044)) $$;

CREATE TABLE control_center_private.tennis_season_maintenance_control_v1(id boolean PRIMARY KEY,status text NOT NULL);
INSERT INTO control_center_private.tennis_season_maintenance_control_v1 VALUES(true,'off');
CREATE TABLE public.season_transition_boundary_guard_v1(id boolean PRIMARY KEY,source_season integer NOT NULL,stop_at_total_seconds bigint NOT NULL,enabled boolean NOT NULL);
INSERT INTO public.season_transition_boundary_guard_v1 VALUES(true,1,31622399,true);
CREATE FUNCTION public.get_game_clock_v1() RETURNS TABLE(server_now timestamptz,speed_multiplier numeric,game_total_seconds bigint) LANGUAGE sql AS $$
 SELECT now(),CASE WHEN c.is_paused OR m.status IN ('active','extended','preseason')
 OR (b.enabled AND b.source_season=c.season AND b.stop_at_total_seconds<=20::bigint*86400+600*60)
 THEN 0::numeric ELSE c.speed_multiplier END,20::bigint*86400+600*60
 FROM public.game_clock c CROSS JOIN control_center_private.tennis_season_maintenance_control_v1 m CROSS JOIN public.season_transition_boundary_guard_v1 b WHERE c.id=1 AND m.id AND b.id
$$;
CREATE FUNCTION public.ensure_tournament_match_weather_v1(uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT public.calculate_tournament_match_weather_v1($1) $$;
CREATE FUNCTION public.simulate_tournament_match_v2(uuid,text) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Fixture Legacy simulator reached'; END $$;
CREATE FUNCTION public.reschedule_following_player_matches_v1(uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.raise_system_incident_v1(text,text,text,text,text,jsonb) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
-- Synthetic completion sink; actual finance/ranking/health triggers not reproduced here.
CREATE TABLE public.fixture_completions(match_id uuid PRIMARY KEY,winner_id uuid NOT NULL);
CREATE FUNCTION public.fixture_complete() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF OLD.status IS DISTINCT FROM 'completed' AND NEW.status='completed' THEN INSERT INTO public.fixture_completions VALUES(NEW.id,NEW.winner_id); END IF; RETURN NEW; END $$;
CREATE TRIGGER fixture_completion AFTER UPDATE ON public.tournament_matches FOR EACH ROW EXECUTE FUNCTION public.fixture_complete();
INSERT INTO public.game_clock(id,is_paused,speed_multiplier) VALUES(1,false,2);
INSERT INTO public.players(id,owner_user_id,world,first_name,last_name,country_code,playing_hand) VALUES ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000011','WTA','Fixture','One','DE','left'),('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000012','WTA','Fixture','Two','DE','right'),('00000000-0000-4000-8000-000000000006','00000000-0000-4000-8000-000000000013','WTA','Fixture','Three','DE','right');
INSERT INTO public.tournament_series(id,slug,name,city,country_code,category_code,surface,environment) VALUES ('00000000-0000-4000-8000-000000000003','fixture','Fixture','Test','DE','grand_slam_2000','hard','outdoor');
INSERT INTO public.tournament_editions(id,tournament_series_id,season_number) VALUES ('00000000-0000-4000-8000-000000000004','00000000-0000-4000-8000-000000000003',1);
INSERT INTO public.tournament_world_competitions(id,tournament_edition_id,world,status) VALUES ('00000000-0000-4000-8000-000000000005','00000000-0000-4000-8000-000000000004','WTA','in_progress');
INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES ('00000000-0000-4000-8000-000000000009','00000000-0000-4000-8000-000000000005',1,'semifinal',1,4,3,5,600,1,'00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','scheduled');
INSERT INTO public.tournament_match_scheduling_rules VALUES('grand_slam_2000',2,ARRAY[600,780]::smallint[],ARRAY[960]::smallint[],780,150,60,60);
INSERT INTO public.tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,phase,season_week) VALUES('00000000-0000-4000-8000-000000000004',1,3,'main_draw',3);
