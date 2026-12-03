-- Disposable extension of the existing Ace production-shaped fixture, no real players.
CREATE TABLE public.national_team_engine_competitions(fixture_id uuid,competition_id uuid);
CREATE TABLE public.national_team_fixtures(id uuid PRIMARY KEY,home_association_id uuid,away_association_id uuid,status text,home_match_wins int DEFAULT 0,away_match_wins int DEFAULT 0,updated_at timestamptz);
CREATE TABLE public.national_team_fixture_match_slots(id uuid PRIMARY KEY,fixture_id uuid,slot_order int,discipline text,status text,engine_match_id uuid,engine_doubles_match_id uuid,winner_association_id uuid,home_player1_id uuid,home_player2_id uuid,away_player1_id uuid,away_player2_id uuid,completed_game_day int,updated_at timestamptz);
CREATE TABLE public.national_team_lineups(id uuid,fixture_id uuid,association_id uuid,status text,revealed_at_game_second bigint);
CREATE TABLE public.national_team_lineup_slots(lineup_id uuid,slot_code text,discipline text,player_id uuid);
CREATE FUNCTION public.n03j_id(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
INSERT INTO public.national_team_engine_competitions VALUES(n03j_id(40),n03j_id(5));
INSERT INTO public.national_team_fixtures VALUES(n03j_id(40),n03j_id(50),n03j_id(51),'ready',0,0,now());
INSERT INTO public.national_team_fixture_match_slots VALUES(n03j_id(41),n03j_id(40),1,'singles','scheduled',n03j_id(9),NULL,NULL,n03j_id(1),NULL,n03j_id(2),NULL,NULL,now());
INSERT INTO public.national_team_lineups VALUES(n03j_id(60),n03j_id(40),n03j_id(50),'locked',10),(n03j_id(61),n03j_id(40),n03j_id(51),'auto_locked',10);
INSERT INTO public.national_team_lineup_slots VALUES(n03j_id(60),'S1','singles',n03j_id(1)),(n03j_id(61),'S1','singles',n03j_id(2));
UPDATE public.tournament_matches SET schedule_reason='national_team' WHERE id=n03j_id(9);
UPDATE public.tournament_series SET category_code='national_team' WHERE id=n03j_id(3);
UPDATE public.tournament_match_scheduling_rules SET category_code='national_team';
CREATE OR REPLACE FUNCTION public.is_national_team_engine_competition_v1(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT EXISTS(SELECT 1 FROM public.national_team_engine_competitions WHERE competition_id=$1) $$;
CREATE TABLE public.n03j_appearances(fixture_id uuid,association_id uuid,player_id uuid,discipline text,won boolean,PRIMARY KEY(fixture_id,player_id));
CREATE FUNCTION public.record_national_team_player_appearance_v1(uuid,uuid,uuid,text,boolean) RETURNS void LANGUAGE sql AS $$ INSERT INTO public.n03j_appearances VALUES($1,$2,$3,$4,$5) $$;
CREATE FUNCTION public.national_team_current_abs_day_v1() RETURNS int LANGUAGE sql AS $$ SELECT 20 $$;
CREATE FUNCTION public.cancel_national_dead_rubbers_v1(uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.finalize_national_fixture_result_v1(uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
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
