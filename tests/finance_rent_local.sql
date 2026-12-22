\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE private.tennis_financial_recovery_control_v1(id boolean primary key,enabled boolean);
INSERT INTO private.tennis_financial_recovery_control_v1 VALUES(true,true);
CREATE TABLE public.player_career_finance_accounts(player_id uuid primary key,balance bigint check(balance>=0));
CREATE TABLE private.tennis_financial_recovery_state_v1(player_id uuid primary key,renting_since_day integer,monthly_rent bigint,residual_debt bigint,updated_at timestamptz);
CREATE TABLE private.tennis_recovery_rent_periods_v1(player_id uuid,due_day integer,amount bigint,status text,primary key(player_id,due_day));
CREATE TABLE public.test_recovery_ledger(player_id uuid,k text,amount bigint,primary key(player_id,k));
CREATE FUNCTION private.tennis_recovery_post_v1(p uuid,a bigint,c text,k text,d integer,m jsonb) RETURNS jsonb LANGUAGE plpgsql AS $f$
BEGIN
 INSERT INTO public.test_recovery_ledger VALUES(p,k,a) ON CONFLICT DO NOTHING;
 IF FOUND THEN UPDATE public.player_career_finance_accounts SET balance=balance+a WHERE player_id=p; END IF;
 RETURN jsonb_build_object('status','posted');
END $f$;
\ir finance_rent_candidate.sql
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000001'; r jsonb;
BEGIN
 INSERT INTO public.player_career_finance_accounts VALUES(p,50);
 INSERT INTO private.tennis_financial_recovery_state_v1 VALUES(p,10,100,200,now());
 r:=private.tennis_recovery_rent_tick_v1(p,39);
 -- Before first rent, residual debt can be collected.
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>0 THEN RAISE EXCEPTION 'Residual collection failed'; END IF;
 r:=private.tennis_recovery_rent_tick_v1(p,40);
 IF r->>'status'<>'rent_pending' THEN RAISE EXCEPTION 'Missing pending rent'; END IF;
 UPDATE public.player_career_finance_accounts SET balance=300 WHERE player_id=p;
 r:=private.tennis_recovery_rent_tick_v1(p,40);
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>50 OR (SELECT residual_debt FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p)<>0 THEN RAISE EXCEPTION 'Rent or debt settlement failed'; END IF;
 PERFORM private.tennis_recovery_rent_tick_v1(p,40);
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>50 THEN RAISE EXCEPTION 'Duplicate charge'; END IF;
 RAISE NOTICE 'PASS: rental due date, insufficient funds, debt settlement and retry';
END $test$;
ROLLBACK;
