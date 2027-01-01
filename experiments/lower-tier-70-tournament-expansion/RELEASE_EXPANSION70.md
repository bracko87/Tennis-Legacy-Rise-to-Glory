# Expansion 70 — manual release candidate (2027-01-01)

Status: prepared for operator approval; **not deployed**. This directory is deliberately outside automatic migrations. All 70 approved artwork files are already bundled in main; no Supabase Storage upload is required. The database release creates relative logo URLs and activates the series in the same transaction as the calendar and season compatibility changes.

## Contents
- release_expansion70.sql: standalone manual SQL. The last statement is deliberately ROLLBACK; an explicitly approved deployment copy must end in COMMIT instead. Do not run even the rehearsal against production before approval, since it temporarily takes write locks.
- review_expansion70_core.sql and review_season_compatibility.sql: original test-only sources and exact old function bodies.
- test-release.cjs: release wrapper regression (disposable native PostgreSQL only; needs node-postgres, a fresh local server on 127.0.0.1:55493, no shared DB). The original test_combined.sql remains the recurrence and season-gating regression.

## Read-only production evidence
2027-01-01: 597 series and S1 editions, 613 S1 slots, 1194 S1 world competitions; zero expansion series and zero S2 editions. Game time 5,416,955 seconds, speed 2x. All five normalized production function fingerprints matched the originals in the release SQL. Production table columns on editions, slots and world competitions match the reviewed insert fields. No production writes.

## Changes and safeguards
The release transaction accepts either an absent S2 baseline or an already complete one; rejects a partial baseline. An absent baseline is created from exactly the existing S1 series, slots and ATP/WTA worlds with new IDs and scheduled status, not from career records. The original calendar verifier must pass before any expansion insertion. This baseline creation is an explicit part of the proposed release and never executes the season transition, moves game time, copies player results, or opens maintenance.
All 70 series, 105 expansion editions (35 S1, 70 S2), 105 slots, 210 world competitions, 70 prize pools, and 560 payout records are installed together with five exact-definition-guarded compatibility changes and active flags. The modified calendar verifier must pass before commit. No new cron jobs. Fail-fast locks, timeouts, early-season cutoff (before 120 game days), no duplicate/partial release, and strict parity. Subsequent expansion preparation is repeat-safe.
Expected totals: 667 series; S1 632 editions/648 slots/1264 worlds; S2 667 editions/683 slots/1334 worlds. Existing 597 series remain unchanged. The S2 baseline adds 597 editions, 613 slots and 1194 world competitions if absent.
The release intentionally keeps activation atomic: is_active=false alone does not shield scheduled competitions from every lifecycle worker.
 
## Private evidence
Native PostgreSQL 17.12 reduced fixture, 2027-01-01:
- PASS existing S2 baseline, default rollback restored data.
- PASS missing S2 baseline, default rollback restored data.
- PASS changed original function rejected with no changes.
- PASS late game-clock window rejected with no changes.
- PASS local commit: 667 series, 667 S2 editions, 70 active expansion series, calendar parity and zero additional recurrence inserts.
- PASS repeat release rejected without changes.
The reduced fixture uses stubs for unrelated career routines and disables function-body validation for those dependencies, as the original test does. It is not a full production clone or certification of player registration, draw generation, prize settlement, finance, recovery, or the real season runner. The existing private combined regression independently covers recurrence and maintenance gating; the full career runner remains a separate release requirement for the actual season transition.

## Operator deployment gate
1. Explicit owner approval for both expansion and missing S2 calendar preparation. Confirm frontend deployment will include all bundled artwork.
2. Before running SQL, confirm current live counts, five function definitions, category/settings, registration lead times, worker health, and a quiet window. Take/verify a recoverable database backup with a documented restore procedure. No new infrastructure or paid branch required.
3. Review the backup/recovery plan and release SQL. Only after approval run a transaction in the intended project as postgres, with stop-on-error. The default ROLLBACK copy is a rehearsal; a separately approved deployment copy replaces only the final ROLLBACK with COMMIT. Never automatically apply from migrations or run piecemeal. On any failure explicitly roll back; do not retry during an active worker window.
4. Verify exact totals, logo requests, player-facing ATP/WTA calendar, application/draw eligibility, prize templates, no new job errors and no changes to game clock/maintenance. Observe first opening of each category. Netlify deployment remains an owner-controlled action.
5. Precommit failure: rollback the transaction (including S2 baseline creation and function replacements). Postcommit: do not blindly delete series/editions or toggle flags; linked career data and scheduled processors may already exist. Stop further release work, inspect all new references/worker activity, and obtain explicit approval for a verified targeted forward fix or backup recovery. The five original definitions are preserved in review_season_compatibility.sql. A full restore is a last resort and may affect intervening player progress. No postcommit destructive rollback is authorized by this package.

No production deployment has been requested or performed by this preparation. 
