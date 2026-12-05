# Project Ace — production closeout inventory (2026-12-05)

Status: continuous ordinary singles operational, acceptance not yet closed. This branch is a reconciliation of reviewed source and tests, not a production deployment.

## Installed SQL provenance

| Production migration | Exact reviewed file (relative to this directory) | Git blob |
|---|---|---|
| 20261204102348 ace_phase_b3_bounded_human_selection | sql/phase-b3-human-selection-review.sql | 2eda12ca6393f5fb1e0c22d94c3c8dda80968c1e |
| 20261204144441 ace_phase_d_capacity_ceiling_100 | sql/phase-d-capacity-ceiling-review.sql | ea41ab0ae8de62e15231e66864215528dd80f7cc |
| 20261204145411 ace_phase_d_continuous_singles_selection | sql/phase-d-continuous-selection-review.sql | 36b11790006bf45cc617a90f2dc5501537c73408 |
| 20261205084620 ace_serialize_match_selection_and_admission | sql/20261205084620_serialize_match_selection_and_admission.sql | d413823b0ab792b8e036f2e9cb160be8a5678a91 |

The first three files are copied verbatim from the reviewed PR heads; the fourth already exists on main. These are operator-reviewed experiment SQL files, **not automatically replayable production migrations**. Do not reapply the recorded production installations. Preserve the actual migration ledger.

## Evidence

- PR104: finite human/AI and distinct-owner human/human tests, owner-only coaching; both production matches settled Dec4.
- PR106/108/109: isolated 50/100 stress and natural-paced overlap; 96+65 selector overlap, cap and fallback. These are synthetic, not 100 simultaneous production matches.
- PR110: 432 next-game comparisons and 24 paired complete matches; real gameplay effects demonstrated.
- PR114/115: exact ceiling and continuous selector installation/validation. Continuous cap50 activated Dec4. Production functions md5 auto_eligible 947ea2bb13ca0d0cf1af43441940f3a5 and auto_select_tick 06a85bf501b83f015600d55ab01fcca0 verified Dec5.
- Dec5: 58/58 new Ace jobs settled; 9,346 points, 116 official stats and 116 condition records, 7 human wear records; 0 settlement anomalies, 132 total complete. Three human tournament prize payments totaling $7,500 confirmed (includes the earlier human pilot). Three ranking records still pending day9 publication.
- 66 scheduled matches across three waves: 58 Ace, 7 Legacy, 1 health walkover. Seven first-wave starts late; exact individual earlier fallback causes not established. After scheduler serialization at 08:46 UTC, afternoon wave 21/21 playable routed through Ace. Separate selector cron89 intentionally inactive; combined cron6 selects then admits under lock; worker86 active. As of 15:49 UTC, 423 combined and 12,606 worker successes since correction, no recorded failures. No unfinished jobs/reservations/tickets/coaching; observed peak 21.
- New CI matrix preserves independent human, continuous, overlap and stress fixture scenarios rather than combining incompatible fixture state. All database runs disposable.

## Final acceptance still required

1. Confirm real authenticated user coaching submission/application and browser behavior; historical temporary records are purged.
2. Confirm due day9 ranking publication and retain finance/condition evidence.
3. Validate actual sustained higher-capacity demand; configured 50 and installed ceiling100 are not evidence of live 100 load. Do not force tournament schedule changes or synthetic matches in production.
4. Verify recovery, duplicate prevention, full eligible coverage and emergency stop/drain. Retain Legacy fallback for ineligible/overflow matches.
5. Establish reproducible schema baseline; historical replay issue #105/#107 remains separate, not waived. Do not insert synthetic data into production or repair unrelated migrations in this branch.
6. Merge the reviewed consolidated PR only after new CI and Codex review; supersede original draft PRs with references then. Doubles and national routing remain separate.

No production data or engine code is modified by this consolidation.

## Final technical handover — 2026-12-05 18:59 UTC

- PR #117 merged at commit 62bb56b03595818243869bcd9215a6907f559dad. All nine applicable build/integration jobs passed on 0f421db; Codex code review reported no findings. Full historical schema replay failed before Ace on missing public.staff_members; #105/#107 remain open. No check disabled.
- Ranking acceptance completed: all three human results published at day9, 24 points and three contribution records; prior $7,500 payment verification retained.
- Under scheduler advisory lock (171106,20261117), checked drained state, continuous mode, reviewed selector fingerprints and ordered scheduler configuration, then increased only max_active_matches from 50 to 100. Postcheck at 18:58:57 UTC: enabled=true, continuous=true, paused=false, finite budget=0, cap=100, 132 completed, zero active/reserved/tickets/coaching. Selector and eligibility EXECUTE denied to anon/authenticated/service_role. Since Dec5 correction: 612 successful combined scheduler runs and 18,257 successful worker runs; no recorded failures in these two jobs. Worker heartbeat is last real hosted work, not refreshed by idle SQL ticks; next admission must be observed.
- Consolidated isolated stress: 100/100 settlements, 200 official stats, unique slots, pause/resume, reuse, overflow and drained state. Natural pacing verified for 60 seconds at 100 with zero late polls; settlement accelerated with simulated HTTP. This is not 100 simultaneous production proof.
- Technical development is delivered; remaining observations: actual authenticated player submits/receives next-game coaching, next scheduled wave at cap100, real sustained high-load performance, production recovery and complete eligible coverage. Historical schema reconstruction is separate technical debt; previous schema-only restore and candidate installation rehearsal passed Dec4, but current clean full replay remains unverified. No new features needed. Do not equate development completion with full acceptance.

### Operational safety and rollback

Do not re-run the installed SQL files. Retain the combined scheduler job 6 and worker job 86; standalone selector 89 is intentionally disabled. If admission needs stopping, acquire the same scheduler advisory transaction lock and set admission_enabled=false (leave worker running to finish already admitted matches). Inspect outstanding selections and unfinished jobs before any other change; existing selections follow current runtime routing rules, so do not claim a fully drained state until verified. Do not cancel or rewrite matches, delete live state, disable the worker during drain, or re-enable the standalone selector alongside the combined scheduler. For a capacity reduction to 50, first confirm a drained runtime (zero unfinished jobs and reservations/tickets/coaching) under lock; then change max_active_matches only. Resume only after checks pass. Recovery/stop and drain were exercised in isolated tests, not by interrupting live production games.
