-- REVIEW ONLY. Exact archived bodies except explicit national tour-result exclusion.
-- Source blobs 31c1e3c59afca68f74685368ae95e92d2920a14d and 6cbe0f2c6c0682aab8dd34e3e27697079a597a76.
create or replace function public.apply_doubles_match_effects_v1()
returns trigger language plpgsql security definer set search_path=public
as $$
declare
  t1 public.tournament_doubles_teams%rowtype;t2 public.tournament_doubles_teams%rowtype;v_player uuid;s public.player_skills%rowtype;
  v_surface text;v_fatigue_mult numeric;v_wear_mult numeric;v_gain integer;v_after smallint;v_win boolean;
begin
  if new.status<>'completed' or new.winner_team_id is null or (tg_op='UPDATE' and old.status='completed') then return new; end if;
  select * into t1 from public.tournament_doubles_teams where id=new.team1_id;
  select * into t2 from public.tournament_doubles_teams where id=new.team2_id;
  select ts.surface,ds.fatigue_multiplier,ds.equipment_wear_multiplier into v_surface,v_fatigue_mult,v_wear_mult
  from public.tournament_world_competitions wc join public.tournament_editions e on e.id=wc.tournament_edition_id join public.tournament_series ts on ts.id=e.tournament_series_id join public.tournament_doubles_settings ds on ds.tournament_series_id=ts.id where wc.id=new.competition_id;
  foreach v_player in array array[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id] loop
    if v_player is null or exists(select 1 from public.player_doubles_match_condition_events where doubles_match_id=new.id and player_id=v_player) then continue; end if;
    select * into s from public.player_skills where player_id=v_player for update;
    if s.player_id is null then continue; end if;
    v_win:=(new.winner_team_id=t1.id and v_player in (t1.player1_id,t1.player2_id)) or (new.winner_team_id=t2.id and v_player in (t2.player1_id,t2.player2_id));
    v_gain:=greatest(3,round(public.calculate_match_fatigue_v2(greatest(20,coalesce(new.actual_duration_minutes,90)),greatest(2,coalesce(new.sets_played,2))::smallint,greatest(6,coalesce(new.games_played,20)),s.fitness,s.stamina,s.recovery,v_surface)*v_fatigue_mult));
    v_after:=least(100,s.fatigue+v_gain)::smallint;
    update public.player_skills set fatigue=v_after,sharpness=least(100,s.sharpness+1),morale=greatest(1,least(100,s.morale+case when v_win then 1 else -1 end)),confidence=greatest(1,least(100,s.confidence+case when v_win then 2 else -1 end)),updated_at=now() where player_id=v_player;
    insert into public.player_doubles_match_condition_events(doubles_match_id,player_id,outcome,surface,estimated_match_minutes,sets_played,games_played,fatigue_before,fatigue_after)
    values(new.id,v_player,case when v_win then 'win' else 'loss' end,coalesce(v_surface,'hard'),coalesce(new.actual_duration_minutes,90),coalesce(new.sets_played,2),coalesce(new.games_played,20),s.fatigue,v_after);
    if exists(select 1 from public.players where id=v_player and owner_user_id is not null) then perform public.apply_doubles_equipment_wear_v1(v_player,new.id,v_surface,v_wear_mult); end if;
  end loop;
  return new;
end;
$$;
CREATE TRIGGER trg_apply_doubles_match_effects_v1 AFTER UPDATE OF status ON public.tournament_doubles_matches FOR EACH ROW WHEN (NEW.status='completed' AND OLD.status IS DISTINCT FROM 'completed') EXECUTE FUNCTION public.apply_doubles_match_effects_v1();
create or replace function public.finalize_doubles_team_result_v1(p_match_id uuid,p_team_id uuid)
returns jsonb
language plpgsql security definer set search_path=public
as $$
declare
  m public.tournament_doubles_matches%rowtype;t public.tournament_doubles_teams%rowtype;v_series uuid;v_category text;v_name text;v_season integer;v_world text;v_stage text;v_code text;v_points integer:=0;v_team_prize bigint:=0;v_player_prize bigint:=0;v_publish integer;v_abs integer;v_player uuid;v_type text;
begin
  select * into m from public.tournament_doubles_matches where id=p_match_id;
  select * into t from public.tournament_doubles_teams where id=p_team_id;
  if m.id is null or t.id is null or m.status not in ('completed','walkover') or m.winner_team_id is null then return jsonb_build_object('status','not_final'); end if;
  if exists(select 1 from public.national_team_engine_competitions c where c.competition_id=m.competition_id) then return jsonb_build_object('status','national_fixture'); end if;
  if p_team_id not in (m.team1_id,m.team2_id) then raise exception 'Team is not in this match.'; end if;
  select e.tournament_series_id,ts.category_code,ts.name,e.season_number,wc.world into v_series,v_category,v_name,v_season,v_world
  from public.tournament_world_competitions wc join public.tournament_editions e on e.id=wc.tournament_edition_id join public.tournament_series ts on ts.id=e.tournament_series_id where wc.id=m.competition_id;
  if p_team_id=m.winner_team_id then
    if lower(m.round_label)<>'final' then return jsonb_build_object('status','still_active'); end if;
    v_stage:='winner';v_code:='champion';
  else
    v_stage:=case lower(m.round_label) when 'final' then 'runner_up' when 'semifinal' then 'semifinal' when 'quarterfinal' then 'quarterfinal' when 'round of 16' then 'round_16' when 'round of 32' then 'round_32' when 'round of 64' then 'round_64' else 'other' end;
    v_code:=v_stage;
  end if;
  select coalesce(points,0) into v_points from public.tournament_doubles_ranking_point_rules where world=v_world and category_code=v_category and stage_code=v_stage;
  select coalesce(team_prize_usd,0) into v_team_prize from public.tournament_doubles_prize_payouts where tournament_series_id=v_series and world=v_world and stage_code=v_stage;
  v_player_prize:=floor(v_team_prize/2.0)::bigint;
  select public.training_camp_week_start_absolute_v1(v_season,max(ss.season_week)::smallint)+7 into v_publish
  from public.tournament_world_competitions wc join public.tournament_editions e on e.id=wc.tournament_edition_id join public.tournament_schedule_slots ss on ss.tournament_edition_id=e.id where wc.id=m.competition_id;
  v_abs:=public.training_camp_week_start_absolute_v1(v_season,m.scheduled_season_week::smallint)+m.scheduled_day-1;
  foreach v_player in array array[t.player1_id,t.player2_id] loop
    insert into public.player_doubles_tournament_results(player_id,team_id,competition_id,world,result_code,result_stage_code,ranking_points_earned,team_prize_money_earned,player_prize_money_earned,ranking_publish_status,ranking_publish_absolute_day,completed_at,updated_at)
    values(v_player,t.id,m.competition_id,v_world,v_code,v_stage,v_points,v_team_prize,v_player_prize,'pending',v_publish,coalesce(m.completed_at,now()),now())
    on conflict(player_id,competition_id) do update set team_id=excluded.team_id,result_code=excluded.result_code,result_stage_code=excluded.result_stage_code,ranking_points_earned=excluded.ranking_points_earned,team_prize_money_earned=excluded.team_prize_money_earned,player_prize_money_earned=excluded.player_prize_money_earned,ranking_publish_absolute_day=excluded.ranking_publish_absolute_day,completed_at=excluded.completed_at,updated_at=now();
    select player_type into v_type from public.players where id=v_player;
    if v_type='human' and v_player_prize>0 then
      perform public.post_career_finance_transaction_v1(v_player,v_player_prize,'prize_money','doubles_'||v_stage,format('%s — Doubles %s prize money',v_name,initcap(replace(v_stage,'_',' '))),'doubles_tournament_result',m.competition_id::text,'doubles-prize:'||m.competition_id::text||':'||v_player::text,jsonb_build_object('tournament_name',v_name,'discipline','doubles','team_id',t.id,'stage_code',v_stage,'team_prize_usd',v_team_prize,'split_pct',50,'taxable',true),false,v_abs);
    end if;
  end loop;
  return jsonb_build_object('status','finalized','stage_code',v_stage,'ranking_points_earned',v_points,'team_prize_money_earned',v_team_prize,'player_prize_money_earned',v_player_prize,'ranking_publish_absolute_day',v_publish);
end;$$;
create or replace function public.finalize_completed_doubles_match_v1()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_loser uuid;begin
  -- National fixtures use national appearances and standings, never tour prize/ranking results.
  if exists(select 1 from public.national_team_engine_competitions c where c.competition_id=new.competition_id) then return new; end if;
  if new.status in ('completed','walkover') and new.winner_team_id is not null and (tg_op='INSERT' or old.status is distinct from new.status or old.winner_team_id is distinct from new.winner_team_id) then
    v_loser:=case when new.team1_id=new.winner_team_id then new.team2_id else new.team1_id end;
    if v_loser is not null then perform public.finalize_doubles_team_result_v1(new.id,v_loser); end if;
    if lower(new.round_label)='final' then perform public.finalize_doubles_team_result_v1(new.id,new.winner_team_id); end if;
  end if;
  return new;
end;$$;
CREATE TRIGGER trg_finalize_completed_doubles_match_v1 AFTER INSERT OR UPDATE OF status,winner_team_id ON public.tournament_doubles_matches FOR EACH ROW EXECUTE FUNCTION public.finalize_completed_doubles_match_v1();
create or replace function public.record_national_team_player_appearance_v1(
  p_fixture_id uuid,
  p_association_id uuid,
  p_player_id uuid,
  p_discipline text,
  p_won boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  a public.national_team_player_appearances%rowtype;
  v_new_appearance boolean:=false;
  v_owner uuid;
  v_player_type text;
begin
  if p_discipline not in ('singles','doubles') then return; end if;
  select * into f from public.national_team_fixtures where id=p_fixture_id;

  select * into a
  from public.national_team_player_appearances
  where fixture_id=p_fixture_id and player_id=p_player_id
  for update;

  if a.id is null then
    insert into public.national_team_player_appearances(
      fixture_id,association_id,player_id,
      singles_matches,doubles_matches,singles_wins,doubles_wins,
      appearance_fee_usd
    )
    values(
      p_fixture_id,p_association_id,p_player_id,
      case when p_discipline='singles' then 1 else 0 end,
      case when p_discipline='doubles' then 1 else 0 end,
      case when p_discipline='singles' and p_won then 1 else 0 end,
      case when p_discipline='doubles' and p_won then 1 else 0 end,
      f.expected_appearance_fee_usd
    )
    returning * into a;
    v_new_appearance:=true;
  else
    if p_discipline='singles' and a.singles_matches=0 then
      update public.national_team_player_appearances
      set singles_matches=1,
          singles_wins=case when p_won then 1 else 0 end,
          updated_at=now()
      where id=a.id;
    elsif p_discipline='doubles' and a.doubles_matches=0 then
      update public.national_team_player_appearances
      set doubles_matches=1,
          doubles_wins=case when p_won then 1 else 0 end,
          updated_at=now()
      where id=a.id;
    end if;
  end if;

  if v_new_appearance and f.expected_appearance_fee_usd>0 then
    select owner_user_id,player_type into v_owner,v_player_type
    from public.players where id=p_player_id;

    perform public.post_national_association_finance_transaction_v1(
      p_association_id,
      -f.expected_appearance_fee_usd,
      'player_appearance_fee',
      'National-team player appearance fee',
      'national_fixture',
      f.id::text,
      format('national-appearance-fee:%s:%s',f.id,p_player_id),
      jsonb_build_object('fixture_id',f.id,'player_id',p_player_id),
      public.national_team_current_abs_day_v1()
    );

    if v_owner is not null and v_player_type='human' then
      perform public.post_career_finance_transaction_v1(
        p_player_id,
        f.expected_appearance_fee_usd,
        'national_team',
        'appearance_fee',
        'National-team appearance payment',
        'national_fixture',
        f.id::text,
        format('national-appearance-income:%s:%s',f.id,p_player_id),
        jsonb_build_object('fixture_id',f.id,'association_id',p_association_id,'taxable',false),
        false,
        public.national_team_current_abs_day_v1()
      );
    end if;
  end if;
end;
$$;
create or replace function public.finalize_national_fixture_result_v1(
  p_fixture_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  w public.national_team_windows%rowtype;
  v_home integer;
  v_away integer;
  v_played integer;
  v_winner uuid;
  v_day integer:=public.national_team_current_abs_day_v1();
begin
  select * into f from public.national_team_fixtures where id=p_fixture_id for update;
  if not found or f.completed_game_day is not null then return; end if;

  select
    count(*) filter(where winner_association_id=f.home_association_id),
    count(*) filter(where winner_association_id=f.away_association_id),
    count(*) filter(where status in ('completed','walkover','cancelled_dead_rubber'))
  into v_home,v_away,v_played
  from public.national_team_fixture_match_slots
  where fixture_id=f.id;

  if v_home<3 and v_away<3 and v_played<5 then return; end if;

  if v_home=v_away then return; end if;
  v_winner:=case when v_home>v_away then f.home_association_id else f.away_association_id end;

  update public.national_team_fixtures
  set status='completed',
      home_match_wins=v_home,
      away_match_wins=v_away,
      winner_association_id=v_winner,
      completion_reason=coalesce(completion_reason,'played'),
      completed_game_day=v_day,
      updated_at=now()
  where id=f.id;

  if f.division_id is not null then
    select * into w from public.national_team_windows where id=f.window_id;

    insert into public.national_team_division_standings(
      division_id,season_number,association_id,
      ties_played,ties_won,ties_lost,matches_won,matches_lost,standings_points
    )
    values(
      f.division_id,w.season_number,f.home_association_id,
      1,case when v_winner=f.home_association_id then 1 else 0 end,
      case when v_winner=f.away_association_id then 1 else 0 end,
      v_home,v_away,case when v_winner=f.home_association_id then 2 else 0 end
    )
    on conflict(division_id,season_number,association_id) do update
    set ties_played=public.national_team_division_standings.ties_played+1,
        ties_won=public.national_team_division_standings.ties_won+excluded.ties_won,
        ties_lost=public.national_team_division_standings.ties_lost+excluded.ties_lost,
        matches_won=public.national_team_division_standings.matches_won+excluded.matches_won,
        matches_lost=public.national_team_division_standings.matches_lost+excluded.matches_lost,
        standings_points=public.national_team_division_standings.standings_points+excluded.standings_points,
        updated_at=now();

    insert into public.national_team_division_standings(
      division_id,season_number,association_id,
      ties_played,ties_won,ties_lost,matches_won,matches_lost,standings_points
    )
    values(
      f.division_id,w.season_number,f.away_association_id,
      1,case when v_winner=f.away_association_id then 1 else 0 end,
      case when v_winner=f.home_association_id then 1 else 0 end,
      v_away,v_home,case when v_winner=f.away_association_id then 2 else 0 end
    )
    on conflict(division_id,season_number,association_id) do update
    set ties_played=public.national_team_division_standings.ties_played+1,
        ties_won=public.national_team_division_standings.ties_won+excluded.ties_won,
        ties_lost=public.national_team_division_standings.ties_lost+excluded.ties_lost,
        matches_won=public.national_team_division_standings.matches_won+excluded.matches_won,
        matches_lost=public.national_team_division_standings.matches_lost+excluded.matches_lost,
        standings_points=public.national_team_division_standings.standings_points+excluded.standings_points,
        updated_at=now();
  end if;

  perform public.national_team_record_event_v1(
    f.home_association_id,
    'national_fixture_completed',
    jsonb_build_object(
      'fixture_id',f.id,
      'opponent_association_id',f.away_association_id,
      'home_match_wins',v_home,
      'away_match_wins',v_away,
      'winner_association_id',v_winner
    ),
    (select season_number from public.national_team_windows where id=f.window_id)
  );

  perform public.national_team_record_event_v1(
    f.away_association_id,
    'national_fixture_completed',
    jsonb_build_object(
      'fixture_id',f.id,
      'opponent_association_id',f.home_association_id,
      'home_match_wins',v_home,
      'away_match_wins',v_away,
      'winner_association_id',v_winner
    ),
    (select season_number from public.national_team_windows where id=f.window_id)
  );
end;
$$;
REVOKE ALL ON FUNCTION public.finalize_doubles_team_result_v1(uuid,uuid),public.finalize_completed_doubles_match_v1(),public.apply_doubles_match_effects_v1(),public.record_national_team_player_appearance_v1(uuid,uuid,uuid,text,boolean),public.finalize_national_fixture_result_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
