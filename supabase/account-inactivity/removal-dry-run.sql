-- Read-only preflight; no account deletion or email changes.
BEGIN READ ONLY;
SELECT count(*) FILTER (WHERE auto_manager_protected) AS protected_accounts,
       count(*) FILTER (WHERE NOT auto_manager_protected AND inactivity_days >= 60) AS removal_candidates
FROM private.tennis_account_inactivity_v1;
SELECT user_id, last_activity_at, inactivity_days
FROM private.tennis_account_inactivity_v1
WHERE NOT auto_manager_protected AND inactivity_days >= 60
ORDER BY inactivity_days DESC, user_id;
-- Hard deletion is intentionally disabled: auth.users cascades into players,
-- billing_transactions and tennis_stripe_subscription_history, and national
-- association history has restrictive foreign keys. Resolve retention and
-- test on an isolated database before enabling any destructive worker.
ROLLBACK;
