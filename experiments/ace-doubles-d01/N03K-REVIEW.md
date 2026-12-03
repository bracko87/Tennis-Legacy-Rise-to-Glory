# N03-K — deployed schema preflight and national admission hardening

## Confirmed evidence (2026-12-03)
- N03-J isolated QA run 47067296304 and release validation run 47067296210 succeeded. The real Ace national singles worker test passed in a disposable production-shaped fixture.
- Read-only catalog preflight executed on the existing Tennis Legacy database: 112 required column/type checks, 15 function signature/access checks, 6 enabled-trigger checks; **133/133 pass** after correcting the expected fatigue return type (integer, not numeric).
- Deployed prepare_tournament_match_simulation_core_v1, Ace resolve_snapshot, is_selected and Phase A admit function bodies match the archived repository sources used by the candidate (normalized whitespace).
- Existing national-exclusion conditions on tour doubles bracket and result triggers are already installed. Preserve them; do not overwrite live career functions with old review bodies.
- No separate development Supabase branch was found. No new paid branch created, no production data read beyond aggregate slot counts (zero current fixture slots), and no production writes.

## Changes
The selected national singles preparation candidate now returns ace_national_lineup_wait when nominations are invalid/unrevealed instead of falling through to the legacy simulator. This is intentionally limited to explicit Ace selection with admission enabled; existing unselected routing is preserved. The N03-J test now invokes preparation while lineups are unrevealed and verifies no simulation record is created. The fatigue return type is corrected in both career and integrated fixtures. The preflight SQL is read-only and can be repeated to detect contract drift. Updated CI confirmation is pending.

## Gate status
Catalog compatibility is not a full-schema installation. No complete schema restore or installation on a cloned database was performed. An isolated schema-only environment with synthetic data is still needed. Do not run these review SQL scripts on production. Before release, verify actual scheduler attachment, shared lock ordering and national cancellation/forfeit races, real career effects, pause/recovery and guest behavior, explicit competition rules, browser and translations. The original Ace runtime and production remain unchanged.
