-- Extension of disposable N03-D fixture. No production data.
ALTER TABLE public.player_doubles_tournament_results ADD COLUMN id uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE, ADD COLUMN ranking_published_at timestamptz;
CREATE TABLE public.player_doubles_ranking_contributions(player_id uuid,source_result_id uuid PRIMARY KEY,competition_id uuid,tournament_series_id uuid,world text,season_number int,ranking_points int,awarded_absolute_day int,expires_absolute_day int,published_at timestamptz,is_active boolean,deactivated_absolute_day int,deactivated_at timestamptz,replaced_by_result_id uuid,replaced_by_competition_id uuid,replacement_reason text,updated_at timestamptz);
CREATE TABLE public.doubles_ranking_defence_cycles(competition_id uuid PRIMARY KEY,tournament_series_id uuid,world text,season_number int,scheduled_publish_absolute_day int,processed_absolute_day int,published_results int,expired_contributions int,activated_contributions int);
CREATE TABLE public.player_doubles_rankings(player_id uuid PRIMARY KEY,world text,ranking_points int,seed_rating int,updated_at timestamptz);
CREATE TABLE public.player_doubles_ranking_snapshots(player_id uuid,world text,game_absolute_day int,ranking_position int,ranking_points int,PRIMARY KEY(player_id,game_absolute_day));
CREATE TABLE public.doubles_ranking_publication_runs(game_absolute_day int PRIMARY KEY,published_results int,defence_cycles_processed int,contributions_expired int,contributions_activated int,processed_at timestamptz);
INSERT INTO public.player_doubles_rankings SELECT n03_id(i),'ATP',0,50,now() FROM generate_series(1,4) i;
CREATE TABLE public.equipment_catalog_items(id uuid PRIMARY KEY,wear_per_match numeric,surface text,wrong_surface_wear_multiplier numeric,gameplay_effects jsonb,accessory_kind text);
CREATE TABLE public.player_equipment_inventory(id uuid PRIMARY KEY,player_id uuid,catalog_item_id uuid,condition numeric,updated_at timestamptz);
CREATE TABLE public.player_equipment_loadouts(player_id uuid PRIMARY KEY,racket_inventory_id uuid,shoes_inventory_id uuid,apparel_inventory_id uuid);
CREATE TABLE public.player_equipment_accessory_loadout(player_id uuid,inventory_id uuid,accessory_kind text);
CREATE TABLE public.player_doubles_equipment_wear_events(doubles_match_id uuid,player_id uuid,surface text,wear_multiplier numeric,racket_before numeric,racket_after numeric,shoes_before numeric,shoes_after numeric,apparel_before numeric,apparel_after numeric,accessories_before jsonb,accessories_after jsonb,PRIMARY KEY(doubles_match_id,player_id));
INSERT INTO public.equipment_catalog_items VALUES(n03_id(201),10,'all',1,'{}',NULL),(n03_id(202),10,'hard',1.8,'{}',NULL),(n03_id(203),4,'all',1,'{}',NULL),(n03_id(204),2,'all',1,'{"racket_wear_reduction_pct":20}','bag');
INSERT INTO public.player_equipment_inventory SELECT n03_id(300+p*10+k),n03_id(p),n03_id(200+k),100,now() FROM generate_series(1,4) p CROSS JOIN generate_series(1,4) k;
INSERT INTO public.player_equipment_loadouts SELECT n03_id(p),n03_id(300+p*10+1),n03_id(300+p*10+2),n03_id(300+p*10+3) FROM generate_series(1,4) p;
INSERT INTO public.player_equipment_accessory_loadout SELECT n03_id(p),n03_id(300+p*10+4),'bag' FROM generate_series(1,4) p;
CREATE TABLE public.career_finance_settings(id smallint PRIMARY KEY,starting_balance bigint,currency text,updated_at timestamptz);
INSERT INTO public.career_finance_settings VALUES(1,25000,'USD',now());
CREATE TABLE public.player_career_finance_accounts(player_id uuid PRIMARY KEY,balance bigint,currency text,is_live boolean,updated_at timestamptz);
CREATE TABLE public.career_finance_transactions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),player_id uuid,game_absolute_day int,season int,month smallint,day smallint,category text,subcategory text,amount bigint,balance_before bigint,balance_after bigint,description text,source_type text,source_id text,idempotency_key text,metadata jsonb,is_taxable boolean NOT NULL DEFAULT false,created_at timestamptz DEFAULT now(),UNIQUE(player_id,idempotency_key));
CREATE TABLE public.career_tax_settings(id smallint PRIMARY KEY,tax_rate numeric);
INSERT INTO public.career_tax_settings VALUES(1,0.18);
CREATE TABLE public.career_taxable_categories(category text PRIMARY KEY,is_active boolean);
INSERT INTO public.career_taxable_categories VALUES('prize_money',true);
CREATE TABLE public.career_tax_periods(player_id uuid,season int,month smallint,taxable_income bigint,tax_rate numeric,tax_amount bigint,due_absolute_day int,settled_absolute_day int,transaction_id uuid,PRIMARY KEY(player_id,season,month));
-- Stub calendar converts the test's January/February boundary faithfully; later months not exercised.
CREATE FUNCTION public.game_day_absolute_v1(int,smallint,smallint) RETURNS int LANGUAGE sql IMMUTABLE AS $$ SELECT (($1-1)*366+(make_date(2000,$2,$3)-date '2000-01-01'))::int $$;
CREATE FUNCTION public.absolute_game_day_v1(int) RETURNS TABLE(season int,month smallint,day smallint) LANGUAGE sql IMMUTABLE AS $$ SELECT $1/366+1,extract(month from (date '2000-01-01'+($1%366)))::smallint,extract(day from (date '2000-01-01'+($1%366)))::smallint $$;
CREATE FUNCTION public.get_current_game_day_internal_v1() RETURNS TABLE(season int,month smallint,day smallint) LANGUAGE sql STABLE AS $$ SELECT 1,1::smallint,1::smallint $$;

-- Structural substitute for existing guest ranking tie helper (zero-point guest last).
CREATE FUNCTION public.is_tennis_zero_point_guest_rank_tie_v1(uuid,int) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT coalesce($1=public.n03_id(14) AND $2=0,false) $$;
