# N03-P — full-schema installation rehearsal evidence

Operator terminal output supplied 2026-12-03 confirms the pinned 6c0bc13869e085030e5b29b1ca442f4041fe8262 review bundle (13 SQL blobs) passed isolated PostgreSQL 17 restore and candidate attachment.

- Schema-only archive: 308 tables, 862 routines, 127 triggers, 168 policies; checksum and structural inventory matched, archived ACLs restored.
- Auth scaffold synthetic; local object ownership used. No production records, cron, HTTP or vault extension; isolated network and mounts.
- Authenticated coach grant true; anonymous coach and authenticated private admission grants false.
- Baseline preflight: columns 112/112, functions 15/15, triggers 6/6. Reviewed SQL attachment exit code 0; independent rollback check true. Disposable database removed.

This is operator-reported full-schema DDL acceptance, not runtime acceptance. No match simulated, no candidate retained, no production connection or deployment. N03-Q1 must exercise the actual scheduler and versioned worker using synthetic reference and player records, actual settlement triggers, exact replay, ledger and ranking publication. Synthetic Auth, local ownership and the minimal seed do not constitute production authentication/onboarding or end-to-end national-team acceptance. Keep admission disabled in production.