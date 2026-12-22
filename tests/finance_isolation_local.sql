BEGIN;
CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE public.players(id uuid primary key,player_type text,owner_user_id uuid,created_at timestamptz default now());
CREATE TABLE public.player_career_finance_accounts(player_id uuid primary key,balance bigint check(balance>=0),processed_through_absolute_day integer,updated_at timestamptz);
CREATE TABLE public.career_finance_transactions(player_id uuid,game_absolute_day integer,idempotency_key text);
CREATE FUNCTION public.get_current_game_day_internal_v1() RETURNS TABLE(season integer,month integer,day integer) LANGUAGE sql AS $$SELECT 1,1,2$$;
CREATE FUNCTION public.game_day_absolute_v1(integer,integer,integer) RETURNS integer LANGUAGE sql AS $$SELECT 2$$;
CREATE FUNCTION public.ensure_player_career_finance_v1(uuid) RETURNS void LANGUAGE plpgsql AS $$BEGIN NULL; END$$;
CREATE FUNCTION public.process_due_travel_legs_v1(uuid,integer) RETURNS jsonb LANGUAGE sql AS $$SELECT '{}'::jsonb$$;
CREATE FUNCTION public.process_due_career_tax_v1(uuid,integer) RETURNS jsonb LANGUAGE sql AS $$SELECT '{}'::jsonb$$;
CREATE FUNCTION public.process_player_sponsor_payments_v1(uuid,integer) RETURNS jsonb LANGUAGE sql AS $$SELECT '{}'::jsonb$$;
CREATE FUNCTION public.reconcile_career_finance_running_balances_v1(uuid) RETURNS jsonb LANGUAGE sql AS $$SELECT '{}'::jsonb$$;
CREATE FUNCTION public.process_tournament_hotel_day_v1(uuid,integer) RETURNS jsonb LANGUAGE plpgsql AS $$BEGIN IF NOT EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=$1 AND game_absolute_day=$2) THEN UPDATE public.player_career_finance_accounts SET balance=balance-110 WHERE player_id=$1; INSERT INTO public.career_finance_transactions VALUES($1,$2,'hotel'); END IF; RETURN '{}'::jsonb; END$$;
CREATE OR REPLACE FUNCTION public.process_human_finance_to_current_day_v1(p_player_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  gd record;
  v_abs integer;
  p record;
  v_from integer;
  v_day integer;
  v_players integer:=0;
  v_days integer:=0;
  v_travel jsonb;
  v_tax jsonb;
  v_hotel jsonb;
  v_sponsors jsonb;
  v_reconcile jsonb;
begin
  select * into gd from public.get_current_game_day_internal_v1();
  v_abs:=public.game_day_absolute_v1(gd.season,gd.month,gd.day);

  for p in
    select pl.id
    from public.players pl
    where pl.player_type='human'
      and pl.owner_user_id is not null
      and (p_player_id is null or pl.id=p_player_id)
    order by pl.created_at,pl.id
  loop
    perform public.ensure_player_career_finance_v1(p.id);

    v_travel:=public.process_due_travel_legs_v1(p.id,v_abs);
    v_tax:=public.process_due_career_tax_v1(p.id,v_abs);
    v_sponsors:=public.process_player_sponsor_payments_v1(p.id,v_abs);

    select coalesce(
      a.processed_through_absolute_day+1,
      (select min(t.game_absolute_day)
       from public.career_finance_transactions t
       where t.player_id=p.id and t.idempotency_key='career-opening-balance'),
      v_abs
    ) into v_from
    from public.player_career_finance_accounts a
    where a.player_id=p.id;

    if v_from<=v_abs then
      for v_day in select generate_series(v_from,v_abs)
      loop
        v_hotel:=public.process_tournament_hotel_day_v1(p.id,v_day);
        v_days:=v_days+1;
      end loop;
    else
      v_hotel:=public.process_tournament_hotel_day_v1(p.id,v_abs);
    end if;

    update public.player_career_finance_accounts
    set processed_through_absolute_day=v_abs,updated_at=now()
    where player_id=p.id;

    v_reconcile:=public.reconcile_career_finance_running_balances_v1(p.id);
    v_players:=v_players+1;
  end loop;

  return jsonb_build_object(
    'status','processed','through_absolute_day',v_abs,'players',v_players,'hotel_days_checked',v_days
  );
end;
$function$;
INSERT INTO public.players(id,player_type,owner_user_id) VALUES ('00000000-0000-0000-0000-000000000001','human','00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000002','human','00000000-0000-0000-0000-000000000012');
INSERT INTO public.player_career_finance_accounts VALUES ('00000000-0000-0000-0000-000000000001',4,1,now()),('00000000-0000-0000-0000-000000000002',500,1,now());
CREATE TABLE public.game_clock(id integer,is_paused boolean);
INSERT INTO public.game_clock VALUES(1,false);
CREATE FUNCTION public.get_game_clock_v1() RETURNS TABLE(speed_multiplier integer) LANGUAGE sql AS $$SELECT 1$$;
CREATE TABLE public.finance_test_incidents(key text primary key,details jsonb);
CREATE FUNCTION public.raise_system_incident_v1(text,text,text,text,text,jsonb) RETURNS uuid LANGUAGE plpgsql AS $$BEGIN INSERT INTO public.finance_test_incidents VALUES($5,$6) ON CONFLICT(key) DO UPDATE SET details=excluded.details; RETURN gen_random_uuid(); END$$;
CREATE FUNCTION public.resolve_system_incident_by_dedupe_v1(text,text) RETURNS integer LANGUAGE plpgsql AS $$BEGIN DELETE FROM public.finance_test_incidents WHERE key=$1; RETURN 1; END$$;
\ir ../supabase/migrations/20261222090000_finance_player_failure_isolation.sql
\ir finance_hourly_monitor_candidate.sql
DO $$DECLARE r jsonb; BEGIN
r:=private.tennis_finance_hourly_monitored_v1();
IF r->>'status' IS DISTINCT FROM 'partial_failure' OR (r->>'players')::int IS DISTINCT FROM 1 OR jsonb_array_length(r->'failed_players') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Unexpected result %',r; END IF;
IF NOT EXISTS(SELECT 1 FROM public.player_career_finance_accounts WHERE player_id='00000000-0000-0000-0000-000000000001' AND balance=4 AND processed_through_absolute_day=1) THEN RAISE EXCEPTION 'Failed player changed'; END IF;
IF NOT EXISTS(SELECT 1 FROM public.player_career_finance_accounts WHERE player_id='00000000-0000-0000-0000-000000000002' AND balance=390 AND processed_through_absolute_day=2) THEN RAISE EXCEPTION 'Healthy player not processed'; END IF;
IF NOT EXISTS(SELECT 1 FROM public.finance_test_incidents WHERE key='finance:player-partial-failure-v1') THEN RAISE EXCEPTION 'Missing incident'; END IF;
RAISE NOTICE 'PASS: isolation, checkpoint, healthy player, partial failure incident';
UPDATE public.player_career_finance_accounts SET balance=500 WHERE player_id='00000000-0000-0000-0000-000000000001';
r:=private.tennis_finance_hourly_monitored_v1();
IF r->>'status' IS DISTINCT FROM 'processed' OR EXISTS(SELECT 1 FROM public.finance_test_incidents) THEN RAISE EXCEPTION 'Recovery not reported %',r; END IF;
IF NOT EXISTS(SELECT 1 FROM public.player_career_finance_accounts WHERE player_id='00000000-0000-0000-0000-000000000002' AND balance=390) THEN RAISE EXCEPTION 'Duplicate charge'; END IF;
RAISE NOTICE 'PASS: incident resolution and retry';
END$$;
ROLLBACK;
