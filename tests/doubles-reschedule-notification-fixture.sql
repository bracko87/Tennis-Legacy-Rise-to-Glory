-- Disposable fixture: exact original trigger definition, minimal table/emit dependencies.
CREATE ROLE service_role;
CREATE ROLE anon;
CREATE TABLE public.notification_catalog(code text primary key,label text,reason text,category text,severity text,is_active boolean,source_name text,default_push boolean,default_email boolean,default_route text,trigger_event text,default_in_app boolean,title_template text,message_template text,trigger_condition text,trigger_mechanism text,is_user_configurable boolean);
INSERT INTO public.notification_catalog(code,label,category,severity,is_active,source_name,default_push,default_email,default_in_app,is_user_configurable) VALUES('doubles.match.scheduled','Scheduled','tournament','info',true,'Doubles',false,false,true,false);
CREATE TABLE public.players(id uuid primary key,owner_user_id uuid,first_name text,last_name text);
CREATE TABLE public.tournament_doubles_teams(id uuid primary key,player1_id uuid,player2_id uuid);
CREATE TABLE public.tournament_series(id uuid primary key,name text,city text);
CREATE TABLE public.tournament_editions(id uuid primary key,tournament_series_id uuid);
CREATE TABLE public.tournament_world_competitions(id uuid primary key,tournament_edition_id uuid);
CREATE TABLE public.tournament_doubles_matches(id uuid primary key,competition_id uuid,round_label text,status text,team1_id uuid,team2_id uuid,scheduled_season_week integer,scheduled_day integer,scheduled_start_minute integer,court_number integer,schedule_reason text);
CREATE TABLE public.user_notifications(id uuid primary key default gen_random_uuid(),user_id uuid,player_id uuid,notification_code text,title text,message text,route text,payload jsonb,event_key text,created_at timestamptz default clock_timestamp(),unique(user_id,event_key));
CREATE FUNCTION public.doubles_match_game_second_v1(uuid) RETURNS bigint LANGUAGE sql AS 'select 2318400::bigint';
CREATE FUNCTION public.emit_notification_v1(uuid,uuid,text,text,text,text,jsonb,text) RETURNS uuid LANGUAGE sql AS 'insert into public.user_notifications(user_id,player_id,notification_code,title,message,route,payload,event_key) values($1,$2,$3,$4,$5,$6,$7,$8) on conflict(user_id,event_key) do nothing returning id';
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

    perform public.emit_notification_v1(
      r.owner_user_id,
      r.id,
      'doubles.match.scheduled',
      case
        when tg_op='UPDATE' and old.scheduled_start_minute is not null
          then 'Doubles match rescheduled · '||v_tournament
        else 'Doubles match scheduled · '||v_tournament
      end,
      format(
        'Your %s match with %s against %s is scheduled for %s. Your tactic locks one game hour before the match.',
        new.round_label,v_partner_name,v_opponents,v_schedule
      ),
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
      ),
      format(
        'doubles-match:%s:schedule:%s:%s:%s:%s:%s',
        new.id,new.scheduled_season_week,new.scheduled_day,new.scheduled_start_minute,
        coalesce(new.court_number,0),r.id
      )
    );
  end loop;

  return new;
end;
$function$;

REVOKE ALL ON FUNCTION public.notify_doubles_match_scheduled_v1() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.notify_doubles_match_scheduled_v1() TO service_role;
CREATE TRIGGER notify_fixture AFTER UPDATE OF scheduled_season_week,scheduled_day,scheduled_start_minute,court_number ON public.tournament_doubles_matches FOR EACH ROW EXECUTE FUNCTION public.notify_doubles_match_scheduled_v1();
