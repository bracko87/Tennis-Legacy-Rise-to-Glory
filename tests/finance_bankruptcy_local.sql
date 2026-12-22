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
CREATE FUNCTION private.tennis_recovery_post_v1(p uuid,a bigint,c text,k text,d integer,m jsonb) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE t uuid;
BEGIN
 INSERT INTO public.test_recovery_ledger(player_id,k,amount) VALUES(p,k,a) ON CONFLICT DO NOTHING RETURNING id INTO t;
 IF FOUND THEN UPDATE public.player_career_finance_accounts SET balance=balance+a WHERE player_id=p; ELSE SELECT id INTO t FROM public.test_recovery_ledger WHERE player_id=p AND test_recovery_ledger.k=tennis_recovery_post_v1.k; END IF;
 RETURN jsonb_build_object('status','posted','transaction_id',t);
END $f$;
CREATE FUNCTION private.tennis_recovery_notify_v1(uuid,text,text,jsonb) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN RETURN; END $f$;
\ir finance_bankruptcy_candidate.sql
DO $test$
DECLARE p uuid:='00000000-0000-0000-0000-000000000001'; a uuid:='00000000-0000-0000-0000-000000000002'; r jsonb;
BEGIN
 INSERT INTO public.player_career_finance_accounts VALUES(p,4);
 INSERT INTO private.tennis_financial_recovery_state_v1 VALUES(p,NULL,NULL,0,0,now());
 INSERT INTO private.tennis_emergency_loans_v1 SELECT p,n,'active',10*n,0,NULL,10000,2500 FROM generate_series(1,3) n;
 INSERT INTO public.private_life_asset_catalog VALUES('home','apartment');
 INSERT INTO public.private_life_player_assets VALUES(a,p,'home',NULL,false,NULL,NULL);
 INSERT INTO public.player_lifestyle_state VALUES(p,a,NULL,NULL,NULL,now());
 r:=private.tennis_recovery_bankruptcy_v1(p,36,100);
 IF r->>'status'<>'not_eligible' THEN RAISE EXCEPTION 'Premature bankruptcy'; END IF;
 r:=private.tennis_recovery_bankruptcy_v1(p,37,100);
 IF r->>'status'<>'bankrupt' OR (r->>'residual_debt')::bigint<>17496 THEN RAISE EXCEPTION 'Incorrect liquidation: %',r; END IF;
 IF (SELECT balance FROM public.player_career_finance_accounts WHERE player_id=p)<>0 OR EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p AND status='active') OR NOT EXISTS(SELECT 1 FROM public.private_life_player_assets WHERE id=a AND sold_absolute_day=37 AND sold_price=20000) OR NOT EXISTS(SELECT 1 FROM public.player_lifestyle_state WHERE player_id=p AND active_residence_asset_id IS NULL) OR NOT EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p AND renting_since_day=37) THEN RAISE EXCEPTION 'Incorrect bankruptcy state'; END IF;
 r:=private.tennis_recovery_bankruptcy_v1(p,37,100);
 IF r->>'status'<>'already_bankrupt' THEN RAISE EXCEPTION 'Retry failed'; END IF;
 RAISE NOTICE 'PASS: third loan default, property sale, debt settlement, rental transition and retry';
END $test$;
ROLLBACK;
