# First registered account retirement

Monitoring only is live. Do not execute account deletion or activate the API hook from this runbook.

1. Inspect private.tennis_account_inactivity_v1 for nonprotected accounts at 60 days or more. If none, stop.
2. For each candidate, review current presence, enabled Auto Manager status, payment and coin history, active trials, storage, competitions, referrals, governance, and account-owned references using retirement-preflight.sql and dependency-policy-review.sql. Treat unknown references as blockers, not permission to delete.
3. Review text/JSON identifiers and player-owned operational rows; preserve historical results. Confirm account is still eligible immediately before any proposed retirement.
4. Validate actual authenticated API behavior, including stale tokens and concurrent presence, before any production execution. Local advisory-lock tests alone are insufficient.
5. Prepare a narrowly scoped release excluding email changes; obtain separate explicit approval for production execution. Current execution function is local-only and must not be bypassed.
6. After approved retirement, verify login removal, historical results, association history, and unrelated accounts. Stop on any unexpected result. Do not enable automatic scheduling until first-account validation is complete.

No Docker or additional paid infrastructure required for the review. No eligible account existed at the last audit (34 registered, 11 protected, 0 eligible).
