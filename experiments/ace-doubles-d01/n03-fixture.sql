-- New disposable PostgreSQL only. Structural subset, synthetic trigger sinks.
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE FUNCTION public.n03_id(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
CREATE TABLE public.players(id uuid PRIMARY KEY,owner_user_id uuid,player_type text,world text,country_code text);
CREATE TABLE public.tournament_doubles_teams(id uuid PRIMARY KEY,competition_id uuid,world text,player1_id uuid,player2_id uuid);
CREATE TABLE public.tournament_doubles_matches(id uuid PRIMARY KEY,competition_id uuid,team1_id uuid,team2_id uuid,winner_team_id uuid,status text,actual_duration_minutes int,sets_played int,games_played int,completion_reason text,started_at timestamptz,completed_at timestamptz,updated_at timestamptz);
CREATE TABLE public.national_team_engine_competitions(fixture_id uuid,competition_id uuid);
CREATE TABLE public.national_team_fixtures(id uuid PRIMARY KEY,home_association_id uuid,away_association_id uuid,status text,home_match_wins int DEFAULT 0,away_match_wins int DEFAULT 0,updated_at timestamptz);
CREATE TABLE public.national_team_fixture_match_slots(id uuid PRIMARY KEY,fixture_id uuid,engine_doubles_match_id uuid,status text,winner_association_id uuid,completed_game_day int,updated_at timestamptz,home_player1_id uuid,home_player2_id uuid,away_player1_id uuid,away_player2_id uuid);
CREATE TABLE public.national_associations(id uuid PRIMARY KEY,world text,country_code text);
CREATE TABLE public.national_association_memberships(association_id uuid,player_id uuid,status text);
CREATE TABLE public.n03_clock(sec bigint); INSERT INTO public.n03_clock VALUES(10000);
CREATE FUNCTION public.get_game_clock_v1() RETURNS TABLE(game_total_seconds bigint) LANGUAGE sql STABLE AS $$ SELECT sec FROM public.n03_clock $$;
CREATE FUNCTION public.assert_my_tennis_guest_access_v1() RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF; END $$;
CREATE TABLE public.n03_appearances(fixture_id uuid,association_id uuid,player_id uuid,won boolean,PRIMARY KEY(fixture_id,player_id));
CREATE FUNCTION public.record_national_team_player_appearance_v1(uuid,uuid,uuid,text,boolean) RETURNS void LANGUAGE sql AS $$ INSERT INTO public.n03_appearances VALUES($1,$2,$3,$5) $$;
CREATE TABLE public.n03_injuries(match_id uuid,player_id uuid,PRIMARY KEY(match_id,player_id));
CREATE FUNCTION public.roll_player_injury_v1(uuid,text,uuid,uuid,int,int) RETURNS void LANGUAGE sql AS $$ INSERT INTO public.n03_injuries VALUES($3,$1) $$;
CREATE FUNCTION public.national_team_current_abs_day_v1() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;
CREATE FUNCTION public.cancel_national_dead_rubbers_v1(uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.finalize_national_fixture_result_v1(uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE TABLE public.n03_effect_sink(match_id uuid PRIMARY KEY);
CREATE FUNCTION public.n03_effect() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.status='completed' AND OLD.status<>'completed' THEN INSERT INTO public.n03_effect_sink VALUES(NEW.id); IF current_setting('n03.fail',true)='yes' THEN RAISE EXCEPTION 'synthetic trigger failure'; END IF; END IF; RETURN NEW; END $$;
CREATE TRIGGER z_n03_effect AFTER UPDATE ON public.tournament_doubles_matches FOR EACH ROW EXECUTE FUNCTION public.n03_effect();
INSERT INTO public.players SELECT n03_id(i),n03_id(i+10),'human',CASE WHEN i=6 THEN 'WTA' ELSE 'ATP' END,CASE WHEN i IN(1,2,7) THEN 'RS' WHEN i IN(3,4) THEN 'DE' ELSE 'FR' END FROM generate_series(1,7) i;
INSERT INTO public.national_associations VALUES(n03_id(50),'ATP','RS'),(n03_id(51),'ATP','DE');
INSERT INTO public.national_association_memberships VALUES(n03_id(50),n03_id(1),'active'),(n03_id(50),n03_id(7),'active'),(n03_id(51),n03_id(3),'active');
INSERT INTO public.tournament_doubles_teams VALUES(n03_id(31),n03_id(41),'ATP',n03_id(1),n03_id(2)),(n03_id(32),n03_id(41),'ATP',n03_id(3),n03_id(4)),(n03_id(33),n03_id(42),'ATP',n03_id(1),n03_id(2)),(n03_id(34),n03_id(42),'ATP',n03_id(3),n03_id(4));
INSERT INTO public.tournament_doubles_matches(id,competition_id,team1_id,team2_id,status) VALUES(n03_id(21),n03_id(41),n03_id(31),n03_id(32),'in_progress'),(n03_id(22),n03_id(42),n03_id(33),n03_id(34),'in_progress'),(n03_id(23),n03_id(41),n03_id(31),n03_id(32),'completed');
INSERT INTO public.national_team_fixtures(id,home_association_id,away_association_id,status) VALUES(n03_id(60),n03_id(50),n03_id(51),'ready');
INSERT INTO public.national_team_engine_competitions VALUES(n03_id(60),n03_id(42));
INSERT INTO public.national_team_fixture_match_slots(id,fixture_id,engine_doubles_match_id,status,home_player1_id,home_player2_id,away_player1_id,away_player2_id) VALUES(n03_id(61),n03_id(60),n03_id(22),'scheduled',n03_id(1),n03_id(2),n03_id(3),n03_id(4));
-- Exact archived national completion trigger; subordinate effects above are stubs.
create or replace function public.sync_national_fixture_from_doubles_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  s public.national_team_fixture_match_slots%rowtype;
  f public.national_team_fixtures%rowtype;
  t public.tournament_doubles_teams%rowtype;
  v_winner_assoc uuid;
  v_player uuid;
  v_duration integer;
begin
  if new.status<>'completed' or new.winner_team_id is null
     or (tg_op='UPDATE' and old.status is not distinct from new.status and old.winner_team_id is not distinct from new.winner_team_id) then
    return new;
  end if;

  select * into s
  from public.national_team_fixture_match_slots
  where engine_doubles_match_id=new.id
  for update;

  if s.id is null then return new; end if;
  select * into f from public.national_team_fixtures where id=s.fixture_id;
  select * into t from public.tournament_doubles_teams where id=new.winner_team_id;

  if t.player1_id in (s.home_player1_id,s.home_player2_id)
     and t.player2_id in (s.home_player1_id,s.home_player2_id) then
    v_winner_assoc:=f.home_association_id;
  else
    v_winner_assoc:=f.away_association_id;
  end if;

  update public.national_team_fixture_match_slots
  set status='completed',
      winner_association_id=v_winner_assoc,
      completed_game_day=public.national_team_current_abs_day_v1(),
      updated_at=now()
  where id=s.id;

  foreach v_player in array array[s.home_player1_id,s.home_player2_id] loop
    perform public.record_national_team_player_appearance_v1(
      f.id,f.home_association_id,v_player,'doubles',v_winner_assoc=f.home_association_id
    );
  end loop;

  foreach v_player in array array[s.away_player1_id,s.away_player2_id] loop
    perform public.record_national_team_player_appearance_v1(
      f.id,f.away_association_id,v_player,'doubles',v_winner_assoc=f.away_association_id
    );
  end loop;

  v_duration:=greatest(20,coalesce(new.actual_duration_minutes,90));
  foreach v_player in array array[s.home_player1_id,s.home_player2_id,s.away_player1_id,s.away_player2_id] loop
    if v_player is not null then
      perform public.roll_player_injury_v1(v_player,'match',new.id,null,v_duration,0);
    end if;
  end loop;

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

drop trigger if exists trg_sync_national_fixture_from_doubles_v1 on public.tournament_doubles_matches;
create trigger trg_sync_national_fixture_from_doubles_v1
after update of status,winner_team_id on public.tournament_doubles_matches
for each row
execute function public.sync_national_fixture_from_doubles_v1();

