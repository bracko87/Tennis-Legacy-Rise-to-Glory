# Doubles round scheduling — current-main implementation audit

Date: 2026-12-26

Branch: `fix/doubles-round-scheduling-policy-v2` (created from current `main`).

## Verified current production state

The live `public.schedule_doubles_match_v1(uuid)` contains a block named `SATURDAY_FIRST_PILOT_SIMPLE_V1`. It applies only to six hardcoded competition UUIDs and only to matches labelled `final`. It waits for both semifinals to be completed, then tries to place the final on the day before the competition end day. If that preferred day exceeds the end day, it clears the start time and returns `weekend_deadline_exceeded`. Its candidate loop searches only `v_preferred_abs..v_end_abs`.

This explains why the agreed policy is not universal: the production function literally scopes it to six pilot competitions. It also has no generic Saturday-then-Sunday slot-priority search.

The live `public.process_due_doubles_matches_v1()` still calls the current scheduler for unscheduled matches and rebooks overdue/conflicted matches. It must be reviewed together with all callers and match-settlement triggers before replacement.

## December 16 candidate review

The old candidate migration `20261216072000_weekly_doubles_direct_entry_recovery.sql` is approximately 62 KB and defines 16 functions, including:
- `ace_doubles_review_private.weekly_doubles_window_v2`
- `ace_doubles_review_private.doubles_round_offset_v2`
- `ace_doubles_review_private.doubles_feeder_day_v2`
- `ace_doubles_review_private.doubles_extension_safe_v2`
- `ace_doubles_review_private.final_priority_v1`
- `ace_doubles_review_private.priority_pending_final_v1`
- replacement `public.schedule_doubles_match_v1`
- replacement `public.process_due_doubles_matches_v1`
- settlement-trigger logic for final-priority handling.

The candidate is not portable as-is. A live-schema catalog check found none of the candidate helper functions in `ace_doubles_review_private`; only `public.doubles_round_label_v1` matched the relevant search. The candidate must therefore be dependency-mapped and ported selectively, not copied wholesale.

The old candidate branch is stale relative to current main and must not be merged directly.

## Approved policy to preserve

- Doubles qualifications removed for future tournaments.
- Doubles start earlier in the tournament week where possible and remain coordinated with singles.
- Semifinals and finals normally on separate days; Friday semifinal target.
- Saturday is the preferred final day.
- Sunday is Plan B, with early and late slots including 21:30.
- A Sunday semifinal may be followed by a Sunday evening final only if the existing 180-minute recovery, court availability, player conflict and two-matches-per-player-per-day constraints all pass.
- Existing category-specific tournament windows and Grand Slam two-week structure remain authoritative.
- Apply across ATP/WTA Challenger 100/125, Tour 250/500, Masters 1000 and Grand Slam 2000.
- Do not rewrite completed results or disturb published/started matches.

## Required next implementation work

1. Map every helper called by the current scheduler, current due-match processor, and any match settlement/reschedule trigger.
2. Port the candidate's round-window and feeder-progression logic only after its helper dependencies are implemented and checked against the current schema.
3. Replace the six-ID pilot with category/configuration-based final priority.
4. Implement deterministic Saturday-first, then Sunday early-to-late slot search (including 21:30), preserving tournament windows and all hard constraints.
5. Ensure Sunday-semifinal / Sunday-evening-final handling uses actual settlement time and the existing 180-minute recovery requirement, not merely the scheduled start time.
6. Build regression fixtures for 16/32/64 draws, all categories and both tours, including delays, overruns, travel/training commitments, court collisions and player daily limits.
7. Validate on isolated staging/development DB before any production migration. Verify actual match engine settlement and Game Control Centre incident reconciliation.

## Safety gate

No production scheduler function has been changed in this audit. No migration has been applied. Do not mark the roadmap ticket complete or deploy until the staging and production release gates pass.
