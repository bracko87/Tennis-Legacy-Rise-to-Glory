-- Restore doubles calendar projection lost in the Dec 10 replacement; preserve existing singles and direct travel projection.
-- Calendar-only projection of idle days at a direct-transfer destination.
-- Keep persisted training activity, travel, hotels, and morale unchanged.
CREATE OR REPLACE FUNCTION public.get_player_calendar_activity_v1(p_season integer, p_month smallint)
 RETURNS TABLE(season integer, month smallint, day smallint, activity_type text, source text, note text, reference_id text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_player_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  if p_season < 1 then raise exception 'Invalid season.'; end if;
  if p_month < 1 or p_month > 12 then raise exception 'Invalid month.'; end if;

  select id into v_player_id
  from public.players
  where owner_user_id=auth.uid() and player_type='human';

  if v_player_id is null then raise exception 'Player not found.'; end if;

  return query
  with base_rows as (
    select
      a.season,a.month,a.day,a.activity_type,a.source,a.note,a.reference_id
    from public.player_daily_activity a
    where a.player_id=v_player_id
      and a.season=p_season
      and a.month=p_month
      and not (a.activity_type='travel' and a.source='travel_plan')
      and a.activity_type<>'tournament'
  ),
  travel_rows as (
    select
      gd.season,gd.month,gd.day,
      'travel'::text,
      case when l.status='completed' then 'travel_completed' else 'travel_plan' end::text,
      format('Travel to %s',coalesce(nullif(l.destination_city,''),l.destination_country_code))::text,
      l.id::text
    from public.player_travel_legs l
    -- Each journey occupies exactly one calendar travel day: the departure day.
    -- Real arrival, duration, travel charges and fatigue still use the travel leg.
    cross join lateral public.absolute_game_day_v1(l.departure_absolute_day) gd
    where l.player_id=v_player_id
      and l.status in ('planned','completed')
      and gd.season=p_season
      and gd.month=p_month
  ),
  accepted_rows as (
    select
      gd.season,gd.month,gd.day,
      'tournament'::text,
      'tournament_accepted'::text,
      ts.name::text,
      te.competition_id::text
    from public.tournament_entries te
    join public.tournament_world_competitions wc on wc.id=te.competition_id
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    join public.tournament_series ts on ts.id=ed.tournament_series_id
    cross join lateral public.get_competition_window_v1(te.competition_id) cw
    cross join lateral generate_series(cw.start_absolute_day,cw.end_absolute_day) g(abs_day)
    cross join lateral public.absolute_game_day_v1(g.abs_day) gd
    where te.player_id=v_player_id
      and te.entry_status='active'
      and wc.status<>'canceled'
      and ed.status<>'canceled'
      and gd.season=p_season
      and gd.month=p_month
      and not exists(
        select 1
        from public.tournament_matches m
        where m.competition_id=te.competition_id
          and (m.player1_id=v_player_id or m.player2_id=v_player_id)
          and m.status not in ('cancelled')
      )
  ),
  confirmed_rows as (
    select distinct
      gd.season,gd.month,gd.day,
      'tournament'::text,
      case
        when m.status='in_progress' then 'tournament_live'
        when m.status in ('completed','walkover') then 'tournament_completed'
        else 'tournament_confirmed'
      end::text,
      ts.name::text,
      m.competition_id::text
    from public.tournament_matches m
    join public.tournament_world_competitions wc on wc.id=m.competition_id
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    join public.tournament_series ts on ts.id=ed.tournament_series_id
    cross join lateral public.absolute_game_day_v1(
      ((ed.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    ) gd
    where (m.player1_id=v_player_id or m.player2_id=v_player_id)
      and m.status not in ('bye','cancelled')
      and gd.season=p_season
      and gd.month=p_month
  ),
  active_entries as (
    select te.competition_id,te.draw_type,ed.season_number,ts.name
    from public.tournament_entries te
    join public.tournament_world_competitions wc on wc.id=te.competition_id
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    join public.tournament_series ts on ts.id=ed.tournament_series_id
    where te.player_id=v_player_id
      and te.entry_status='active'
      and wc.status<>'canceled'
      and ed.status<>'canceled'
  ),
  current_round as (
    select
      ae.competition_id,
      ae.draw_type,
      coalesce(max(m.round_number),0)::integer as round_number
    from active_entries ae
    left join public.tournament_matches m
      on m.competition_id=ae.competition_id
     and m.draw_type=ae.draw_type
     and (m.player1_id=v_player_id or m.player2_id=v_player_id)
     and m.status<>'cancelled'
    group by ae.competition_id,ae.draw_type
  ),
  predicted_round_days as (
    select distinct
      ae.competition_id,
      ae.name,
      m.scheduled_season_week,
      m.scheduled_day
    from active_entries ae
    join current_round cr
      on cr.competition_id=ae.competition_id
     and cr.draw_type=ae.draw_type
    join public.tournament_matches m
      on m.competition_id=ae.competition_id
     and m.draw_type=ae.draw_type
     and m.round_number>cr.round_number
     and m.status<>'cancelled'
    where not exists(
      select 1
      from public.tournament_matches actual
      where actual.competition_id=ae.competition_id
        and (actual.player1_id=v_player_id or actual.player2_id=v_player_id)
        and actual.status not in ('bye','cancelled')
        and actual.scheduled_season_week=m.scheduled_season_week
        and actual.scheduled_day=m.scheduled_day
    )
  ),
  predicted_rows as (
    select
      gd.season,gd.month,gd.day,
      'tournament'::text,
      'tournament_predicted'::text,
      prd.name::text,
      prd.competition_id::text
    from predicted_round_days prd
    join public.tournament_world_competitions wc on wc.id=prd.competition_id
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    cross join lateral public.absolute_game_day_v1(
      ((ed.season_number-1)*366)+2+((prd.scheduled_season_week-1)*7)+(prd.scheduled_day-1)
    ) gd
    where gd.season=p_season
      and gd.month=p_month
  ),
  doubles_teams as (
    select t.id team_id,t.competition_id,t.status,ed.season_number,ts.name,
      cw.start_absolute_day,cw.end_absolute_day,
      coalesce(
        (select min((ed.season_number-1)*366+2+(dm.scheduled_season_week-1)*7+dm.scheduled_day-1)
         from public.tournament_doubles_matches dm where dm.competition_id=t.competition_id
         and dm.status not in ('bye','cancelled')),
        ace_doubles_review_private.singles_main_start_day_v1(t.competition_id),
        cw.start_absolute_day
      )::integer first_event_day
    from public.tournament_doubles_teams t
    join public.tournament_world_competitions wc on wc.id=t.competition_id
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    join public.tournament_series ts on ts.id=ed.tournament_series_id
    cross join lateral public.get_competition_window_v1(t.competition_id) cw
    where v_player_id in(t.player1_id,t.player2_id)
      and t.status in ('active','eliminated','champion','withdrawn')
      and wc.status<>'canceled' and ed.status<>'canceled'
      and not public.is_national_team_engine_competition_v1(t.competition_id)
  ), doubles_own as (
    select t.*,m.id match_id,m.status match_status,m.round_number,m.round_label,
      m.match_number,m.scheduled_start_minute,
      ((t.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer abs_day
    from doubles_teams t
    join public.tournament_doubles_matches m on m.competition_id=t.competition_id
      and t.team_id in(m.team1_id,m.team2_id)
    where m.status not in ('bye','cancelled')
      and (m.status in ('completed','walkover','in_progress') or t.status='active')
  ), doubles_confirmed as (
    select distinct gd.season,gd.month,gd.day,'tournament'::text,
      case when m.match_status='in_progress' then 'doubles_tournament_live'
           when m.match_status in ('completed','walkover') then 'doubles_tournament_completed'
           else 'doubles_tournament_confirmed' end::text,
      concat(m.name,' · ',m.round_label,
        case when m.scheduled_start_minute is not null then
          ' · '||lpad((m.scheduled_start_minute/60)::text,2,'0')||':'||lpad((m.scheduled_start_minute%60)::text,2,'0')
        else '' end)::text,
      m.competition_id::text
    from doubles_own m
    cross join lateral public.absolute_game_day_v1(m.abs_day) gd
    where gd.season=p_season and gd.month=p_month
  ), doubles_accepted as (
    -- An active team is accepted. A confirmed partnership/alternate alone is not.
    select distinct gd.season,gd.month,gd.day,'tournament'::text,
      'doubles_tournament_accepted'::text,t.name::text,t.competition_id::text
    from doubles_teams t
    cross join lateral generate_series(t.first_event_day,t.end_absolute_day) g(abs_day)
    cross join lateral public.absolute_game_day_v1(g.abs_day) gd
    where t.status='active'
      and g.abs_day>=floor(public.current_game_second_v1()/86400::numeric)
      and gd.season=p_season and gd.month=p_month
      and not exists(select 1 from doubles_own m where m.team_id=t.team_id)
  ), doubles_predicted as (
    -- Only a later unresolved round in the player's own bracket is a possible match.
    -- Qualification rounds use 101/102; their winners feed every fourth main R1.
    select distinct gd.season,gd.month,gd.day,'tournament'::text,
      'doubles_tournament_predicted'::text,t.name::text,t.competition_id::text
    from doubles_teams t
    join lateral (
      select m.* from doubles_own m where m.team_id=t.team_id
      order by case when m.round_number>=101 then 0 else 1 end desc,
        m.round_number desc,m.abs_day desc,m.match_id limit 1
    ) own on true
    join public.tournament_doubles_matches m on m.competition_id=t.competition_id and m.status='scheduled'
      and (
        (own.round_number<101 and m.round_number<101 and m.round_number>own.round_number
          and m.match_number=1+floor((own.match_number-1)/power(2::numeric,m.round_number-own.round_number)))
        or (own.round_number=101 and m.round_number=102 and m.match_number=(own.match_number+1)/2)
        or (own.round_number in (101,102) and m.round_number<101 and
          m.match_number=1+floor(((case when own.round_number=101 then (own.match_number+1)/2 else own.match_number end)*4-1)/power(2::numeric,m.round_number-1)))
      )
    cross join lateral (select ((t.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer abs_day) x
    cross join lateral public.absolute_game_day_v1(x.abs_day) gd
    where t.status='active' and x.abs_day>=own.abs_day
      and x.abs_day>=floor(public.current_game_second_v1()/86400::numeric)
      and gd.season=p_season and gd.month=p_month
      and not exists(select 1 from doubles_own a where a.team_id=t.team_id and a.abs_day=x.abs_day)
  ),
  national_rows as (
    select
      gd.season,gd.month,gd.day,
      'national_team'::text,
      'national_team_committed'::text,
      coalesce((
        select format('National Team · vs %s · %s',opp.name,f.host_city)
        from public.national_team_fixtures f
        join public.national_associations mya
          on mya.id in (f.home_association_id,f.away_association_id)
         and mya.country_code=(select country_code from public.players where id=v_player_id)
         and mya.world=(select world from public.players where id=v_player_id)
        join public.national_associations opp
          on opp.id=case
            when f.home_association_id=mya.id then f.away_association_id
            else f.home_association_id
          end
        where f.window_id=c.reference_id::uuid
          and exists(
            select 1
            from public.national_team_callups nc
            where nc.fixture_id=f.id
              and nc.player_id=v_player_id
              and nc.status='accepted'
          )
        order by f.tie_start_absolute_day
        limit 1
      ),'National Team')::text,
      c.reference_id::text
    from public.player_commitment_locations_v1(v_player_id) c
    cross join lateral generate_series(c.start_absolute_day,c.end_absolute_day) g(abs_day)
    cross join lateral public.absolute_game_day_v1(g.abs_day) gd
    where c.commitment_type='national_team'
      and gd.season=p_season
      and gd.month=p_month
  ),
  combined as (
    select * from base_rows
    union all select * from travel_rows
    union all select * from accepted_rows
    union all select * from confirmed_rows
    union all select * from predicted_rows
    union all select * from doubles_confirmed
    union all select * from doubles_accepted
    union all select * from doubles_predicted
    union all select * from national_rows
  )
  , away_rows as (
    -- An idle day is not necessarily a home day. Use the most recent real
    -- or scheduled journey, and never extend a stay across a later departure.
    select gd.season,gd.month,gd.day,'away'::text as activity_type,
      'direct_transfer_location'::text as source,
      l.destination_city::text as note,l.destination_reference_id::text as reference_id
    from generate_series(0,30) offset_day(n)
    cross join lateral (select public.game_day_absolute_v1(p_season,p_month,1::smallint)+offset_day.n as abs_day) g
    cross join lateral public.absolute_game_day_v1(g.abs_day) gd
    cross join lateral (
      select x.* from public.player_travel_legs x
      where x.player_id=v_player_id and x.status in ('planned','completed')
        and x.departure_absolute_day<=g.abs_day
      order by x.departure_absolute_day desc,x.arrival_absolute_day desc,x.id
      limit 1
    ) l
    join public.tournament_world_competitions wc on wc.id::text=l.destination_reference_id
    cross join lateral public.get_competition_window_v1(wc.id) w
    cross join lateral public.get_current_game_day_internal_v1() now_day
    where gd.season=p_season and gd.month=p_month
      and l.source_location_type='tournament' and l.destination_location_type='tournament'
      and l.arrival_absolute_day<=g.abs_day
      and nullif(l.destination_city,'') is not null
      and (
        l.status='completed'
        or (g.abs_day>=public.game_day_absolute_v1(now_day.season,now_day.month,now_day.day)
          and exists(select 1 from public.player_tournament_transfer_preferences pref
            where pref.player_id=v_player_id and pref.source_competition_id::text=l.source_reference_id
              and pref.competition_id=wc.id and pref.route_choice='direct')
          and public.player_tournament_commitment_unresolved_v1(v_player_id,wc.id::text)
          and wc.status<>'canceled')
      )
      and (g.abs_day<=w.end_absolute_day or
        (l.status='completed' and g.abs_day<=public.game_day_absolute_v1(now_day.season,now_day.month,now_day.day)
          and exists(select 1 from public.player_location_state ls
            where ls.player_id=v_player_id and ls.location_type='tournament'
              and ls.source_reference_id=l.destination_reference_id)))
      -- Preserve real match, travel, injury and camp tiles.
      and not exists(select 1 from combined c where c.day=gd.day and c.activity_type<>'home')
  ), calendar_rows as (
    select c.* from combined c
    where not (c.activity_type='home' and exists(select 1 from away_rows a where a.day=c.day))
    union all select * from away_rows
  )
  select c.season,c.month,c.day,c.activity_type,c.source,c.note,c.reference_id
  from calendar_rows c
  order by
    c.day,
    case c.activity_type
      when 'national_team' then 1
      when 'tournament' then 2
      when 'travel' then 3
      when 'training_camp' then 4
      when 'injured' then 5
      else 6
    end,
    case c.source
      when 'tournament_live' then 0
      when 'doubles_tournament_live' then 0
      when 'tournament_completed' then 1
      when 'doubles_tournament_completed' then 1
      when 'tournament_confirmed' then 2
      when 'doubles_tournament_confirmed' then 2
      when 'tournament_accepted' then 3
      when 'doubles_tournament_accepted' then 3
      when 'tournament_predicted' then 4
      when 'doubles_tournament_predicted' then 4
      else 5
    end,
    c.note nulls last;
end;
$function$;
