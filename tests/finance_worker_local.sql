\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS private;
CREATE TABLE private.tennis_financial_recovery_control_v1(id boolean primary key,enabled boolean);
INSERT INTO private.tennis_financial_recovery_control_v1 VALUES(true,true);
CREATE TABLE public.player_career_finance_accounts(player_id uuid primary key,balance bigint check(balance>=0));
CREATE TABLE private.tennis_financial_recovery_state_v1(player_id uuid primary key,bankruptcy_day integer,renting_since_day integer,monthly_rent bigint,residual_debt bigint,updated_at timestamptz);
CREATE TABLE private.tennis_emergency_loans_v1(player_id uuid,loan_no integer,status text,issued_day integer,installments_paid integer,last_installment_day integer,principal_remaining bigint,interest_remaining bigint,primary key(player_id,loan_no));
CREATE TABLE public.private_life_asset_catalog(code text primary key,category text);
CREATE TABLE public.private_life_player_assets(id uuid primary key,player_id uuid,catalog_code text,sold_absolute_day integer,trade_locked boolean,sold_price bigint,sale_transaction_id uuid);
CREATE TABLE public.private_life_asset_sale_listings(player_id uuid,status text);
CREATE TABLE public.player_lifestyle_state(player_id uuid primary key,active_residence_asset_id uuid,pending_residence_asset_id uuid,pending_effective_absolute_day integer,last_relocation_absolute_day integer,updated_at timestamptz);
CREATE TABLE public.test_recovery_ledger(player_id uuid,k text,amount bigint,id uuid default gen_random_uuid(),primary key(player_id,k));
CREATE FUNCTION public.private_life_owned_asset_market_value_v2(uuid,integer) RETURNS bigint LANGUAGE sql AS 'SELECT 20000::bigint';
CREATE FUNCTION private.tennis_recovery_post_v1(p uuid,a bigint,c text,k text,d integer,m jsonb) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE t uuid;
BEGIN
 INSERT INTO public.test_recovery_ledger(player_id,k,amount) VALUES(p,k,a) ON CONFLICT DO NOTHING RETURNING id INTO t;
 IF FOUND THEN UPDATE public.player_career_finance_accounts SET balance=balance+a WHERE player_id=p; ELSE SELECT id INTO t FROM public.test_recovery_ledger WHERE player_id=p AND test_recovery_ledger.k=tennis_recovery_post_v1.k; END IF;
 RETURN t;
END $f$;
CREATE FUNCTION private.tennis_recovery_notify_v1(uuid,text,text,jsonb) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN RETURN; END $f$;
CREATE TABLE private.tennis_recovery_rent_periods_v1(player_id uuid,due_day integer,amount bigint,status text,primary key(player_id,due_day));
CREATE TABLE public.game_clock(id integer primary key,is_paused boolean,day integer);
INSERT INTO public.game_clock VALUES(1,false,37);
CREATE FUNCTION public.get_game_clock_v1() RETURNS TABLE(speed_multiplier integer) LANGUAGE sql AS 'SELECT 1';
CREATE FUNCTION public.get_current_game_day_internal_v1() RETURNS TABLE(season integer,month integer,day integer) LANGUAGE sql AS 'SELECT 1,1,day FROM public.game_clock';
CREATE FUNCTION public.game_day_absolute_v1(integer,integer,integer) RETURNS integer LANGUAGE sql AS 'SELECT $3';
CREATE FUNCTION private.tennis_recovery_pilot_tick_v1() RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''status'',''pilot'')';
CREATE FUNCTION private.tennis_recovery_pilot_notify_v1(uuid,text,text,jsonb) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN RETURN; END $f$;
ALTER TABLE private.tennis_financial_recovery_state_v1 ADD COLUMN last_repayment_day integer;
\ir finance_bankruptcy_candidate.sql
\ir finance_rent_candidate.sql
\ir ../supabase/migrations/20261222090300_finance_global_repayment_candidate.sql
\ir finance_worker_candidate.sql
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000001'; a uuid:='00000000-0000-0000-0000-000000000002'; r jsonb;
BEGIN
 INSERT INTO public.player_career_finance_accounts VALUES(p,4);
 INSERT INTO private.tennis_financial_recovery_state_v1(player_id,monthly_rent,residual_debt,updated_at) VALUES(p,0,0,now());
 INSERT INTO private.tennis_emergency_loans_v1 SELECT p,n,'active',10*n,0,NULL,10000,2500 FROM generate_series(1,3) n;
 INSERT INTO public.private_life_asset_catalog VALUES('home','apartment');
 INSERT INTO public.private_life_player_assets VALUES(a,p,'home',NULL,false,NULL,NULL);
 INSERT INTO public.player_lifestyle_state VALUES(p,a,NULL,NULL,NULL,now());
 UPDATE private.tennis_financial_recovery_control_v1 SET enabled=false;
 IF private.tennis_recovery_worker_v1(500)->>'status'<>'pilot' THEN RAISE EXCEPTION 'Pilot fallback failed'; END IF;
 UPDATE private.tennis_financial_recovery_control_v1 SET enabled=true;
 r:=private.tennis_recovery_worker_v1(500);
 IF r->>'status'<>'processed' OR (r->>'bankruptcies')::integer<>1 THEN RAISE EXCEPTION 'Worker bankruptcy failed: %',r; END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p AND monthly_rent=500 AND renting_since_day=37) THEN RAISE EXCEPTION 'Rental configuration failed'; END IF;
 UPDATE public.game_clock SET day=67;
 UPDATE public.player_career_finance_accounts SET balance=600 WHERE player_id=p;
 r:=private.tennis_recovery_worker_v1(500);
 IF r->>'status'<>'processed' OR NOT EXISTS(SELECT 1 FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=p AND due_day=67 AND amount=500 AND status='posted') THEN RAISE EXCEPTION 'Worker rent failed: %',r; END IF;
 IF (SELECT residual_debt FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p)<>17396 THEN RAISE EXCEPTION 'Residual debt mismatch'; END IF;
 r:=private.tennis_recovery_worker_v1(500);
 IF r->>'status'<>'processed' OR (r->>'bankruptcies')::integer<>0 THEN RAISE EXCEPTION 'Worker retry failed: %',r; END IF;
 RAISE NOTICE 'PASS: integrated worker, pilot fallback, third-loan default, $500 rent and retry';
END $test$;
ROLLBACK;
