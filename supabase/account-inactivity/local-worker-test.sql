-- Run only against the dedicated local test database.
\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Wrong database'; END IF; END $$;
BEGIN;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE SCHEMA IF NOT EXISTS private;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS 'SELECT NULL::uuid';
CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean);
CREATE TABLE private.tennis_account_inactivity_v1(user_id uuid,auto_manager_protected boolean,inactivity_days integer);
CREATE TABLE private.tennis_four_auto_accounts_v1(owner_user_id uuid,enabled boolean);
CREATE TABLE public.players(id uuid PRIMARY KEY,owner_user_id uuid,player_type text);
CREATE TABLE public.app_admins(user_id uuid);
CREATE TABLE public.billing_transactions(user_id uuid);
CREATE TABLE public.tennis_stripe_subscription_history(user_id uuid);
CREATE TABLE public.commerce_checkout_intents(user_id uuid);
CREATE TABLE public.coin_ledger(user_id uuid,entry_type text);
CREATE TABLE public.premium_memberships(user_id uuid,plan_code text,stripe_customer_id text,stripe_subscription_id text);
CREATE TABLE public.tournament_matches(player1_id uuid,player2_id uuid,status text);
CREATE TABLE public.tournament_doubles_teams(id uuid,player1_id uuid,player2_id uuid,status text);
CREATE TABLE public.tournament_doubles_matches(team1_id uuid,team2_id uuid,status text);
CREATE TABLE public.tournament_entries(player_id uuid,entry_status text);
CREATE TABLE public.tournament_applications(player_id uuid,status text);
CREATE TABLE public.tennis_clubs(owner_player_id uuid);
CREATE TABLE public.national_captain_terms(player_id uuid,user_id uuid);
CREATE TABLE public.national_captain_candidates(player_id uuid,user_id uuid);
CREATE TABLE public.national_association_contributions(user_id uuid);
CREATE TABLE public.national_captain_votes(voter_user_id uuid);
-- Load the exact worker body, excluding its review transaction and role grants.
\ir local-worker-body.sql
DO $$
DECLARE u uuid := '00000000-0000-0000-0000-000000000001'; p uuid := '00000000-0000-0000-0000-000000000002'; actual text;
BEGIN
 INSERT INTO auth.users VALUES(u,false);
 INSERT INTO public.players VALUES(p,u,'human');
 INSERT INTO private.tennis_account_inactivity_v1 VALUES(u,false,59);
 IF private.retire_inactive_registered_v1(u) <> 'not_eligible' THEN RAISE EXCEPTION '59 day gate failed'; END IF;
 UPDATE private.tennis_account_inactivity_v1 SET inactivity_days=60;
 INSERT INTO private.tennis_four_auto_accounts_v1 VALUES(u,true);
 IF private.retire_inactive_registered_v1(u) <> 'not_eligible' THEN RAISE EXCEPTION 'Auto Manager gate failed'; END IF;
 DELETE FROM private.tennis_four_auto_accounts_v1;
 INSERT INTO public.billing_transactions VALUES(u);
 IF private.retire_inactive_registered_v1(u) <> 'protected_financial_or_admin' THEN RAISE EXCEPTION 'Financial gate failed'; END IF;
 DELETE FROM public.billing_transactions;
 INSERT INTO public.coin_ledger VALUES(u,'signup_reward'),(u,'promo'),(u,'birthday_reward'),(u,'spend');
 IF private.retire_inactive_registered_v1(u) <> 'retirement_candidate_requires_dependency_review' THEN RAISE EXCEPTION 'Free coin gate failed'; END IF;
 INSERT INTO public.coin_ledger VALUES(u,'purchase');
 IF private.retire_inactive_registered_v1(u) <> 'protected_financial_or_admin' THEN RAISE EXCEPTION 'Purchase gate failed'; END IF;
 DELETE FROM public.coin_ledger WHERE entry_type='purchase';
 INSERT INTO public.coin_ledger VALUES(u,NULL);
 IF private.retire_inactive_registered_v1(u) <> 'protected_financial_or_admin' THEN RAISE EXCEPTION 'Unknown coin gate failed'; END IF;
 DELETE FROM public.coin_ledger WHERE entry_type IS NULL;
 INSERT INTO public.tournament_matches VALUES(p,NULL,'scheduled');
 IF private.retire_inactive_registered_v1(u) <> 'competition_pending' THEN RAISE EXCEPTION 'Competition gate failed'; END IF;
 DELETE FROM public.tournament_matches;
 IF private.retire_inactive_registered_v1(u) <> 'retirement_candidate_requires_dependency_review' THEN RAISE EXCEPTION 'Eligible gate failed'; END IF;
 BEGIN
 PERFORM private.retire_inactive_registered_v1(u,true);
 RAISE EXCEPTION 'Apply unexpectedly enabled';
 EXCEPTION WHEN raise_exception THEN
 IF SQLERRM <> 'Execution disabled pending dependency cleanup and concurrency tests' THEN RAISE; END IF;
 END;
END $$;
SELECT 'PASS: nine worker eligibility and execution safety cases' AS result;
ROLLBACK;
