\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE private.tennis_financial_recovery_control_v1(id boolean primary key,enabled boolean);
INSERT INTO private.tennis_financial_recovery_control_v1 VALUES(true,true);
CREATE TABLE public.players(id uuid primary key,player_type text,owner_user_id uuid);
CREATE TABLE public.player_career_finance_accounts(player_id uuid primary key,balance bigint check(balance>=0));
CREATE TABLE private.tennis_financial_recovery_state_v1(player_id uuid primary key,bankruptcy_day integer,last_repayment_day integer,updated_at timestamptz);
CREATE TABLE private.tennis_emergency_loans_v1(player_id uuid,loan_no integer,issued_day integer,obligation_key text,principal_remaining bigint default 10000,interest_remaining bigint default 2500,installments_paid integer default 0,last_installment_day integer,status text default 'active',primary key(player_id,loan_no));
CREATE TABLE public.game_clock(id integer primary key,is_paused boolean,day integer);
INSERT INTO public.game_clock VALUES(1,false,42);
CREATE FUNCTION public.get_game_clock_v1() RETURNS TABLE(speed_multiplier integer) LANGUAGE sql AS 'SELECT 1';
CREATE FUNCTION public.get_current_game_day_internal_v1() RETURNS TABLE(season integer,month integer,day integer) LANGUAGE sql AS 'SELECT 1,1,day FROM public.game_clock';
CREATE FUNCTION public.game_day_absolute_v1(integer,integer,integer) RETURNS integer LANGUAGE sql AS 'SELECT $3';
CREATE FUNCTION public.ensure_player_career_finance_v1(uuid) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN RETURN; END $f$;
CREATE TABLE public.test_recovery_ledger(player_id uuid,k text,amount bigint,primary key(player_id,k));
CREATE FUNCTION private.tennis_recovery_post_v1(p uuid,a bigint,c text,k text,d integer,m jsonb) RETURNS jsonb LANGUAGE plpgsql AS $f$
BEGIN
 INSERT INTO public.test_recovery_ledger VALUES(p,k,a) ON CONFLICT DO NOTHING;
 IF FOUND THEN UPDATE public.player_career_finance_accounts SET balance=balance+a WHERE player_id=p; END IF;
 RETURN jsonb_build_object('status','posted');
END $f$;
CREATE FUNCTION private.tennis_recovery_notify_v1(uuid,text,text,jsonb) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN RETURN; END $f$;
CREATE FUNCTION private.tennis_recovery_pilot_notify_v1(uuid,text,text,jsonb) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN RETURN; END $f$;
\ir ../supabase/migrations/20261222090100_finance_hotel_recovery_candidate.sql
\ir ../supabase/migrations/20261222090300_finance_global_repayment_candidate.sql
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000001'; n integer; r jsonb;
BEGIN
 INSERT INTO public.players VALUES(p,'human',p);
 INSERT INTO public.player_career_finance_accounts VALUES(p,4);
 FOR n IN 1..3 LOOP
  IF NOT private.tennis_hotel_recovery_issue_v1(p,100,'tournament-hotel:'||n,41) THEN RAISE EXCEPTION 'Loan % failed',n; END IF;
  UPDATE public.player_career_finance_accounts SET balance=4 WHERE player_id=p;
  IF private.tennis_hotel_recovery_issue_v1(p,100,'tournament-hotel:'||n,41) THEN RAISE EXCEPTION 'Duplicate loan'; END IF;
 END LOOP;
 IF private.tennis_hotel_recovery_issue_v1(p,100,'staff-salary:4',42) THEN RAISE EXCEPTION 'Fourth loan issued'; END IF;
 IF (SELECT count(*) FROM private.tennis_emergency_loans_v1 WHERE player_id=p AND issued_day=42)<>3 THEN RAISE EXCEPTION 'Loan count or date incorrect'; END IF;
 UPDATE public.player_career_finance_accounts SET balance=7500 WHERE player_id=p;
 r:=private.tennis_recovery_global_tick_v1();
 IF (r->>'installments_paid')::integer<>0 THEN RAISE EXCEPTION 'Premature repayment'; END IF;
 UPDATE public.game_clock SET day=49;
 r:=private.tennis_recovery_global_tick_v1();
 IF (r->>'installments_paid')::integer<>3 OR (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>0 THEN RAISE EXCEPTION 'Repayment failed: %',r; END IF;
 r:=private.tennis_recovery_global_tick_v1();
 IF (r->>'installments_paid')::integer<>0 THEN RAISE EXCEPTION 'Duplicate repayment'; END IF;
 IF (SELECT sum(principal_remaining+interest_remaining) FROM private.tennis_emergency_loans_v1 WHERE player_id=p)<>30000 THEN RAISE EXCEPTION 'Remaining debt incorrect'; END IF;
 RAISE NOTICE 'PASS: three loans, duplicate prevention, issuance date, repayment timing and retry';
END $test$;
ROLLBACK;
