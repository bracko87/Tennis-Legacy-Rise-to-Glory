# Registered account inactivity — release status
2026-12-25

Production: monitoring only, cron job 97, 15 3 * * * UTC, private.tennis_inactivity_daily_audit_v1. Initial audit: 11 protected, 0 approaching, 0 eligible. First scheduled execution not yet verified.
Existing national association lifecycle has the enabled Auto Manager exclusion; existing inactivity view and email queue were installed earlier. No new email dispatcher or schedule is authorized. Do not merge the email dispatcher or its review SQL.
Five synthetic local suites passed, including updated referral guard. Production rollback integration passed with zero eligible accounts; not evidence of actual production retirement.
Retirement execution remains local-only. Outstanding: live API authentication integration, non-FK references, concurrency, historical and financial dependency policy, actual production retirement approval. Unknown dependencies must fail closed.
Do not merge the entire review branch or enable deletion. Prepare a narrowly scoped release containing only verified monitoring and approved lifecycle changes.
