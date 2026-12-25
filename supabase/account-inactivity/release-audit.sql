-- Read-only release audit. No deletion, scheduling or email changes.
SELECT count(*) FILTER (WHERE auto_manager_protected) AS protected_auto_managers,
 count(*) FILTER (WHERE NOT auto_manager_protected AND inactivity_days>=60) AS eligible_for_review,
 count(*) FILTER (WHERE NOT auto_manager_protected AND inactivity_days>=45) AS approaching
FROM private.tennis_account_inactivity_v1;

SELECT i.user_id,i.inactivity_days,
 EXISTS(SELECT 1 FROM public.referrals r WHERE r.referrer_user_id=i.user_id OR r.referred_user_id=i.user_id) AS referral_dependency,
 EXISTS(SELECT 1 FROM public.national_association_contributions r WHERE r.user_id=i.user_id) AS contribution_dependency,
 EXISTS(SELECT 1 FROM public.national_captain_terms r WHERE r.user_id=i.user_id) AS captain_dependency,
 EXISTS(SELECT 1 FROM public.national_captain_candidates r WHERE r.user_id=i.user_id) AS candidate_dependency,
 EXISTS(SELECT 1 FROM public.national_captain_votes r WHERE r.voter_user_id=i.user_id) AS vote_dependency
FROM private.tennis_account_inactivity_v1 i
WHERE NOT i.auto_manager_protected AND i.inactivity_days>=60;
