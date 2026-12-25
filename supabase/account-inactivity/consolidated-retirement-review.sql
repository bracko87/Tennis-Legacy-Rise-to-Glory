-- Consolidated review only; never commit this transaction in production.
BEGIN;
-- Review migration: test on isolated database first.

ALTER TABLE public.players ADD COLUMN IF NOT EXISTS registered_retired_at timestamptz;
ALTER TABLE public.players DROP CONSTRAINT players_owner_by_type_check;
ALTER TABLE public.players ADD CONSTRAINT players_owner_by_type_check CHECK (
 (registered_retired_at IS NULL AND (
  (player_type='human' AND owner_user_id IS NOT NULL AND guest_history_erased_at IS NULL)
  OR (player_type='ai' AND owner_user_id IS NULL AND guest_history_erased_at IS NULL)
  OR (player_type='human' AND owner_user_id IS NULL AND guest_history_erased_at IS NOT NULL AND moderation_status='rejected' AND first_name='Retired' AND last_name='Guest' AND image_path IS NULL AND home_city IS NULL)
 ))
 OR (registered_retired_at IS NOT NULL AND player_type='human' AND owner_user_id IS NULL AND guest_history_erased_at IS NULL AND moderation_status='rejected' AND first_name='Retired' AND last_name='Player' AND image_path IS NULL AND home_city IS NULL)
);
-- No existing player is changed. No deletion function or scheduler installed.
-- Before deployment, audit all player selection paths and UPDATE permissions;
-- ensure detached retired players cannot enter tournaments or be reclaimed.

-- Review only. Dry run by default; no identity deletion.

CREATE OR REPLACE FUNCTION private.retire_inactive_registered_v1(p_user uuid,p_apply boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $$
DECLARE p uuid;
BEGIN
 IF current_user<>'postgres' OR auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Private server context required'; END IF;
 PERFORM 1 FROM auth.users WHERE id=p_user AND is_anonymous IS FALSE FOR UPDATE;
 IF NOT FOUND THEN RETURN 'not_registered'; END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_account_inactivity_v1 WHERE user_id=p_user AND NOT auto_manager_protected AND inactivity_days>=60)
 OR EXISTS(SELECT 1 FROM private.tennis_four_auto_accounts_v1 WHERE owner_user_id=p_user AND enabled)
 THEN RETURN 'not_eligible'; END IF;
 IF EXISTS(SELECT 1 FROM public.app_admins WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.billing_transactions WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.tennis_stripe_subscription_history WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.commerce_checkout_intents WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.coin_ledger WHERE user_id=p_user AND (entry_type IS NULL OR entry_type NOT IN ('signup_reward','promo','birthday_reward','spend')))
 OR EXISTS(SELECT 1 FROM public.premium_memberships WHERE user_id=p_user AND (plan_code IS DISTINCT FROM 'free' OR stripe_customer_id IS NOT NULL OR stripe_subscription_id IS NOT NULL))
 THEN RETURN 'protected_financial_or_admin'; END IF;
 IF (SELECT count(*) FROM public.players WHERE owner_user_id=p_user)>1 THEN RETURN 'multiple_careers'; END IF;
 SELECT id INTO p FROM public.players WHERE owner_user_id=p_user AND player_type='human' FOR UPDATE;
 IF p IS NULL AND EXISTS(SELECT 1 FROM public.players WHERE owner_user_id=p_user) THEN RETURN 'unexpected_career_type'; END IF;
 IF EXISTS(SELECT 1 FROM public.tournament_matches WHERE p IN(player1_id,player2_id) AND status IN('scheduled','in_progress'))
 OR EXISTS(SELECT 1 FROM public.tournament_doubles_matches m JOIN public.tournament_doubles_teams t ON t.id IN(m.team1_id,m.team2_id) WHERE p IN(t.player1_id,t.player2_id) AND m.status IN('scheduled','in_progress'))
 OR EXISTS(SELECT 1 FROM public.tournament_doubles_teams WHERE p IN(player1_id,player2_id) AND status IN('active','confirmed','alternate'))
 OR EXISTS(SELECT 1 FROM public.tournament_entries WHERE player_id=p AND entry_status='active')
 OR EXISTS(SELECT 1 FROM public.tournament_applications WHERE player_id=p AND status IN('applied','accepted_main_draw','accepted_qualification'))
 THEN RETURN 'competition_pending'; END IF;
 IF EXISTS(SELECT 1 FROM public.tennis_clubs WHERE owner_player_id=p)
 OR EXISTS(SELECT 1 FROM public.national_captain_terms WHERE player_id=p OR user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.national_captain_candidates WHERE player_id=p OR user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.national_association_contributions WHERE user_id=p_user)
 OR EXISTS(SELECT 1 FROM public.national_captain_votes WHERE voter_user_id=p_user)
 THEN RETURN 'governance_review'; END IF;
 IF p_apply THEN RAISE EXCEPTION 'Execution disabled pending dependency cleanup and concurrency tests'; END IF;
 RETURN 'retirement_candidate_requires_dependency_review';
END;
$$;
REVOKE ALL ON FUNCTION private.retire_inactive_registered_v1(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;

-- Review only; transaction rolls back.

CREATE OR REPLACE FUNCTION private.guard_registered_retired_entry_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE ids uuid[]; active_entry boolean; p record;
BEGIN
 IF TG_TABLE_NAME='tournament_doubles_teams' THEN
   ids:=ARRAY[NEW.player1_id,NEW.player2_id];
   active_entry:=NEW.status IN ('active','confirmed','alternate');
 ELSIF TG_TABLE_NAME='tournament_applications' THEN
   ids:=ARRAY[NEW.player_id];
   active_entry:=NEW.status IN ('applied','accepted_main_draw','accepted_qualification');
 ELSE
   ids:=ARRAY[NEW.player_id];
   active_entry:=NEW.entry_status='active';
 END IF;
 IF NOT coalesce(active_entry,false) THEN RETURN NEW; END IF;
 FOR p IN SELECT id,registered_retired_at FROM public.players WHERE id=ANY(ids) ORDER BY id FOR SHARE LOOP
   IF p.registered_retired_at IS NOT NULL THEN
     RAISE EXCEPTION 'Retired registered player cannot enter a tournament' USING ERRCODE='23514';
   END IF;
 END LOOP;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.guard_registered_retired_entry_v1() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_registered_retired_application_v1 BEFORE INSERT OR UPDATE OF player_id,status ON public.tournament_applications FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
CREATE TRIGGER guard_registered_retired_entry_v1 BEFORE INSERT OR UPDATE OF player_id,entry_status ON public.tournament_entries FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
CREATE TRIGGER guard_registered_retired_doubles_v1 BEFORE INSERT OR UPDATE OF player1_id,player2_id,status ON public.tournament_doubles_teams FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();

-- Review candidate only. Requires reviewed schema and eligibility worker.
-- No scheduler, no production activation. Transaction rolls back.

CREATE OR REPLACE FUNCTION private.find_unmanaged_account_reference_v2(p_user uuid,p_preview boolean)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE r record; hit boolean;
BEGIN
 IF current_user <> 'postgres' OR auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Private server context required'; END IF;
 FOR r IN SELECT n.nspname AS ns,c.relname AS tbl,a.attname AS col
 FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','private','control_center_private','tennis_vote_private')
 AND c.relkind IN ('r','p') AND a.attnum>0 AND NOT a.attisdropped AND a.atttypid='uuid'::regtype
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
REVOKE ALL ON FUNCTION private.find_unmanaged_account_reference_v2(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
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
REVOKE ALL ON FUNCTION private.detach_retired_account_analytics_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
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
REVOKE ALL ON FUNCTION private.cleanup_retired_account_tactics_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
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
REVOKE ALL ON FUNCTION private.execute_registered_retirement_v1(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;

ROLLBACK;
