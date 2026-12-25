-- Read-only inventory of eligible accounts; no changes to association lifecycle.
SELECT i.user_id,i.inactivity_days,
 EXISTS(SELECT 1 FROM public.national_association_memberships x WHERE x.user_id=i.user_id) AS membership_history,
 EXISTS(SELECT 1 FROM public.national_associations x WHERE x.activation_started_by_user_id=i.user_id) AS activation_history,
 EXISTS(SELECT 1 FROM public.national_association_contributions x WHERE x.user_id=i.user_id) AS contribution_history,
 EXISTS(SELECT 1 FROM public.national_captain_terms x WHERE x.user_id=i.user_id) AS captain_history,
 EXISTS(SELECT 1 FROM public.national_captain_candidates x WHERE x.user_id=i.user_id) AS candidate_history,
 EXISTS(SELECT 1 FROM public.national_captain_votes x WHERE x.voter_user_id=i.user_id) AS vote_history
FROM private.tennis_account_inactivity_v1 i
WHERE NOT i.auto_manager_protected AND i.inactivity_days>=60;
