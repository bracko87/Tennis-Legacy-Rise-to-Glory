-- Isolated release review, not a production migration.
-- Exact repository national finalizer/cancellation source, with targeted concurrency guards.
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
  -- Never close a tie while another rubber still needs to finish or be cancelled.
  if exists(select 1 from public.national_team_fixture_match_slots
    where fixture_id=f.id and status in ('pending','scheduled')) then return; end if;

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

create or replace function public.cancel_national_dead_rubbers_v1(
  p_fixture_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  f public.national_team_fixtures%rowtype;
  fmt public.national_team_fixture_formats%rowtype;
  v_home integer;
  v_away integer;
  s record;
  v_count integer:=0;
  v_engine_status text;
begin
  select * into f from public.national_team_fixtures where id=p_fixture_id for update;
  if not found or f.status not in ('ready','in_progress') then return 0; end if;
  select * into fmt from public.national_team_fixture_formats where code=f.format_code;

  select
    count(*) filter(where winner_association_id=f.home_association_id),
    count(*) filter(where winner_association_id=f.away_association_id)
  into v_home,v_away
  from public.national_team_fixture_match_slots
  where fixture_id=f.id and status in ('completed','walkover');

  if fmt.code is null or greatest(v_home,v_away)<fmt.matches_to_win or not fmt.allow_dead_rubber_cancel then
    return 0;
  end if;

  for s in
    select *
    from public.national_team_fixture_match_slots
    where fixture_id=f.id and status='scheduled'
    order by slot_order
    for update skip locked
  loop
    -- Completion takes the engine row first. Never wait for another engine
    -- row while holding its fixture/slot lock; reconciliation can retry.
    if s.discipline='singles' and s.engine_match_id is not null and s.engine_doubles_match_id is null then
      select status into v_engine_status from public.tournament_matches
        where id=s.engine_match_id for update skip locked;
      if not found or v_engine_status is distinct from 'scheduled' then continue; end if;
      update public.tournament_matches
      set status='cancelled', completed_at=now(), updated_at=now()
      where id=s.engine_match_id and status='scheduled';
      if not found then continue; end if;
    elsif s.discipline='doubles' and s.engine_doubles_match_id is not null and s.engine_match_id is null then
      select status into v_engine_status from public.tournament_doubles_matches
        where id=s.engine_doubles_match_id for update skip locked;
      if not found or v_engine_status is distinct from 'scheduled' then continue; end if;
      update public.tournament_doubles_matches
      set status='cancelled',completion_reason='national_dead_rubber',completed_at=now(),updated_at=now()
      where id=s.engine_doubles_match_id and status='scheduled';
      if not found then continue; end if;
    else
      -- Inconsistent or missing engine mapping: do not invent a cancellation.
      continue;
    end if;
    update public.national_team_fixture_match_slots
    set status='cancelled_dead_rubber',updated_at=now()
    where id=s.id and status='scheduled';
    if not found then raise exception 'National slot changed during cancellation'; end if;

    v_count:=v_count+1;
  end loop;

  perform public.finalize_national_fixture_result_v1(f.id);
  return v_count;
end;
$$;

-- Explicit service-only retry for a fixture whose scheduled engine row was busy.
-- No automatic scheduling is installed by this review.
CREATE FUNCTION public.ace_reconcile_national_fixture_candidate_v1(p_fixture_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 RETURN public.cancel_national_dead_rubbers_v1(p_fixture_id);
END $$;
REVOKE ALL ON FUNCTION public.ace_reconcile_national_fixture_candidate_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_reconcile_national_fixture_candidate_v1(uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.cancel_national_dead_rubbers_v1(uuid), public.finalize_national_fixture_result_v1(uuid) FROM PUBLIC,anon,authenticated;
