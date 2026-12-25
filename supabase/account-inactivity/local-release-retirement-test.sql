-- Run only against the dedicated local test database.
\set ON_ERROR_STOP on
DO $$ BEGIN IF current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Wrong database'; END IF; END $$;
BEGIN;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE SCHEMA IF NOT EXISTS private;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS 'SELECT NULL::uuid';
CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean);
CREATE TABLE private.fixture_inactivity(user_id uuid,auto_manager_protected boolean,inactivity_days integer);
CREATE VIEW private.tennis_account_inactivity_v1 AS SELECT * FROM private.fixture_inactivity;
CREATE TABLE private.tennis_four_auto_accounts_v1(owner_user_id uuid,enabled boolean);
CREATE TABLE public.players(id uuid PRIMARY KEY,owner_user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,player_type text,registered_retired_at timestamptz,first_name text,last_name text,image_path text,home_city text,moderation_status text);
CREATE TABLE public.app_admins(user_id uuid);
CREATE TABLE public.billing_transactions(user_id uuid);
CREATE TABLE public.tennis_stripe_subscription_history(user_id uuid);
CREATE TABLE public.commerce_checkout_intents(user_id uuid);
CREATE TABLE public.coin_ledger(user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,entry_type text,amount integer);
CREATE TABLE public.premium_memberships(user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,plan_code text,stripe_customer_id text,stripe_subscription_id text);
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
CREATE TABLE public.referrals(referrer_user_id uuid,referred_user_id uuid);
CREATE SCHEMA storage;
CREATE TABLE storage.objects(owner uuid,owner_id text);
CREATE TABLE public.profiles(id uuid REFERENCES auth.users(id) ON DELETE CASCADE);
CREATE TABLE public.user_wallets(user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,coins_balance bigint);
CREATE TABLE public.tennis_premium_trials_v1(user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,expires_at timestamptz,reserved_for_launch boolean);
CREATE TABLE public.fixture_results(player_id uuid REFERENCES public.players(id) ON DELETE RESTRICT);
CREATE TABLE public.fixture_unmanaged(account uuid);
CREATE TABLE public.fixture_blocker(user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT);
CREATE TABLE public.site_analytics_daily_sessions(user_id uuid,pageview_count integer);
CREATE TABLE public.site_analytics_daily_visitors(user_id uuid,pageview_count integer);
CREATE TABLE public.player_doubles_match_tactics(owner_user_id uuid);
CREATE TABLE public.player_tournament_match_tactics(owner_user_id uuid);
CREATE TABLE public.player_tournament_preparation_plans(owner_user_id uuid);
CREATE TABLE private.tennis_inactivity_email_queue_v1(user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE);
CREATE TABLE public.national_association_memberships(user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL);
CREATE TABLE public.national_associations(activation_started_by_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL);
CREATE TABLE public.national_team_lineups(submitted_by_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL);
CREATE OR REPLACE FUNCTION private.find_unmanaged_account_reference_v2(p_user uuid,p_preview boolean)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE r record; hit boolean;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Private server context required'; END IF;
 FOR r IN SELECT n.nspname AS ns,c.relname AS tbl,a.attname AS col
 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','private','control_center_private','tennis_vote_private')
 AND NOT (n.nspname='private' AND c.relname='fixture_inactivity') AND c.relkind IN ('r','p') AND a.attnum>0 AND NOT a.attisdropped AND a.atttypid='uuid'::regtype
 AND NOT EXISTS(SELECT 1 FROM pg_constraint k WHERE k.conrelid=c.oid AND k.contype='f' AND a.attnum=ANY(k.conkey))
 AND NOT (p_preview IS TRUE AND n.nspname='public' AND ((c.relname IN ('site_analytics_daily_sessions','site_analytics_daily_visitors') AND a.attname='user_id') OR (c.relname IN ('player_doubles_match_tactics','player_tournament_match_tactics','player_tournament_preparation_plans') AND a.attname='owner_user_id')))
 ORDER BY 1,2,3
 LOOP
 EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I WHERE %I=$1)',r.ns,r.tbl,r.col) INTO hit USING p_user;
 IF hit THEN RETURN format('unmanaged_reference:%s.%s.%s',r.ns,r.tbl,r.col); END IF;
 END LOOP;
 RETURN NULL;
END;
$$;
CREATE OR REPLACE FUNCTION private.detach_retired_account_analytics_v1(p_user uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL OR current_database() <> 'tennis_inactivity_test' THEN
   RAISE EXCEPTION 'Local private execution only';
 END IF;
 IF p_user IS NULL THEN RAISE EXCEPTION 'Account required'; END IF;
 UPDATE public.site_analytics_daily_sessions SET user_id=NULL WHERE user_id=p_user;
 UPDATE public.site_analytics_daily_visitors SET user_id=NULL WHERE user_id=p_user;
END;
$$;
CREATE OR REPLACE FUNCTION private.cleanup_retired_account_tactics_v1(p_user uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE gate text;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL OR current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Local private execution only'; END IF;
 IF p_user IS NULL THEN RAISE EXCEPTION 'Account required'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis-retirement:' || p_user::text,0)) THEN RAISE EXCEPTION 'Account busy'; END IF;
 gate := private.retire_inactive_registered_v1(p_user,false);
 IF gate IS DISTINCT FROM 'retirement_candidate_requires_dependency_review' THEN RAISE EXCEPTION 'Account not eligible: %',gate; END IF;
 DELETE FROM public.player_doubles_match_tactics WHERE owner_user_id=p_user;
 DELETE FROM public.player_tournament_match_tactics WHERE owner_user_id=p_user;
 DELETE FROM public.player_tournament_preparation_plans WHERE owner_user_id=p_user;
END;
$$;
CREATE OR REPLACE FUNCTION private.execute_registered_retirement_v1(p_user uuid,p_apply boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $$
DECLARE p uuid; gate text; dep record; hit boolean;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Private server context required'; END IF;
 IF p_user IS NULL THEN RAISE EXCEPTION 'Account required'; END IF;
 IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('tennis-retirement:' || p_user::text,0)) THEN RETURN 'account_busy'; END IF;
 gate := private.retire_inactive_registered_v1(p_user,false);
 IF gate <> 'retirement_candidate_requires_dependency_review' THEN RETURN gate; END IF;
 IF EXISTS(SELECT 1 FROM public.referrals WHERE referrer_user_id=p_user OR referred_user_id=p_user) THEN RETURN 'protected_referral'; END IF;
 IF EXISTS(SELECT 1 FROM storage.objects WHERE owner=p_user OR owner_id=p_user::text) THEN RETURN 'protected_storage'; END IF;
 IF EXISTS(SELECT 1 FROM public.tennis_premium_trials_v1 WHERE user_id=p_user AND (expires_at IS NULL OR expires_at>clock_timestamp() OR reserved_for_launch IS TRUE)) THEN RETURN 'protected_trial'; END IF;
 IF EXISTS(SELECT 1 FROM public.user_wallets WHERE user_id=p_user AND ((coins_balance IS NULL OR coins_balance < 0 OR coins_balance IS DISTINCT FROM (SELECT coalesce(sum(amount),0) FROM public.coin_ledger WHERE user_id=p_user)))) THEN RETURN 'wallet_balance_review'; END IF;
 SELECT id INTO p FROM public.players WHERE owner_user_id=p_user FOR UPDATE;
 -- Permit only explicitly reviewed preference and presence cascades.
 FOR dep IN SELECT n.nspname AS ns,r.relname AS tbl,a.attname AS col,c.confdeltype AS action
 FROM pg_constraint c JOIN pg_class r ON r.oid=c.conrelid
 JOIN pg_namespace n ON n.oid=r.relnamespace
 JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum=c.conkey[1]
 WHERE c.contype='f' AND c.confrelid='auth.users'::regclass
 AND n.nspname <> 'auth' AND NOT (n.nspname='public' AND r.relname='players' AND a.attname='owner_user_id')
 LOOP
 EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I WHERE %I=$1)',dep.ns,dep.tbl,dep.col) INTO hit USING p_user;
 IF hit AND NOT (
   (dep.ns='private' AND dep.tbl='tennis_inactivity_email_queue_v1' AND dep.col='user_id' AND dep.action='c') OR
   (dep.ns='public' AND dep.action='n' AND ((dep.tbl='national_association_memberships' AND dep.col='user_id') OR (dep.tbl='national_associations' AND dep.col='activation_started_by_user_id') OR (dep.tbl='national_team_lineups' AND dep.col='submitted_by_user_id'))) OR
   (dep.ns='public' AND dep.tbl='profiles' AND dep.col='id' AND dep.action='c') OR (dep.ns='public' AND dep.tbl='official_inbox_messages' AND dep.col='recipient_user_id' AND dep.action='c') OR (dep.col='user_id' AND (
     (dep.ns='public' AND dep.tbl IN ('coin_ledger','user_wallets','premium_memberships','tennis_premium_trials_v1','referral_codes','referral_activity_days','referral_user_devices','studio_campaign_impressions','notification_preferences','user_interface_preferences_v1','user_language_preferences','user_notifications','tl_forum_notification_preferences','tl_forum_thread_reads','tl_forum_topic_views','tl_blog_reads'))
     OR (dep.ns='control_center_private' AND dep.tbl='tennis_active_player_presence_v1')
   ) AND dep.action='c')
 ) THEN RETURN format('dependency_review:%s.%s.%s',dep.ns,dep.tbl,dep.col); END IF;
 END LOOP;
 IF p_apply IS NULL THEN RAISE EXCEPTION 'Explicit execution mode required'; END IF;
 IF p_apply THEN
 IF current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Local execution only'; END IF;
 PERFORM private.detach_retired_account_analytics_v1(p_user);
 PERFORM private.cleanup_retired_account_tactics_v1(p_user);
 END IF;
 gate := private.find_unmanaged_account_reference_v2(p_user,NOT p_apply);
 IF gate IS NOT NULL THEN
 IF p_apply THEN RAISE EXCEPTION 'Retirement blocked after cleanup: %',gate; END IF;
 RETURN gate;
 END IF;
 IF NOT p_apply THEN RETURN 'candidate_with_approved_cascades'; END IF;
 -- Explicitly disabled until non-FK references, session revocation,
 -- concurrency, storage and historical preservation are validated.
 IF current_database() <> 'tennis_inactivity_test' THEN RAISE EXCEPTION 'Local execution only'; END IF;
 IF p IS NOT NULL THEN
 UPDATE public.players SET owner_user_id=NULL,registered_retired_at=clock_timestamp(),first_name='Retired',last_name='Player',image_path=NULL,home_city=NULL,moderation_status='rejected' WHERE id=p AND owner_user_id=p_user;
 IF NOT FOUND THEN RAISE EXCEPTION 'Player ownership changed'; END IF;
 END IF;
 DELETE FROM auth.users WHERE id=p_user AND is_anonymous IS FALSE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Account changed'; END IF;
 RETURN 'retired';
END;
$$;
DO $$
DECLARE u uuid := '00000000-0000-0000-0000-000000000001'; p uuid := '00000000-0000-0000-0000-000000000002';
BEGIN
 INSERT INTO auth.users VALUES(u,false);
 INSERT INTO public.players(id,owner_user_id,player_type) VALUES(p,u,'human');
 INSERT INTO private.tennis_account_inactivity_v1 VALUES(u,false,60);
 INSERT INTO public.profiles VALUES(u);
 INSERT INTO public.user_wallets VALUES(u,100);
 INSERT INTO public.coin_ledger VALUES(u,'signup_reward',100);
 INSERT INTO public.premium_memberships VALUES(u,'free',NULL,NULL);
 INSERT INTO public.tennis_premium_trials_v1 VALUES(u,now()+interval '1 day',false);
 INSERT INTO public.fixture_results VALUES(p);
 INSERT INTO private.tennis_inactivity_email_queue_v1 VALUES(u);
 INSERT INTO public.national_association_memberships VALUES(u);
 INSERT INTO public.national_associations VALUES(u);
 INSERT INTO public.national_team_lineups VALUES(u);
 INSERT INTO public.referrals VALUES(u,p);
 IF private.execute_registered_retirement_v1(u,true) <> 'protected_referral' THEN RAISE EXCEPTION 'Referral guard failed'; END IF;
 DELETE FROM public.referrals;
 INSERT INTO storage.objects VALUES(NULL,u::text);
 IF private.execute_registered_retirement_v1(u,true) <> 'protected_storage' THEN RAISE EXCEPTION 'Storage guard failed'; END IF;
 DELETE FROM storage.objects;
 IF private.execute_registered_retirement_v1(u,true) <> 'protected_trial' THEN RAISE EXCEPTION 'Trial guard failed'; END IF;
 UPDATE public.tennis_premium_trials_v1 SET expires_at=now()-interval '1 day';
 UPDATE public.user_wallets SET coins_balance=101;
 IF private.execute_registered_retirement_v1(u,true) <> 'wallet_balance_review' THEN RAISE EXCEPTION 'Wallet guard failed'; END IF;
 UPDATE public.user_wallets SET coins_balance=100;
 INSERT INTO public.fixture_blocker VALUES(u);
 IF private.execute_registered_retirement_v1(u,true) NOT LIKE 'dependency_review:%' THEN RAISE EXCEPTION 'Dependency guard failed'; END IF;
 DELETE FROM public.fixture_blocker;
 INSERT INTO public.site_analytics_daily_sessions VALUES(u,7);
 INSERT INTO public.site_analytics_daily_visitors VALUES(u,9);
 INSERT INTO public.player_doubles_match_tactics VALUES(u);
 INSERT INTO public.player_tournament_match_tactics VALUES(u);
 INSERT INTO public.player_tournament_preparation_plans VALUES(u);
 INSERT INTO public.fixture_unmanaged VALUES(u);
 BEGIN
 PERFORM private.execute_registered_retirement_v1(u,true);
 RAISE EXCEPTION 'Expected retirement block' USING ERRCODE='XX000';
 EXCEPTION WHEN raise_exception THEN
 IF SQLERRM NOT LIKE 'Retirement blocked after cleanup:%' THEN RAISE; END IF;
 END;
 IF NOT EXISTS(SELECT 1 FROM public.site_analytics_daily_sessions WHERE user_id=u AND pageview_count=7) OR NOT EXISTS(SELECT 1 FROM public.site_analytics_daily_visitors WHERE user_id=u AND pageview_count=9) OR NOT EXISTS(SELECT 1 FROM public.player_doubles_match_tactics WHERE owner_user_id=u) OR NOT EXISTS(SELECT 1 FROM public.player_tournament_match_tactics WHERE owner_user_id=u) OR NOT EXISTS(SELECT 1 FROM public.player_tournament_preparation_plans WHERE owner_user_id=u) THEN RAISE EXCEPTION 'Cleanup rollback failed'; END IF;
 DELETE FROM public.fixture_unmanaged;
 IF private.execute_registered_retirement_v1(u,false) <> 'candidate_with_approved_cascades' THEN RAISE EXCEPTION 'Dry run failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auth.users WHERE id=u) THEN RAISE EXCEPTION 'Dry run deleted user'; END IF;
 IF private.execute_registered_retirement_v1(u,true) <> 'retired' THEN RAISE EXCEPTION 'Retirement failed'; END IF;
 IF EXISTS(SELECT 1 FROM auth.users WHERE id=u) OR EXISTS(SELECT 1 FROM public.user_wallets WHERE user_id=u) OR NOT EXISTS(SELECT 1 FROM public.players WHERE id=p AND owner_user_id IS NULL AND registered_retired_at IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM public.fixture_results WHERE player_id=p) THEN RAISE EXCEPTION 'Retirement postconditions failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.site_analytics_daily_sessions WHERE user_id IS NULL AND pageview_count=7) OR NOT EXISTS(SELECT 1 FROM public.site_analytics_daily_visitors WHERE user_id IS NULL AND pageview_count=9) OR EXISTS(SELECT 1 FROM public.player_doubles_match_tactics WHERE owner_user_id=u) OR EXISTS(SELECT 1 FROM public.player_tournament_match_tactics WHERE owner_user_id=u) OR EXISTS(SELECT 1 FROM public.player_tournament_preparation_plans WHERE owner_user_id=u) THEN RAISE EXCEPTION 'Cleanup postconditions failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.national_association_memberships WHERE user_id IS NULL) OR NOT EXISTS(SELECT 1 FROM public.national_associations WHERE activation_started_by_user_id IS NULL) OR NOT EXISTS(SELECT 1 FROM public.national_team_lineups WHERE submitted_by_user_id IS NULL) THEN RAISE EXCEPTION 'Association history preservation failed'; END IF;
 IF EXISTS(SELECT 1 FROM private.tennis_inactivity_email_queue_v1 WHERE user_id=u) THEN RAISE EXCEPTION 'Queue cascade failed'; END IF;
 INSERT INTO auth.users VALUES(u,false);
 UPDATE private.tennis_account_inactivity_v1 SET inactivity_days=60 WHERE user_id=u;
 IF private.execute_registered_retirement_v1(u,true) <> 'retired' THEN RAISE EXCEPTION 'No-career retirement failed'; END IF;
 IF EXISTS(SELECT 1 FROM auth.users WHERE id=u) THEN RAISE EXCEPTION 'No-career user remains'; END IF;
END $$;
SELECT 'PASS: retirement, association history and existing queue cascade' AS result;
ROLLBACK;
