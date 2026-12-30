\set ON_ERROR_STOP on
-- Reduced production-shaped fixture; not a full game integration environment.
DO $$ BEGIN IF current_database() <> 'tennis_expansion70_test' THEN RAISE EXCEPTION 'Wrong database'; END IF; END $$;
BEGIN;
CREATE TABLE public.countries(code text PRIMARY KEY);
CREATE TABLE public.tournament_categories(code text PRIMARY KEY);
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
logo_url text
);
CREATE TABLE public.tournament_editions (
id uuid DEFAULT gen_random_uuid() NOT NULL,
tournament_series_id uuid NOT NULL,
season_number integer NOT NULL,
status text DEFAULT 'scheduled'::text NOT NULL,
created_at timestamp with time zone DEFAULT now() NOT NULL
);
CREATE TABLE public.tournament_schedule_slots (
id uuid DEFAULT gen_random_uuid() NOT NULL,
tournament_edition_id uuid NOT NULL,
calendar_month smallint NOT NULL,
month_week smallint NOT NULL,
phase text DEFAULT 'full'::text NOT NULL,
slot_order smallint DEFAULT 1 NOT NULL,
created_at timestamp with time zone DEFAULT now() NOT NULL,
season_week smallint NOT NULL
);
CREATE TABLE public.tournament_world_competitions (
id uuid DEFAULT gen_random_uuid() NOT NULL,
tournament_edition_id uuid NOT NULL,
world text NOT NULL,
status text DEFAULT 'scheduled'::text NOT NULL,
created_at timestamp with time zone DEFAULT now() NOT NULL
);
CREATE TABLE public.tournament_prize_pools (
tournament_series_id uuid NOT NULL,
announced_pool_usd bigint NOT NULL,
distributed_pool_usd bigint DEFAULT 0 NOT NULL,
created_at timestamp with time zone DEFAULT now() NOT NULL,
updated_at timestamp with time zone DEFAULT now() NOT NULL
);
CREATE TABLE public.tournament_prize_payouts (
tournament_series_id uuid NOT NULL,
stage_code text NOT NULL,
stage_label text NOT NULL,
draw_type text NOT NULL,
finisher_count integer NOT NULL,
payout_per_player_usd bigint NOT NULL,
sort_order integer NOT NULL
);
ALTER TABLE public.tournament_editions ADD CONSTRAINT tournament_editions_pkey PRIMARY KEY (id);
ALTER TABLE public.tournament_editions ADD CONSTRAINT tournament_editions_season_number_check CHECK ((season_number > 0));
ALTER TABLE public.tournament_editions ADD CONSTRAINT tournament_editions_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'registration_open'::text, 'registration_closed'::text, 'in_progress'::text, 'completed'::text, 'canceled'::text])));
ALTER TABLE public.tournament_editions ADD CONSTRAINT tournament_editions_tournament_series_id_season_number_key UNIQUE (tournament_series_id, season_number);
ALTER TABLE public.tournament_prize_payouts ADD CONSTRAINT tournament_prize_payouts_draw_type_check CHECK ((draw_type = ANY (ARRAY['main_draw'::text, 'qualification'::text])));
ALTER TABLE public.tournament_prize_payouts ADD CONSTRAINT tournament_prize_payouts_finisher_count_check CHECK ((finisher_count > 0));
ALTER TABLE public.tournament_prize_payouts ADD CONSTRAINT tournament_prize_payouts_payout_per_player_usd_check CHECK ((payout_per_player_usd >= 0));
ALTER TABLE public.tournament_prize_payouts ADD CONSTRAINT tournament_prize_payouts_pkey PRIMARY KEY (tournament_series_id, stage_code);
ALTER TABLE public.tournament_prize_pools ADD CONSTRAINT tournament_prize_pools_announced_pool_usd_check CHECK ((announced_pool_usd > 0));
ALTER TABLE public.tournament_prize_pools ADD CONSTRAINT tournament_prize_pools_distributed_pool_usd_check CHECK ((distributed_pool_usd >= 0));
ALTER TABLE public.tournament_prize_pools ADD CONSTRAINT tournament_prize_pools_pkey PRIMARY KEY (tournament_series_id);
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_calendar_month_check CHECK (((calendar_month >= 1) AND (calendar_month <= 12)));
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_month_week_check CHECK (((month_week >= 1) AND (month_week <= 5)));
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_phase_check CHECK ((phase = ANY (ARRAY['full'::text, 'qualification'::text, 'main_draw'::text])));
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_pkey PRIMARY KEY (id);
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_season_week_check CHECK (((season_week >= 1) AND (season_week <= 52)));
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_slot_order_check CHECK ((slot_order > 0));
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_tournament_edition_id_calendar_mo_key UNIQUE (tournament_edition_id, calendar_month, month_week, phase);
ALTER TABLE public.tournament_series ADD CONSTRAINT tournament_series_environment_check CHECK ((environment = ANY (ARRAY['indoor'::text, 'outdoor'::text])));
ALTER TABLE public.tournament_series ADD CONSTRAINT tournament_series_pkey PRIMARY KEY (id);
ALTER TABLE public.tournament_series ADD CONSTRAINT tournament_series_slug_key UNIQUE (slug);
ALTER TABLE public.tournament_series ADD CONSTRAINT tournament_series_surface_check CHECK ((surface = ANY (ARRAY['hard'::text, 'clay'::text, 'grass'::text])));
ALTER TABLE public.tournament_world_competitions ADD CONSTRAINT tournament_world_competitions_pkey PRIMARY KEY (id);
ALTER TABLE public.tournament_world_competitions ADD CONSTRAINT tournament_world_competitions_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'registration_open'::text, 'registration_closed'::text, 'in_progress'::text, 'completed'::text, 'canceled'::text])));
ALTER TABLE public.tournament_world_competitions ADD CONSTRAINT tournament_world_competitions_tournament_edition_id_world_key UNIQUE (tournament_edition_id, world);
ALTER TABLE public.tournament_world_competitions ADD CONSTRAINT tournament_world_competitions_world_check CHECK ((world = ANY (ARRAY['ATP'::text, 'WTA'::text])));
ALTER TABLE public.tournament_editions ADD CONSTRAINT tournament_editions_tournament_series_id_fkey FOREIGN KEY (tournament_series_id) REFERENCES tournament_series(id) ON DELETE CASCADE;
ALTER TABLE public.tournament_prize_payouts ADD CONSTRAINT tournament_prize_payouts_tournament_series_id_fkey FOREIGN KEY (tournament_series_id) REFERENCES tournament_series(id) ON DELETE CASCADE;
ALTER TABLE public.tournament_prize_pools ADD CONSTRAINT tournament_prize_pools_tournament_series_id_fkey FOREIGN KEY (tournament_series_id) REFERENCES tournament_series(id) ON DELETE CASCADE;
ALTER TABLE public.tournament_schedule_slots ADD CONSTRAINT tournament_schedule_slots_tournament_edition_id_fkey FOREIGN KEY (tournament_edition_id) REFERENCES tournament_editions(id) ON DELETE CASCADE;
ALTER TABLE public.tournament_series ADD CONSTRAINT tournament_series_category_code_fkey FOREIGN KEY (category_code) REFERENCES tournament_categories(code);
ALTER TABLE public.tournament_series ADD CONSTRAINT tournament_series_country_code_fkey FOREIGN KEY (country_code) REFERENCES countries(code);
ALTER TABLE public.tournament_world_competitions ADD CONSTRAINT tournament_world_competitions_tournament_edition_id_fkey FOREIGN KEY (tournament_edition_id) REFERENCES tournament_editions(id) ON DELETE CASCADE;
INSERT INTO countries VALUES ('AL'),('AR'),('AT'),('AU'),('BA'),('BG'),('BR'),('CA'),('CL'),('CN'),('CV'),('CY'),('CZ'),('DE'),('DZ'),('EE'),('EG'),('ES'),('ET'),('FI'),('GB'),('GR'),('HU'),('IE'),('IN'),('IS'),('JP'),('KR'),('LK'),('LV'),('MA'),('MK'),('MX'),('MZ'),('NA'),('NO'),('NP'),('NZ'),('OM'),('PL'),('PR'),('PT'),('RE'),('RO'),('RS'),('SE'),('SI'),('TH'),('TN'),('TT'),('TW'),('US'),('UY'),('UZ');
INSERT INTO tournament_categories VALUES ('futures_15'),('futures_25'),('challenger_50');
INSERT INTO tournament_series(id,slug,name,city,country_code,category_code,surface,environment) VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','hammamet-challenger','Hammamet Challenger','Hammamet','TN','challenger_50','hard','outdoor');
INSERT INTO tournament_prize_pools(tournament_series_id,announced_pool_usd) VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085',65000);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','winner','Winner','main_draw',1,12200,10);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','runner_up','Finalist','main_draw',1,7000,20);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','semifinal','Semifinal','main_draw',2,4300,30);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','quarterfinal','Quarterfinal','main_draw',4,2300,40);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','round_16','Round of 16','main_draw',8,1300,50);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','round_32','Round of 32','main_draw',16,800,60);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','qualifying_final_loss','Final Qualifying Round','qualification',6,400,100);
INSERT INTO tournament_prize_payouts VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085','qualifying_round_1_loss','Qualifying Round 1','qualification',12,200,130);
INSERT INTO tournament_series(id,slug,name,city,country_code,category_code,surface,environment) VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','cairns-futures','Cairns Futures','Cairns','AU','futures_15','hard','outdoor');
INSERT INTO tournament_prize_pools(tournament_series_id,announced_pool_usd) VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079',20000);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','winner','Winner','main_draw',1,3700,10);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','runner_up','Finalist','main_draw',1,2200,20);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','semifinal','Semifinal','main_draw',2,1350,30);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','quarterfinal','Quarterfinal','main_draw',4,750,40);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','round_16','Round of 16','main_draw',8,400,50);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','round_32','Round of 32','main_draw',16,250,60);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','qualifying_final_loss','Final Qualifying Round','qualification',8,50,100);
INSERT INTO tournament_prize_payouts VALUES ('742dd84c-b13f-47c3-92d4-ce2254340079','qualifying_round_1_loss','Qualifying Round 1','qualification',16,50,130);
INSERT INTO tournament_series(id,slug,name,city,country_code,category_code,surface,environment) VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','darwin-futures','Darwin Futures','Darwin','AU','futures_25','hard','outdoor');
INSERT INTO tournament_prize_pools(tournament_series_id,announced_pool_usd) VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f',33000);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','winner','Winner','main_draw',1,6600,10);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','runner_up','Finalist','main_draw',1,3600,20);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','semifinal','Semifinal','main_draw',2,2200,30);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','quarterfinal','Quarterfinal','main_draw',4,1200,40);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','round_16','Round of 16','main_draw',8,700,50);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','round_32','Round of 32','main_draw',16,400,60);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','qualifying_final_loss','Final Qualifying Round','qualification',8,100,100);
INSERT INTO tournament_prize_payouts VALUES ('1a6dd200-b217-4bd8-ae99-e0a5b87eba4f','qualifying_round_1_loss','Qualifying Round 1','qualification',16,50,130);
INSERT INTO tournament_editions(tournament_series_id,season_number) VALUES ('71c75cb7-c383-427b-ab92-0ddaccfb4085',1);
INSERT INTO tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,season_week) SELECT id,v.m,v.mw,v.sw FROM tournament_editions CROSS JOIN (VALUES (7,1,27),(7,2,28),(7,3,29),(7,4,30),(8,1,31),(8,2,32),(8,3,33),(8,4,34),(8,5,35),(9,1,36),(9,2,37),(9,3,38),(9,4,39),(10,1,40),(10,2,41),(10,3,42),(10,4,43),(11,1,44),(11,2,45),(11,3,46),(11,4,47),(11,5,48),(12,1,49),(12,2,50),(12,3,51),(12,4,52),(1,1,1),(1,2,2),(1,3,3),(1,4,4),(2,1,5),(2,2,6),(2,3,7),(2,4,8),(3,1,9),(3,2,10),(3,3,11),(3,4,12),(3,5,13),(4,1,14),(4,2,15),(4,3,16),(4,4,17),(5,1,18),(5,2,19),(5,3,20),(5,4,21),(6,1,22),(6,2,23),(6,3,24),(6,4,25),(6,5,26)) v(m,mw,sw);
COMMIT;
