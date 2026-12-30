# Private regression evidence and release boundaries — 2026-12-30

Status: review branch only; **no production deployment**. Production inspected using SELECT only. No paid branch, no new hosted database. This package supersedes the older draft creation/recurrence experiments; the earlier scripts are retained as historical evidence.

## Verified privately
Executed combined test using an existing local PGlite 0.6.4 PostgreSQL 19 WASM runtime. No remote database. The test scripts' psql include commands were expanded locally and the database-name guard was adapted in memory from the specified Windows test database to the ephemeral postgres database. No committed SQL guard was removed. Results:
- Original synthetic full-count baseline verifier PASS (597/613/1194 per year).
- 35 Season 1 and 70 Season 2 expansion insertions PASS, 70 prize pools, 560 payout records, no logos, inactive series.
- Original verifier rejects the expanded calendar; patched verifier and actual migration preflight pass it. Preflight execution remains false.
- Season 1 expected 632 editions, 648 slots, 1264 competitions; Season 2 expected 667 editions, 683 slots, 1334 competitions. 52 weeks, 10 categories, zero slot/world/status/match/result mismatches.
- Same-count expansion slot drift, missing WTA world and baseline slot drift rejected; recurrence rejects partial existing edition data instead of silently rewriting it.
- Repeated season preparation adds zero rows.
- Real maintenance tick function body exercised with simulated held clock: creates Season 3 expansion by early December (before normal January entries open); does not open maintenance early; locks at boundary; delays reopening if no verified runner. Season 4 similarly creates 70 editions.
- Expansion counts 35 / 70 / 70 / 70 in seasons 1–4.
- ROLLBACK confirmed: original fixture 3 series, 1 edition, review schema removed.

## Production read-only inspection
PostgreSQL 17.6; 597 series and Season 1 editions, zero expansion series and zero Season 2 editions at the time checked. All v2 proposed locations collision-free by normalized city comparison. Existing source includes exact 12 Week 52 finals and 22 Week 1 recovery competition safeguards. Neither is modified. Release gate, approvals, snapshot, ranking/finance logic, game-clock safety stop and separate resume unchanged. Compatibility patch includes exact original function-body drift guards and is explicitly restricted to the private test database.

## Files
- candidates_v2.json and CALENDAR_REVIEW.md: revised list and limitations.
- review_expansion70_core.sql: manifest, exact calendar verifier, creation and repeat-safe future season preparation.
- review_season_compatibility.sql: five production-definition-based review replacements. Calendar verifier compares source plus exactly the declared 35 Season 2 additions. Existing hardcoded totals adjusted, early December recurrence integrated into existing maintenance tick, no extra cron.
- test_combined.sql: full-count synthetic baseline, actual verifier/preflight/tick and positive/negative tests. The finance tables and early-preparation verifier in this test are stubs, not a full career or recovery simulation.

## Before any separate production approval
1. Run the combined test on the existing local PostgreSQL 17 fixture (same major version as production). The user already has a working fixture, no Docker or clone required:
   ```bat
   cd /d "%USERPROFILE%\Desktop\Tennis-Expansion70-Test"
   set "PGCLIENTENCODING=UTF8"
   git fetch origin review/lower-tier-70-tournament-expansion && git checkout --detach FETCH_HEAD && "C:\Program Files\PostgreSQL\17\bin\psql.exe" -h 127.0.0.1 -p 5432 -U postgres -d tennis_expansion70_test -W -X -v ON_ERROR_STOP=1 -f "experiments\lower-tier-70-tournament-expansion\test_combined.sql"
   ```
2. Review exact live function drift and revalidate current game time, baseline counts, and all 70 city identities before installation. The existing base Season 2 calendar still must be prepared by its own process (the expansion does not generate or replace the 597 legacy editions); the independent full season transition runner and required backup/restore, full career finance and recovery certification remain separate release requirements. The existing runner is only Season 1→2; later full game migrations remain operator-approved, not implemented by this calendar feature.
3. Obtain explicit deployment approval. Prepare a guarded transactional deployment and rollback plan with exact live function fingerprints, approved calendar manifest, and a separately verified activation step. The review scripts intentionally keep tournaments inactive and cannot run against production.
4. Only after approval, verify player-facing scheduling, registration/draw processing, prize distribution, and the next season boundary. Real venue capacity and exact surfaces are not fully independently verified because new tournaments are fictional game locations; see CALENDAR_REVIEW.md.

No production modifications were performed, including the roadmap ticket, which remains open until the approved release/testing phase.

## PostgreSQL 17.12 confirmation — 2026-12-31
The Windows run stopped at the exact function-definition guard after successful expansion insertions. Reproduced the identical failure in private native PostgreSQL 17.12 by preserving Windows CRLF in dollar-quoted function definitions; the generated definition header uses LF. Revised guard normalizes CRLF to LF on both sides only, preserving all other characters and failing closed on genuine changes. The full combined SQL regression passed in private native PostgreSQL 17.12 for LF and CRLF inputs using a dedicated standalone backend (psql includes expanded and dollar quotes encoded as SQL string literals preserving body bytes; no server or production connection). A modified original function body was rejected with the same drift exception. Rollback verified: 3 fixture series, 1 edition, no review schema. The same-major PostgreSQL regression is now independently confirmed; optional Windows psql rerun can verify platform-specific execution. No deployment, no paid branch. Full career runner and release gates stated above remain outstanding.
