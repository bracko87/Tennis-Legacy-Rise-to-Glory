-- Review only. Dry run by default; no identity deletion.
BEGIN;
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
ROLLBACK;
