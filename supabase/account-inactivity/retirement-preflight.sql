-- Review only: no writes, no email changes, no deletion.
BEGIN READ ONLY;
WITH candidates AS (
 SELECT a.user_id,a.inactivity_days FROM private.tennis_account_inactivity_v1 a
 JOIN auth.users u ON u.id=a.user_id
 WHERE NOT a.auto_manager_protected AND a.inactivity_days>=60 AND NOT u.is_anonymous
), checks AS (
 SELECT c.*,
 EXISTS(SELECT 1 FROM public.billing_transactions b WHERE b.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.tennis_stripe_subscription_history s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.commerce_checkout_intents s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.coin_ledger s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.premium_memberships s WHERE s.user_id=c.user_id AND (s.plan_code IS DISTINCT FROM 'free' OR s.stripe_subscription_id IS NOT NULL OR s.stripe_customer_id IS NOT NULL)) AS financial_review,
 EXISTS(SELECT 1 FROM public.app_admins s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM storage.objects s WHERE s.owner_id=c.user_id::text OR s.owner=c.user_id) AS identity_review,
 EXISTS(SELECT 1 FROM public.players p JOIN public.tournament_matches m ON p.id IN(m.player1_id,m.player2_id) WHERE p.owner_user_id=c.user_id AND m.status IN('scheduled','in_progress'))
 OR EXISTS(SELECT 1 FROM public.players p JOIN public.tournament_doubles_teams t ON p.id IN(t.player1_id,t.player2_id) JOIN public.tournament_doubles_matches m ON t.id IN(m.team1_id,m.team2_id) WHERE p.owner_user_id=c.user_id AND m.status IN('scheduled','in_progress'))
 OR EXISTS(SELECT 1 FROM public.players p JOIN public.tournament_entries e ON e.player_id=p.id WHERE p.owner_user_id=c.user_id AND e.entry_status='active')
 OR EXISTS(SELECT 1 FROM public.tournament_applications e WHERE e.owner_user_id=c.user_id AND e.status IN('applied','accepted_main_draw','accepted_qualification')) AS competition_review,
 EXISTS(SELECT 1 FROM public.national_association_contributions s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.national_captain_terms s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.national_captain_candidates s WHERE s.user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.national_captain_votes s WHERE s.voter_user_id=c.user_id)
 OR EXISTS(SELECT 1 FROM public.players p JOIN public.tennis_clubs s ON s.owner_player_id=p.id WHERE p.owner_user_id=c.user_id) AS governance_review
 FROM candidates c
)
SELECT *, CASE WHEN financial_review OR identity_review OR competition_review OR governance_review THEN 'blocked' ELSE 'requires_full_dependency_review' END AS disposition FROM checks;
ROLLBACK;
-- Passing this preflight is NOT authorization to delete. Full FK and non-FK
-- dependency audit, retention design, session revocation and isolated tests
-- remain mandatory. Never invoke the anonymous guest erasure function for
-- registered users. No scheduler is installed by this script.
