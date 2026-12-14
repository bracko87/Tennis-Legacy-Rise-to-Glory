-- Additive notification-only change. Does not reschedule fixtures.
DO $guard$
BEGIN
 IF (select md5(prosrc) from pg_proc where oid='public.notify_doubles_match_scheduled_v1()'::regprocedure) IS DISTINCT FROM '379a3fffbfdd3566c12038fd5ebe003e'
 THEN RAISE EXCEPTION 'Doubles schedule trigger source drift'; END IF;
END
$guard$;
INSERT INTO public.notification_catalog(code,label,reason,category,severity,is_active,source_name,default_push,default_email,default_route,trigger_event,default_in_app,title_template,message_template,trigger_condition,trigger_mechanism,is_user_configurable)
SELECT 'doubles.match.rescheduled','Doubles Match Rescheduled','A previously confirmed doubles match changed time, day or court.','tournament','warning',true,source_name,default_push,default_email,default_route,'doubles_match_rescheduled',true,'Doubles match rescheduled','Your confirmed doubles match schedule changed.','A previously confirmed doubles match is rescheduled.',trigger_mechanism,false
FROM public.notification_catalog WHERE code='doubles.match.scheduled'
ON CONFLICT(code) DO NOTHING;
DO $catalog$
BEGIN
 IF NOT EXISTS(select 1 from public.notification_catalog where code='doubles.match.rescheduled' and is_active and default_in_app and not is_user_configurable and severity='warning') THEN RAISE EXCEPTION 'Reschedule catalog invalid'; END IF;
END
$catalog$;
CREATE OR REPLACE FUNCTION public.notify_doubles_match_scheduled_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_t1 public.tournament_doubles_teams%rowtype;
  v_t2 public.tournament_doubles_teams%rowtype;
  v_tournament text;
  v_city text;
  v_route text;
  v_hour integer;
  v_minute integer;
  v_schedule text;
  v_partner_name text;
  v_opponents text;
  v_team_id uuid;
  v_partner_id uuid;
  r record;
  v_previous_week integer; v_previous_day integer; v_previous_minute integer; v_previous_court integer;
  v_previous_schedule text; v_rescheduled boolean; v_reason text; v_code text; v_event_key text;
begin
  if new.status<>'scheduled'
     or new.team1_id is null
     or new.team2_id is null
     or new.scheduled_start_minute is null then
    return new;
  end if;

  if tg_op='UPDATE'
     and old.scheduled_start_minute is not distinct from new.scheduled_start_minute
     and old.scheduled_season_week is not distinct from new.scheduled_season_week
     and old.scheduled_day is not distinct from new.scheduled_day
     and old.court_number is not distinct from new.court_number then
    return new;
  end if;

  select * into v_t1 from public.tournament_doubles_teams where id=new.team1_id;
  select * into v_t2 from public.tournament_doubles_teams where id=new.team2_id;

  select ts.name,ts.city
  into v_tournament,v_city
  from public.tournament_world_competitions wc
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=ed.tournament_series_id
  where wc.id=new.competition_id;

  v_route:=format('/game/tournaments/%s/doubles',new.competition_id);
  v_hour:=floor(new.scheduled_start_minute/60.0)::integer;
  v_minute:=mod(new.scheduled_start_minute,60);
  v_schedule:=format(
    'Season Week %s · Day %s · %s:%s%s',
    new.scheduled_season_week,
    new.scheduled_day,
    lpad(v_hour::text,2,'0'),
    lpad(v_minute::text,2,'0'),
    case when new.court_number is null then '' else format(' · Court %s',new.court_number) end
  );

  for r in
    select p.id,p.owner_user_id
    from public.players p
    where p.id in (
      v_t1.player1_id,v_t1.player2_id,
      v_t2.player1_id,v_t2.player2_id
    )
      and p.owner_user_id is not null
  loop
    if r.id in (v_t1.player1_id,v_t1.player2_id) then
      v_team_id:=v_t1.id;
      v_partner_id:=case when r.id=v_t1.player1_id then v_t1.player2_id else v_t1.player1_id end;
      select
        trim(p1.first_name||' '||p1.last_name)||' & '||
        trim(p2.first_name||' '||p2.last_name)
      into v_opponents
      from public.players p1,public.players p2
      where p1.id=v_t2.player1_id and p2.id=v_t2.player2_id;
    else
      v_team_id:=v_t2.id;
      v_partner_id:=case when r.id=v_t2.player1_id then v_t2.player2_id else v_t2.player1_id end;
      select
        trim(p1.first_name||' '||p1.last_name)||' & '||
        trim(p2.first_name||' '||p2.last_name)
      into v_opponents
      from public.players p1,public.players p2
      where p1.id=v_t1.player1_id and p2.id=v_t1.player2_id;
    end if;

    select trim(first_name||' '||last_name)
    into v_partner_name
    from public.players
    where id=v_partner_id;

    -- OLD is authoritative when a confirmed slot exists. If the scheduler
    -- temporarily cleared it, use the most recent previously notified slot.
    v_previous_week:=old.scheduled_season_week;
    v_previous_day:=old.scheduled_day;
    v_previous_minute:=old.scheduled_start_minute;
    v_previous_court:=old.court_number;
    if v_previous_minute is null then
      select (n.payload->>'season_week')::integer,(n.payload->>'day')::integer,
             (n.payload->>'start_minute')::integer,(n.payload->>'court_number')::integer
      into v_previous_week,v_previous_day,v_previous_minute,v_previous_court
      from public.user_notifications n
      where n.user_id=r.owner_user_id and n.player_id=r.id
        and n.notification_code in ('doubles.match.scheduled','doubles.match.rescheduled')
        and n.payload->>'match_id'=new.id::text
        and jsonb_typeof(n.payload->'start_minute')='number'
        and jsonb_typeof(n.payload->'season_week')='number'
        and jsonb_typeof(n.payload->'day')='number'
      order by n.created_at desc,n.id desc limit 1;
    end if;
    if v_previous_minute is not null and
       (v_previous_week,v_previous_day,v_previous_minute,v_previous_court) is not distinct from
       (new.scheduled_season_week,new.scheduled_day,new.scheduled_start_minute,new.court_number) then
      continue;
    end if;
    v_rescheduled:=v_previous_minute is not null and v_previous_week is not null and v_previous_day is not null;
    v_previous_schedule:=case when v_rescheduled then format('Season Week %s · Day %s · %s:%s%s',
      v_previous_week,v_previous_day,lpad((v_previous_minute/60)::text,2,'0'),lpad(mod(v_previous_minute,60)::text,2,'0'),
      case when v_previous_court is null then '' else format(' · Court %s',v_previous_court) end) end;
    v_reason:=case when new.schedule_reason='conflict_rescheduled' then 'The scheduler recorded a scheduling conflict.' else 'The confirmed schedule has changed; no specific reason was recorded.' end;
    v_code:=case when v_rescheduled then 'doubles.match.rescheduled' else 'doubles.match.scheduled' end;
    v_event_key:=case when v_rescheduled then format('doubles-match:%s:reschedule:%s:%s:%s:%s:%s:%s:%s:%s:%s:%s',
      new.id,txid_current(),v_previous_week,v_previous_day,v_previous_minute,coalesce(v_previous_court,0),
      new.scheduled_season_week,new.scheduled_day,new.scheduled_start_minute,coalesce(new.court_number,0),r.id)
    else format('doubles-match:%s:schedule:%s:%s:%s:%s:%s',new.id,new.scheduled_season_week,new.scheduled_day,new.scheduled_start_minute,coalesce(new.court_number,0),r.id) end;
    perform public.emit_notification_v1(
      r.owner_user_id,
      r.id,
      v_code,
      case when v_rescheduled then 'Doubles match rescheduled · '||v_tournament else 'Doubles match scheduled · '||v_tournament end,
      case when v_rescheduled then format(
        'Your %s match with %s against %s has been rescheduled. Previous (game time): %s. New (game time): %s. %s Your tactic locks one game hour before the new match time.',
        new.round_label,v_partner_name,v_opponents,v_previous_schedule,v_schedule,v_reason)
      else format(
        'Your %s match with %s against %s is scheduled for %s. Your tactic locks one game hour before the match.',
        new.round_label,v_partner_name,v_opponents,v_schedule) end,
      v_route,
      jsonb_build_object(
        'competition_id',new.competition_id,
        'tournament_name',v_tournament,
        'city',v_city,
        'match_id',new.id,
        'team_id',v_team_id,
        'partner_name',v_partner_name,
        'opponents',v_opponents,
        'round_label',new.round_label,
        'season_week',new.scheduled_season_week,
        'day',new.scheduled_day,
        'start_minute',new.scheduled_start_minute,
        'court_number',new.court_number,
        'tactic_lock_game_second',public.doubles_match_game_second_v1(new.id)-3600,
        'action_url',v_route
      ) || case when v_rescheduled then jsonb_build_object(
        'previous_season_week',v_previous_week,'previous_day',v_previous_day,'previous_start_minute',v_previous_minute,
        'previous_court_number',v_previous_court,'previous_schedule',v_previous_schedule,'new_schedule',v_schedule,
        'schedule_reason',new.schedule_reason,'reason_text',v_reason) else '{}'::jsonb end,
      v_event_key
    );
  end loop;

  return new;
end;
$function$;
