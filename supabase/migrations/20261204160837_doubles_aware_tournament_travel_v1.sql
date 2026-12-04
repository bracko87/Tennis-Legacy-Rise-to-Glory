ALTER TABLE public.player_travel_legs ADD COLUMN first_doubles_match_id uuid REFERENCES public.tournament_doubles_matches(id) ON DELETE SET NULL;
-- One combined tournament stay. Keep the existing singles reference FK intact.
CREATE OR REPLACE FUNCTION public.player_commitment_locations_v1(p_player_id uuid)
 RETURNS TABLE(commitment_type text, reference_id text, start_absolute_day integer, end_absolute_day integer, city text, country_code text, continent text, latitude double precision, longitude double precision)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
with camps as (
  select
    'training_camp'::text,
    b.id::text,
    b.start_absolute_day,
    b.end_absolute_day,
    l.city,
    l.country_code,
    l.continent,
    l.latitude,
    l.longitude
  from public.player_training_camp_bookings b
  join public.training_camp_programs p on p.id=b.program_id
  join public.training_camp_locations l on l.id=p.location_id
  where b.player_id=p_player_id
    and b.status in ('booked','active','completed')
), event_ids as (
  select competition_id from public.tournament_entries where player_id=p_player_id and entry_status in ('active','eliminated','champion')
  union
  select competition_id from public.tournament_doubles_teams where p_player_id in (player1_id,player2_id) and status in ('active','eliminated','champion','withdrawn')
), event_calendar as (
  select wc.id competition_id,ed.season_number,ts.category_code,
    coalesce(
      (select min((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1) from public.tournament_matches m where m.competition_id=wc.id and m.draw_type='main_draw'),
      (select (ed.season_number-1)*366+2+(s.season_week-1)*7+case when s.phase='full' then tc.qualification_rounds_max when tc.main_draw_rest_day_first then 1 else 0 end
       from public.tournament_schedule_slots s where s.tournament_edition_id=ed.id and s.phase in ('main_draw','full') order by case when s.phase='main_draw' then 0 else 1 end,s.slot_order limit 1)
    )::integer main_start,
    (select (ed.season_number-1)*366+2+(min(s.season_week)-1)*7+case when tc.qualification_rest_day_first then 1 else 0 end
     from public.tournament_schedule_slots s where s.tournament_edition_id=ed.id and s.phase='qualification')::integer qual_start,
    w.start_absolute_day event_start,w.end_absolute_day event_end,
    ts.city,ts.country_code,public.country_continent_v1(ts.country_code) continent,ts.latitude,ts.longitude
  from event_ids i join public.tournament_world_competitions wc on wc.id=i.competition_id
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=ed.tournament_series_id
  join public.tournament_categories tc on tc.code=ts.category_code
  cross join lateral public.get_competition_window_v1(wc.id) w
  where wc.status<>'canceled' and ed.status<>'canceled' and not public.is_national_team_engine_competition_v1(wc.id)
), tournament_base as (
  select
    e.competition_id,
    e.draw_type,
    e.entry_status,
    te.season_number,
    ts.city,
    ts.country_code,
    public.country_continent_v1(ts.country_code) continent,
    ts.latitude,
    ts.longitude
  from public.tournament_entries e
  join public.tournament_world_competitions wc on wc.id=e.competition_id
  join public.tournament_editions te on te.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=te.tournament_series_id
  where e.player_id=p_player_id
    and e.entry_status in ('active','eliminated','champion')
    and wc.status<>'canceled'
    and te.status<>'canceled'
    and not public.is_national_team_engine_competition_v1(e.competition_id)
), tournaments as (
  select
    'tournament'::text commitment_type,
    tb.competition_id::text reference_id,
    coalesce(first_player.first_day,case when tb.draw_type='main_draw' then ec.main_start end,window_dates.start_absolute_day)::integer start_absolute_day,
    case
      when tb.entry_status='eliminated'
        then coalesce(elimination.elimination_absolute_day,completion.last_completed_absolute_day,first_player.first_day)::integer
      when tb.entry_status='champion'
        then coalesce(completion.last_completed_absolute_day,schedule_end.last_possible_day,first_player.first_day)::integer
      else coalesce(schedule_end.last_possible_day,first_player.first_day,window_dates.end_absolute_day)::integer
    end end_absolute_day,
    tb.city,
    tb.country_code,
    tb.continent,
    tb.latitude,
    tb.longitude
  from tournament_base tb
  join event_calendar ec on ec.competition_id=tb.competition_id
  left join lateral (
    select min(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer first_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and m.status not in ('bye','cancelled')
  ) first_player on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer last_possible_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.draw_type=tb.draw_type
      and m.status<>'cancelled'
  ) schedule_end on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer elimination_absolute_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.status='completed'
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and m.winner_id is not null
      and m.winner_id<>p_player_id
  ) elimination on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer last_completed_absolute_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.status='completed'
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
  ) completion on true
  left join lateral public.get_competition_window_v1(tb.competition_id) window_dates on true
  where first_player.first_day is not null
    or (tb.entry_status='active'
      and window_dates.start_absolute_day is not null
      and tb.season_number=(select season from public.get_current_game_day_internal_v1()))
), doubles_base as (
  select t.id,t.status,ec.*,
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active') active_count,
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active'
       and (a.entry_strength_snapshot,a.combined_ranking_points_snapshot,-extract(epoch from a.created_at))
        >(t.entry_strength_snapshot,t.combined_ranking_points_snapshot,-extract(epoch from t.created_at)))+
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active' and a.entry_strength_snapshot=t.entry_strength_snapshot and a.combined_ranking_points_snapshot=t.combined_ranking_points_snapshot and a.created_at=t.created_at and a.id<t.id)+1 entry_rank,
    exists(select 1 from public.tournament_doubles_draw_publications p where p.competition_id=t.competition_id) published
  from public.tournament_doubles_teams t join event_calendar ec on ec.competition_id=t.competition_id
  where p_player_id in(t.player1_id,t.player2_id) and t.status in ('active','eliminated','champion','withdrawn')
), doubles_stays as (
  select 'tournament'::text commitment_type,d.id_competition::text reference_id,
    coalesce(m.first_day,
      case when not d.published and d.qual_start is not null and
         ((d.category_code='grand_slam_2000' and d.active_count>64 and d.entry_rank>56)
          or (d.category_code='masters_1000' and d.active_count>32 and d.entry_rank>28))
       then d.qual_start else d.main_start end,d.event_start)::integer start_absolute_day,
    case when d.status='active' then d.event_end else m.last_day end::integer end_absolute_day,
    d.city,d.country_code,d.continent,d.latitude,d.longitude
  from (select b.id,b.status,b.competition_id as id_competition,b.season_number,b.category_code,b.main_start,b.qual_start,b.event_start,b.event_end,b.city,b.country_code,b.continent,b.latitude,b.longitude,b.active_count,b.entry_rank,b.published from doubles_base b) d
  left join lateral (
    select min((d.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer first_day,
           max((d.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer last_day
    from public.tournament_doubles_matches m
    where m.competition_id=d.id_competition and d.id in(m.team1_id,m.team2_id)
      and (m.status in ('completed','in_progress') or (d.status='active' and m.status='scheduled'))
  ) m on true
  where d.status='active' or m.first_day is not null
), combined_tournaments as (
  select u.commitment_type,u.reference_id,min(u.start_absolute_day)::integer start_absolute_day,max(u.end_absolute_day)::integer end_absolute_day,
         u.city,u.country_code,u.continent,u.latitude,u.longitude
  from (select * from tournaments union all select * from doubles_stays) u
  where u.start_absolute_day is not null and u.end_absolute_day is not null
  group by u.commitment_type,u.reference_id,u.city,u.country_code,u.continent,u.latitude,u.longitude
), national as (
  select distinct on(c.source_id)
    'national_team'::text,
    c.source_id::text,
    c.starts_absolute_day,
    c.ends_absolute_day,
    f.host_city,
    f.host_country_code,
    public.country_continent_v1(f.host_country_code),
    f.host_latitude,
    f.host_longitude
  from public.player_calendar_commitments c
  join public.national_team_fixtures f
    on f.window_id=c.source_id
   and exists(
     select 1
     from public.national_team_callups nc
     where nc.fixture_id=f.id
       and nc.player_id=p_player_id
       and nc.status='accepted'
   )
  where c.player_id=p_player_id
    and c.source_type='national_team'
    and c.status in ('committed','completed')
  order by c.source_id,f.tie_start_absolute_day
)
select * from camps
union all
select * from combined_tournaments
union all
select * from national;
$function$;

CREATE OR REPLACE FUNCTION public.player_tournament_commitment_unresolved_v1(p_player_id uuid, p_reference_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when coalesce(p_reference_id,'')~*'^[0-9a-f-]{36}$' then (exists(
      select 1
      from public.tournament_entries e
      join public.tournament_world_competitions wc on wc.id=e.competition_id
      join public.tournament_editions ed on ed.id=wc.tournament_edition_id
      where e.player_id=p_player_id
        and e.competition_id=p_reference_id::uuid
        and e.entry_status='active'
        and wc.status<>'canceled'
        and ed.status<>'canceled'
    ) or exists(
      select 1 from public.tournament_doubles_teams t
      join public.tournament_world_competitions wc on wc.id=t.competition_id
      join public.tournament_editions ed on ed.id=wc.tournament_edition_id
      where p_player_id in(t.player1_id,t.player2_id) and t.competition_id=p_reference_id::uuid and t.status='active'
      and wc.status<>'canceled' and ed.status<>'canceled' and not public.is_national_team_engine_competition_v1(t.competition_id)
    ))
    else false
  end;
$function$;

CREATE OR REPLACE FUNCTION public.prevent_premature_tournament_return_travel_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status='planned'
     and new.purpose='return_home'
     and new.source_location_type='tournament'
     and new.source_reference_id is not null
     and new.source_reference_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and public.player_tournament_commitment_unresolved_v1(new.player_id,new.source_reference_id) then
    return null;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.sync_player_tournament_travel_timing_v1(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l record;
  fm record;
  pm record;
  rule public.tournament_match_scheduling_rules%rowtype;
  q jsonb;
  v_first_day integer;
  v_first_abs bigint;
  v_pref_day integer;
  v_depart bigint;
  v_prev_end bigint;
  v_travel integer;
  v_arrive bigint;
  v_ready bigint;
  v_status text;
  v_count integer:=0;
  gd record;
  v_existing text;
begin
  for l in
    select *
    from public.player_travel_legs
    where player_id=p_player_id
      and status='planned'
      and destination_location_type='tournament'
      and destination_reference_id~*'^[0-9a-f-]{36}$'
    order by departure_absolute_day,id
  loop
    select * into fm
    from (
      select m.id,m.competition_id,m.scheduled_start_minute,m.scheduled_season_week,m.scheduled_day,ed.season_number,s.category_code,false as doubles
      from public.tournament_matches m
      join public.tournament_world_competitions wc on wc.id=m.competition_id
      join public.tournament_editions ed on ed.id=wc.tournament_edition_id
      join public.tournament_series s on s.id=ed.tournament_series_id
      where m.competition_id=l.destination_reference_id::uuid and p_player_id in(m.player1_id,m.player2_id) and m.status not in ('bye','cancelled')
      union all
      select m.id,m.competition_id,m.scheduled_start_minute,m.scheduled_season_week,m.scheduled_day,ed.season_number,s.category_code,true
      from public.tournament_doubles_matches m
      join public.tournament_world_competitions wc on wc.id=m.competition_id
      join public.tournament_editions ed on ed.id=wc.tournament_edition_id
      join public.tournament_series s on s.id=ed.tournament_series_id
      join public.tournament_doubles_teams t on t.id in(m.team1_id,m.team2_id) and p_player_id in(t.player1_id,t.player2_id)
      where m.competition_id=l.destination_reference_id::uuid and (m.status in ('completed','in_progress') or (m.status='scheduled' and t.status='active'))
    ) first_matches
    order by season_number,scheduled_season_week,scheduled_day,coalesce(scheduled_start_minute,600),id limit 1;

    if fm.id is null then continue; end if;

    v_first_day:=(((fm.season_number-1)*366)+2+((fm.scheduled_season_week-1)*7)+(fm.scheduled_day-1))::integer;
    v_first_abs:=v_first_day::bigint*1440+coalesce(fm.scheduled_start_minute,600);

    if l.split_day_transition then
      v_arrive:=l.arrival_absolute_day::bigint*1440+coalesce(l.arrival_minute_of_day,1439);
      select * into rule
      from public.tournament_match_scheduling_rules
      where category_code=fm.category_code;
      v_ready:=v_arrive+coalesce(rule.pre_match_arrival_buffer_minutes,90);
      v_status:=case when v_ready>v_first_abs then 'at_risk' else 'tight' end;

      update public.player_travel_legs
      set first_match_id=case when not fm.doubles then fm.id else null end,
          first_doubles_match_id=case when fm.doubles then fm.id else null end,
          connection_status=v_status,
          updated_at=now()
      where id=l.id;

      v_count:=v_count+1;
      continue;
    end if;

    select * into rule
    from public.tournament_match_scheduling_rules
    where category_code=fm.category_code;

    v_pref_day:=v_first_day-1;
    v_depart:=case
      when l.source_location_type='tournament'
        and exists (
          select 1 from public.player_tournament_transfer_preferences pref
          where pref.player_id=p_player_id
            and pref.source_competition_id::text=l.source_reference_id
            and pref.competition_id::text=l.destination_reference_id
            and pref.route_choice='direct'
        )
        then least(v_pref_day,l.departure_absolute_day)::bigint*1440+540
      else v_pref_day::bigint*1440+540
    end;

    select * into pm from (
      select m.id match_id,m.scheduled_start_minute,coalesce(m.actual_duration_minutes,m.estimated_duration_minutes,150) duration_minutes,
        ((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer abs_day
      from public.tournament_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join public.tournament_editions ed on ed.id=wc.tournament_edition_id
      where m.competition_id<>fm.competition_id and p_player_id in(m.player1_id,m.player2_id) and m.status not in ('bye','cancelled')
      union all
      select m.id,m.scheduled_start_minute,coalesce(m.actual_duration_minutes,m.estimated_duration_minutes,105),
        ((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer
      from public.tournament_doubles_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join public.tournament_editions ed on ed.id=wc.tournament_edition_id
      join public.tournament_doubles_teams t on t.id in(m.team1_id,m.team2_id) and p_player_id in(t.player1_id,t.player2_id)
      where m.competition_id<>fm.competition_id and (m.status in ('completed','in_progress') or (m.status='scheduled' and t.status='active'))
    ) previous_matches
    where abs_day::bigint*1440+coalesce(scheduled_start_minute,600)<v_first_abs
    order by abs_day desc,coalesce(scheduled_start_minute,600) desc,match_id limit 1;

    if pm.match_id is not null and pm.abs_day>=v_pref_day then
      v_prev_end:=pm.abs_day::bigint*1440+coalesce(pm.scheduled_start_minute,600)
        +pm.duration_minutes+coalesce(rule.post_match_departure_buffer_minutes,60);
      v_depart:=greatest(v_depart,v_prev_end);
    end if;

    q:=public.quote_travel_v2(
      l.source_city,l.source_country_code,l.source_latitude,l.source_longitude,
      l.destination_city,l.destination_country_code,l.destination_latitude,l.destination_longitude,
      l.travel_class,'one_way'
    );
    v_travel:=greatest(30,ceil(
      case when l.travel_mode='private_jet' and l.jet_asset_id is not null
        then coalesce((l.jet_quote->>'estimated_hours')::numeric,(q->>'estimated_hours_one_way')::numeric,1)
        else coalesce((q->>'estimated_hours_one_way')::numeric,1) end
      *60)::integer);
    v_arrive:=v_depart+v_travel;
    v_ready:=v_arrive+coalesce(rule.pre_match_arrival_buffer_minutes,90);
    v_status:=case
      when v_ready>v_first_abs then 'at_risk'
      when (v_arrive/1440)::integer>=v_first_day
        or v_depart>v_pref_day::bigint*1440+540 then 'tight'
      else 'normal'
    end;

    update public.player_travel_legs
    set departure_absolute_day=(v_depart/1440)::integer,
        departure_minute_of_day=(v_depart%1440)::smallint,
        arrival_absolute_day=(v_arrive/1440)::integer,
        arrival_minute_of_day=(v_arrive%1440)::smallint,
        estimated_travel_minutes=v_travel,
        connection_status=v_status,
        first_match_id=case when not fm.doubles then fm.id else null end,
          first_doubles_match_id=case when fm.doubles then fm.id else null end,
        embedded_transition=(pm.match_id is not null and pm.abs_day>=v_pref_day),
        updated_at=now()
    where id=l.id;

    delete from public.player_daily_activity
    where player_id=p_player_id
      and source='travel_plan'
      and reference_id=l.id::text
      and effects_applied_at is null;

    if not (pm.match_id is not null and pm.abs_day>=v_pref_day) then
      select * into gd from public.absolute_game_day_v1((v_depart/1440)::integer);
      select activity_type into v_existing
      from public.player_daily_activity
      where player_id=p_player_id and season=gd.season and month=gd.month and day=gd.day;

      if v_existing is null or v_existing='home' then
        insert into public.player_daily_activity(
          player_id,season,month,day,activity_type,source,reference_id,note
        )
        values(
          p_player_id,gd.season,gd.month,gd.day,
          'travel','travel_plan',l.id::text,
          format('Travel to %s',coalesce(l.destination_city,l.destination_country_code))
        )
        on conflict(player_id,season,month,day) do update set
          activity_type='travel',
          source='travel_plan',
          reference_id=l.id::text,
          note=excluded.note,
          updated_at=now()
        where public.player_daily_activity.effects_applied_at is null
          and public.player_daily_activity.activity_type='home';
      end if;
    end if;

    v_count:=v_count+1;
  end loop;

  return jsonb_build_object('status','synced','tournament_legs',v_count);
end;
$function$;
-- Rebuild only for real human players, after bracket progression has finished.
CREATE FUNCTION ace_doubles_review_private.sync_doubles_travel_v1() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','pg_temp' AS $$
DECLARE ids uuid[];pid uuid;
BEGIN
 IF TG_TABLE_NAME='tournament_doubles_teams' THEN
   IF TG_OP='UPDATE' AND (OLD.status,OLD.player1_id,OLD.player2_id) IS NOT DISTINCT FROM (NEW.status,NEW.player1_id,NEW.player2_id) THEN RETURN NULL;END IF;
   IF TG_OP='INSERT' AND NEW.status<>'active' THEN RETURN NULL;END IF;
   IF TG_OP='UPDATE' AND OLD.status NOT IN ('active','eliminated','champion') AND NEW.status NOT IN ('active','eliminated','champion') THEN RETURN NULL;END IF;
   ids:=CASE WHEN TG_OP='DELETE' THEN ARRAY[OLD.player1_id,OLD.player2_id] WHEN TG_OP='INSERT' THEN ARRAY[NEW.player1_id,NEW.player2_id] ELSE ARRAY[OLD.player1_id,OLD.player2_id,NEW.player1_id,NEW.player2_id] END;
 ELSE
   IF TG_OP='UPDATE' AND (OLD.team1_id,OLD.team2_id,OLD.status,OLD.scheduled_season_week,OLD.scheduled_day,OLD.scheduled_start_minute) IS NOT DISTINCT FROM (NEW.team1_id,NEW.team2_id,NEW.status,NEW.scheduled_season_week,NEW.scheduled_day,NEW.scheduled_start_minute) THEN RETURN NULL;END IF;
   SELECT array_agg(x) INTO ids FROM public.tournament_doubles_teams t cross join lateral unnest(ARRAY[t.player1_id,t.player2_id]) x
   WHERE t.id=ANY(CASE WHEN TG_OP='DELETE' THEN ARRAY[OLD.team1_id,OLD.team2_id] WHEN TG_OP='INSERT' THEN ARRAY[NEW.team1_id,NEW.team2_id] ELSE ARRAY[OLD.team1_id,OLD.team2_id,NEW.team1_id,NEW.team2_id] END);
 END IF;
 FOR pid IN SELECT DISTINCT p.id FROM public.players p WHERE p.id=ANY(ids) AND p.player_type='human' AND p.owner_user_id IS NOT NULL LOOP
   PERFORM public.rebuild_player_travel_plan_v1(pid);
 END LOOP;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.sync_doubles_travel_v1() FROM PUBLIC,anon,authenticated,service_role;
CREATE CONSTRAINT TRIGGER trg_sync_doubles_team_travel AFTER INSERT OR UPDATE OR DELETE ON public.tournament_doubles_teams DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.sync_doubles_travel_v1();
CREATE CONSTRAINT TRIGGER trg_sync_doubles_match_travel AFTER INSERT OR UPDATE OR DELETE ON public.tournament_doubles_matches DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.sync_doubles_travel_v1();
