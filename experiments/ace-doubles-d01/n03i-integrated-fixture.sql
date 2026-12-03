-- N03-I combined structural fixture. ONLY disposable database.
-- Derived from N03-D after N03-C, reconciling overlapping table definitions.
-- Disposable fixture extension; do not install on real DB.
ALTER TABLE public.tournament_doubles_matches ADD COLUMN round_label text DEFAULT 'Final',ADD COLUMN scheduled_season_week int DEFAULT 3,ADD COLUMN scheduled_day smallint DEFAULT 1;
ALTER TABLE public.tournament_series ADD COLUMN category_code text,ADD COLUMN name text;
ALTER TABLE public.tournament_editions ADD COLUMN season_number int DEFAULT 1;
ALTER TABLE public.tournament_world_competitions ADD COLUMN world text DEFAULT 'ATP';
ALTER TABLE public.tournament_doubles_settings ADD COLUMN fatigue_multiplier numeric DEFAULT 0.72,ADD COLUMN equipment_wear_multiplier numeric DEFAULT 0.70;
CREATE TABLE public.tournament_schedule_slots(tournament_edition_id uuid,season_week smallint);
UPDATE public.tournament_series SET category_code=CASE WHEN id=n03_id(71) THEN 'tour_250' ELSE 'national_team' END,name=CASE WHEN id=n03_id(71) THEN 'Fixture Open' ELSE 'National Fixture' END;



INSERT INTO public.tournament_schedule_slots VALUES(n03_id(81),3),(n03_id(82),3);
ALTER TABLE public.player_skills ALTER COLUMN fatigue TYPE smallint,ALTER COLUMN stamina TYPE smallint,ADD COLUMN fitness smallint DEFAULT 60,ADD COLUMN recovery smallint DEFAULT 60,ADD COLUMN sharpness int DEFAULT 50,ADD COLUMN morale int DEFAULT 50,ADD COLUMN confidence int DEFAULT 50,ADD COLUMN updated_at timestamptz DEFAULT now();
UPDATE public.player_skills SET fatigue=20;
CREATE TABLE public.player_doubles_match_condition_events(doubles_match_id uuid,player_id uuid,outcome text,surface text,estimated_match_minutes int,sets_played int,games_played int,fatigue_before int,fatigue_after int,PRIMARY KEY(doubles_match_id,player_id));
CREATE FUNCTION public.calculate_match_fatigue_v2(int,smallint,int,smallint,smallint,smallint,text) RETURNS numeric LANGUAGE sql AS $$ SELECT 20::numeric $$;
CREATE TABLE public.n03d_wear(match_id uuid,player_id uuid,surface text,multiplier numeric,PRIMARY KEY(match_id,player_id));
CREATE FUNCTION public.apply_doubles_equipment_wear_v1(uuid,uuid,text,numeric) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.n03d_wear VALUES($2,$1,$3,$4);RETURN '{"status":"applied"}';END $$;
CREATE TABLE public.tournament_doubles_ranking_point_rules(world text,category_code text,stage_code text,points int);
CREATE TABLE public.tournament_doubles_prize_payouts(tournament_series_id uuid,world text,stage_code text,team_prize_usd bigint);
INSERT INTO public.tournament_doubles_ranking_point_rules VALUES('ATP','tour_250','winner',250),('ATP','tour_250','runner_up',165),('ATP','national_team','runner_up',999);
INSERT INTO public.tournament_doubles_prize_payouts VALUES(n03_id(71),'ATP','winner',10000),(n03_id(71),'ATP','runner_up',5000),(n03_id(72),'ATP','runner_up',99999);
CREATE TABLE public.player_doubles_tournament_results(player_id uuid,team_id uuid,competition_id uuid,world text,result_code text,result_stage_code text,ranking_points_earned int,team_prize_money_earned bigint,player_prize_money_earned bigint,ranking_publish_status text,ranking_publish_absolute_day int,completed_at timestamptz,updated_at timestamptz,PRIMARY KEY(player_id,competition_id));
CREATE FUNCTION public.training_camp_week_start_absolute_v1(int,smallint) RETURNS int LANGUAGE sql AS $$ SELECT ($1-1)*366+2+($2-1)*7 $$;
CREATE TABLE public.n03d_career_ledger(player_id uuid,amount bigint,category text,subtype text,idem text PRIMARY KEY,metadata jsonb);
CREATE FUNCTION public.post_career_finance_transaction_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,int) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.n03d_career_ledger VALUES($1,$2,$3,$4,$8,$9) ON CONFLICT(idem) DO NOTHING;RETURN '{}'::jsonb;END $$;
CREATE TABLE public.n03d_association_ledger(association_id uuid,amount bigint,idem text PRIMARY KEY);
CREATE FUNCTION public.post_national_association_finance_transaction_v1(uuid,int,text,text,text,text,text,jsonb,int) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.n03d_association_ledger VALUES($1,$2,$7) ON CONFLICT(idem) DO NOTHING;RETURN '{}'::jsonb;END $$;
ALTER TABLE public.national_team_fixtures ADD COLUMN expected_appearance_fee_usd int DEFAULT 250,ADD COLUMN completed_game_day int,ADD COLUMN division_id uuid,ADD COLUMN window_id uuid,ADD COLUMN winner_association_id uuid,ADD COLUMN completion_reason text;
CREATE TABLE public.national_team_windows(id uuid PRIMARY KEY,season_number int);
INSERT INTO public.national_team_windows VALUES(n03_id(90),2);
UPDATE public.national_team_fixtures SET division_id=n03_id(91),window_id=n03_id(90);
CREATE TABLE public.national_team_player_appearances(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),fixture_id uuid,association_id uuid,player_id uuid,singles_matches int,doubles_matches int,singles_wins int,doubles_wins int,appearance_fee_usd int,updated_at timestamptz,UNIQUE(fixture_id,player_id));
CREATE TABLE public.national_team_division_standings(division_id uuid,season_number int,association_id uuid,ties_played int,ties_won int,ties_lost int,matches_won int,matches_lost int,standings_points int,updated_at timestamptz,PRIMARY KEY(division_id,season_number,association_id));
CREATE TABLE public.n03d_events(association_id uuid,event text,payload jsonb,season int);
CREATE FUNCTION public.national_team_record_event_v1(uuid,text,jsonb,int) RETURNS void LANGUAGE sql AS $$ INSERT INTO public.n03d_events VALUES($1,$2,$3,$4) $$;
-- Four already settled singles, two wins each: doubles decides the national tie.
INSERT INTO public.national_team_fixture_match_slots(id,fixture_id,status,winner_association_id) SELECT n03_id(i),n03_id(60),'completed',CASE WHEN i<114 THEN n03_id(50) ELSE n03_id(51) END FROM generate_series(112,115) i;
UPDATE public.tournament_doubles_matches SET round_label='National Doubles' WHERE id=n03_id(22);

ALTER TABLE public.tournament_matches ADD COLUMN winner_id uuid,ADD COLUMN schedule_reason text DEFAULT 'standard';
ALTER TABLE public.national_team_fixture_match_slots ADD COLUMN engine_match_id uuid,ADD COLUMN discipline text DEFAULT 'singles',ADD COLUMN slot_order int;
UPDATE public.national_team_fixture_match_slots SET discipline='doubles',slot_order=3 WHERE id=n03_id(61);
-- Two historical singles wins (one for each side), two remaining scheduled singles.
UPDATE public.national_team_fixture_match_slots SET slot_order=4 WHERE id=n03_id(112);
UPDATE public.national_team_fixture_match_slots SET slot_order=5 WHERE id=n03_id(114);
UPDATE public.national_team_fixture_match_slots SET status='scheduled',winner_association_id=NULL,slot_order=1,engine_match_id=n03_id(2011),home_player1_id=n03_id(1),away_player1_id=n03_id(3) WHERE id=n03_id(113);
UPDATE public.national_team_fixture_match_slots SET status='scheduled',winner_association_id=NULL,slot_order=2,engine_match_id=n03_id(2012),home_player1_id=n03_id(2),away_player1_id=n03_id(4) WHERE id=n03_id(115);
INSERT INTO public.tournament_matches(id,competition_id,court_number,player1_id,player2_id,status,schedule_reason) VALUES(n03_id(2011),n03_id(42),1,n03_id(1),n03_id(3),'scheduled','national_team'),(n03_id(2012),n03_id(42),1,n03_id(2),n03_id(4),'scheduled','national_team');
CREATE TABLE public.national_team_lineup_slots(lineup_id uuid,slot_code text,discipline text,player_id uuid);
INSERT INTO public.national_team_lineup_slots VALUES(n03_id(91),'S1','singles',n03_id(1)),(n03_id(92),'S1','singles',n03_id(3)),(n03_id(91),'S2','singles',n03_id(2)),(n03_id(92),'S2','singles',n03_id(4));
CREATE TABLE public.tournament_match_simulations(match_id uuid PRIMARY KEY);
CREATE SCHEMA ace_runtime_private;
REVOKE ALL ON SCHEMA ace_runtime_private FROM PUBLIC;
CREATE TABLE ace_runtime_private.live_jobs(match_id uuid PRIMARY KEY,status text,clock_paused_at timestamptz,projection jsonb,revision int,reveal_at timestamptz,next_at timestamptz,lease_until timestamptz);
CREATE TABLE ace_runtime_private.live_coaching(match_id uuid,revision int,side int,patch jsonb,PRIMARY KEY(match_id,revision,side));
CREATE FUNCTION ace_runtime_private.clock_running() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT true $$;
CREATE FUNCTION ace_runtime_private.national_singles_admission_guard_v1(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce((
 SELECT CASE
 WHEN m.schedule_reason IS DISTINCT FROM 'national_team'
   AND NOT EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
   AND NOT EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)
 THEN true
 ELSE m.status='scheduled' AND m.winner_id IS NULL
 AND m.player1_id IS NOT NULL AND m.player2_id IS NOT NULL AND m.player1_id<>m.player2_id
 AND (SELECT count(*) FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)=1
 AND EXISTS(
 SELECT 1 FROM public.national_team_fixture_match_slots s
 JOIN public.national_team_fixtures f ON f.id=s.fixture_id
 JOIN public.national_team_engine_competitions c ON c.fixture_id=f.id AND c.competition_id=m.competition_id
 JOIN public.national_team_lineups hl ON hl.fixture_id=f.id AND hl.association_id=f.home_association_id
 JOIN public.national_team_lineups al ON al.fixture_id=f.id AND al.association_id=f.away_association_id
 JOIN public.national_team_lineup_slots hs ON hs.lineup_id=hl.id AND hs.slot_code=CASE s.slot_order WHEN 1 THEN 'S1' WHEN 2 THEN 'S2' WHEN 4 THEN 'S3' WHEN 5 THEN 'S4' END AND hs.discipline='singles'
 JOIN public.national_team_lineup_slots az ON az.lineup_id=al.id AND az.slot_code=hs.slot_code AND az.discipline='singles'
 WHERE s.engine_match_id=m.id AND s.engine_doubles_match_id IS NULL
 AND s.discipline='singles' AND s.status='scheduled' AND s.winner_association_id IS NULL
 AND f.status IN ('ready','in_progress')
 AND hl.status IN ('locked','auto_locked') AND al.status IN ('locked','auto_locked')
 AND hl.revealed_at_game_second IS NOT NULL AND al.revealed_at_game_second IS NOT NULL
 AND s.home_player2_id IS NULL AND s.away_player2_id IS NULL
 AND s.home_player1_id=m.player1_id AND s.away_player1_id=m.player2_id
 AND hs.player_id=m.player1_id AND az.player_id=m.player2_id
 )
 END FROM public.tournament_matches m WHERE m.id=p_match_id
 ),false)
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.national_singles_admission_guard_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
create or replace function public.sync_national_fixture_from_singles_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  s public.national_team_fixture_match_slots%rowtype;
  f public.national_team_fixtures%rowtype;
  v_winner_assoc uuid;
  v_simulated boolean;
begin
  if new.status<>'completed' or new.winner_id is null
     or (tg_op='UPDATE' and old.status is not distinct from new.status and old.winner_id is not distinct from new.winner_id) then
    return new;
  end if;

  select * into s
  from public.national_team_fixture_match_slots
  where engine_match_id=new.id
  for update;

  if s.id is null then return new; end if;
  select * into f from public.national_team_fixtures where id=s.fixture_id;

  v_winner_assoc:=case
    when new.winner_id in (s.home_player1_id,s.home_player2_id) then f.home_association_id
    else f.away_association_id
  end;

  update public.national_team_fixture_match_slots
  set status='completed',
      winner_association_id=v_winner_assoc,
      completed_game_day=public.national_team_current_abs_day_v1(),
      updated_at=now()
  where id=s.id;

  select exists(
    select 1 from public.tournament_match_simulations sim where sim.match_id=new.id
  ) into v_simulated;

  if v_simulated then
    perform public.record_national_team_player_appearance_v1(
      f.id,f.home_association_id,s.home_player1_id,'singles',v_winner_assoc=f.home_association_id
    );
    perform public.record_national_team_player_appearance_v1(
      f.id,f.away_association_id,s.away_player1_id,'singles',v_winner_assoc=f.away_association_id
    );
  end if;

  update public.national_team_fixtures
  set status='in_progress',
      home_match_wins=(select count(*) from public.national_team_fixture_match_slots x where x.fixture_id=f.id and x.winner_association_id=f.home_association_id),
      away_match_wins=(select count(*) from public.national_team_fixture_match_slots x where x.fixture_id=f.id and x.winner_association_id=f.away_association_id),
      updated_at=now()
  where id=f.id and status in ('ready','in_progress');

  perform public.cancel_national_dead_rubbers_v1(f.id);
  perform public.finalize_national_fixture_result_v1(f.id);
  return new;
end;
$$;

drop trigger if exists trg_sync_national_fixture_from_singles_v1 on public.tournament_matches;
create trigger trg_sync_national_fixture_from_singles_v1
after update of status,winner_id on public.tournament_matches
for each row
execute function public.sync_national_fixture_from_singles_v1();
