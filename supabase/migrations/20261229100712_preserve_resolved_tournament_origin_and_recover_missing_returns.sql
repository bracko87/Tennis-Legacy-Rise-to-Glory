set local lock_timeout='2s';
set local statement_timeout='15s';
-- Preserve resolved tournament origins across plan rebuilds.
do $patch$
declare
  fn regprocedure := 'public.rebuild_player_travel_plan_core_v1(uuid)'::regprocedure;
  ddl text;
  src text;
begin
  select pg_get_functiondef(oid),prosrc into strict ddl,src from pg_proc where oid=fn;
  if position('resolved tournament origin v2' in src)>0 then return; end if;
  if md5(src)<>'18bbbcc2dae1f9f66c2c5fee7c6009f9' then
    raise exception 'Unexpected planner version. Review before applying.';
  end if;
  ddl:=replace(ddl,'  v_prev_end:=v_current-1;', $seed$  v_prev_end:=v_current-1;
  -- resolved tournament origin v2. Retain the actual location after elimination.
  -- Never send a player home while singles or doubles is active.
  if v_source_type='tournament' and v_source_ref is not null
     and not public.player_tournament_commitment_unresolved_v1(p_player_id,v_source_ref)
     and exists (
       select 1 from public.player_commitment_locations_v1(p_player_id) prev
       where prev.commitment_type='tournament' and prev.reference_id=v_source_ref
         and prev.end_absolute_day<v_current
     ) then
    v_had:=true;
    -- Leave processed days intact. Use today if daily processing is still pending.
    if exists (select 1 from public.player_career_day_processing_state st
               where st.player_id=p_player_id and st.last_processed_absolute_day>=v_current)
       or exists (select 1 from public.player_daily_activity a where a.player_id=p_player_id
                  and public.game_day_absolute_v1(a.season,a.month,a.day)=v_current
                  and a.effects_applied_at is not null) then
      v_prev_end:=v_current;
    end if;
  end if;$seed$);
  ddl:=replace(ddl,$old$if v_had and v_source_type<>'home' and not v_unresolved_tournament then$old$,
  $new$if v_had and v_source_type<>'home' and
       (case when v_source_type='tournament' and c.commitment_type='tournament'
             then not public.player_tournament_commitment_unresolved_v1(p_player_id,v_source_ref)
             else not v_unresolved_tournament end) then$new$);
  -- Require separate days for the return and the next outbound flight.
  ddl:=replace(ddl,'v_return_home:=c.start_absolute_day>v_prev_end+1',
                   'v_return_home:=c.start_absolute_day>v_prev_end+2');
  if position('resolved tournament origin v2' in ddl)=0 or position('v_prev_end+2' in ddl)=0
     or position('then not public.player_tournament_commitment_unresolved_v1' in ddl)=0 then
    raise exception 'Planner patch incomplete';
  end if;
  execute ddl;
end
$patch$;
create temporary table tl_returns on commit drop as
select a.*,t.destination_reference_id next_ref,t.id old_leg
from (with d as (select game_day_absolute_v1(season,month,day) today from get_current_game_day_internal_v1()), x as materialized (select l.player_id,l.current_city,l.source_reference_id,today,last_processed_absolute_day done from player_location_state l cross join d left join player_career_day_processing_state using(player_id) where location_type='tournament' and not player_tournament_commitment_unresolved_v1(l.player_id,l.source_reference_id)) select x.*,c.*,f.* from x cross join lateral (select max(end_absolute_day) filter(where reference_id=source_reference_id) ended,min(start_absolute_day) filter(where end_absolute_day>=today) upcoming from player_commitment_locations_v1(x.player_id)) c left join lateral (select destination_city dest,departure_absolute_day dep,route_choice pref from player_travel_legs t left join player_tournament_transfer_preferences p on p.player_id=t.player_id and p.source_competition_id::text=x.source_reference_id and p.competition_id::text=t.destination_reference_id where t.player_id=x.player_id and status='planned' order by departure_absolute_day limit 1) f on true) a join public.player_travel_legs t using(player_id)
where a.ended<a.today and a.upcoming>a.today+2 and a.done=a.today and a.dep>a.today+1
and a.pref is distinct from 'direct' and t.status='planned' and t.purpose='tournament'
and t.source_reference_id=a.source_reference_id and t.departure_absolute_day=a.dep
and not exists (select 1 from public.player_travel_legs z where z.player_id=a.player_id
 and z.status='planned' and z.id<>t.id)
and not exists (select 1 from public.player_daily_activity y where y.player_id=a.player_id
 and public.game_day_absolute_v1(y.season,y.month,y.day)=a.today+1 and (y.activity_type<>'home' or y.effects_applied_at is not null));
do $repair$
declare r record;
begin
 for r in select * from tl_returns order by player_id loop
  perform 1 from public.player_location_state where player_id=r.player_id and source_reference_id=r.source_reference_id for update;
  if not found then raise exception 'Location changed'; end if;
  perform 1 from public.player_travel_legs where id=r.old_leg and status='planned' for update;
  if not found then raise exception 'Itinerary changed'; end if;
  perform public.rebuild_player_travel_plan_v1(r.player_id);
  if (select count(*) from public.player_travel_legs where player_id=r.player_id and status='planned')<>2
  or not exists (select 1 from public.player_travel_legs h join public.player_travel_legs n using(player_id)
    join public.player_daily_activity a on a.player_id=h.player_id and a.reference_id=h.id::text and a.activity_type='travel'
    where h.player_id=r.player_id and h.status='planned' and n.status='planned'
    and h.purpose='return_home' and h.source_reference_id=r.source_reference_id
    and h.destination_city=public.get_player_home_base_v1(r.player_id)->>'city'
    and h.departure_absolute_day=r.today+1 and h.arrival_absolute_day<n.departure_absolute_day
    and n.source_location_type='home' and n.source_city=h.destination_city
    and n.destination_reference_id=r.next_ref and n.departure_absolute_day=r.dep
    and coalesce(n.connection_status,'')<>'at_risk') then raise exception 'Invalid return from % to %',r.current_city,r.dest; end if;
 end loop;
end
$repair$;