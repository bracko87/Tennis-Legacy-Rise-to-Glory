# Unfinished final priority over next tournament — agreed 2026-12-16

## Required behavior

1. Complete a pending tournament final before the player starts another tournament. Keep the final's participants, bracket, scoring, rewards and fatigue accounting unchanged.
2. First search for a valid final slot in the existing tournament window or approved exceptional extension. Check actual completion, rest, daily limits, courts, medical availability, and the next tournament's earliest playable match.
3. Calculate the immediate transfer using the game's travel quote, actual or conservatively estimated match duration, arrival readiness and recovery allowance. A next tournament is not automatically a conflict if the player can reach its next playable match.
4. If the next tournament cannot accommodate that arrival, attempt to postpone only the affected match by up to one game day. Check the opponent, all downstream feeders, qualification/main-draw boundaries, court capacity, rest rules and commitments. Do not shift the entire tournament. Preserve opponents' eligibility and issue ordinary schedule-change notifications, including when a human opponent is affected.
5. If the next tournament cannot accommodate the player without breaking these requirements, withdraw the player from the next tournament (not the unfinished final). Use the existing bracket advancement / withdrawal / walkover machinery so that opponents, alternates, partners, results and rankings remain consistent. Do not directly invent a winner or modify a match that has started. If the entrant is in a doubles team, correctly resolve the team entry and notify both members.
6. Re-evaluate the itinerary against the final's actual settlement time, especially when it overruns. Any unresolved collision is visible to Game Control Centre and must not be hidden.
7. Make the plan and all schedule/withdrawal writes atomic, idempotent and serialized with the existing singles/doubles scheduling advisory lock. No public privileged endpoint, fabricated match result, or retroactive result changes.

## Production recovery example

- Quimper Challenger ATP doubles final: week 5 day 1, 10:00, rescheduled from conflict_pending.
- San Diego Challenger WTA doubles final: week 5 day 1, 10:00.
- Rosario Open affected qualifying first round: moved from week 5 day 1 10:00 to day 2 10:00.
- Rosario Open dependent qualifying second round: day 2 moved from 10:00 to 17:30, preserving recovery and an available court.
- No withdrawal was needed. Next Cleveland/Brisbane matches had sufficient estimated travel time. The Quimper finalists and the affected Rosario first-round players are AI; a possible later Rosario opponent is human, which is why the feeder's time must remain visible and safe.
- Both finals remain scheduled for normal engine results; the overdue-match predicate returns zero at the time of verification. Do not mark the finals completed until the actual engine settles them.

## Release gates for automatic policy

- Preserve ordinary same-week and two-week scheduling and existing published draws.
- Cover feasible next-day travel, already-safe travel (no unnecessary movement), qualification feeder and main draw constraints, singles/doubles co-commitments, opponent availability, long-haul travel, actual overrun, daily cap, court capacity, human notifications, and impossible next-tournament entry with correct withdrawal.
- Confirm an already-started match is never reverted, and withdrawal is idempotent and gives the correct opponent progression without duplicate points/prize/fatigue.
- Verify result settlement, player schedules/travel, ranking contribution and prize ledger, and incident reconciliation in staging before production activation.

## Implementation status — release candidate, not deployed

The weekly scheduling candidate now includes a private final-priority orchestrator. It evaluates late doubles finals, uses the game's estimated travel time plus 180 minutes of recovery, and checks published matches in the following event. It can postpone the affected fixture and its dependent feeder path by at most one day per match (recorded against the original day), or use the existing singles travel-no-show and doubles team-withdrawal outcomes. It guards later match starts while an earlier final remains unfinished and rechecks on actual final settlement. Schedule and withdrawal decisions share the existing scheduler lock. Failed scheduling attempts roll back their related next-event edits.

The isolated SQL workflow tests fixture scheduling, the daily limit, rest, Grand Slam windows, qualification retention, the Rosario-like qualifier/feeder move, travel withdrawal, notification deduplication, doubles partner withdrawal and actual overrun. It uses stubbed notification/incident handlers and a stubbed doubles worker, not a full production match engine. It does not prove live prize, ranking, equipment, fatigue, injury, travel, alternate or bracket side effects.

Safety boundaries: unmaterialized entries, legacy doubles qualification feeder mappings, hard national/training commitments, both sides blocked, a started match, or an already-prepared singles simulation that cannot safely be withdrawn remain operator-review cases rather than fabricated results. The start gate prevents the later match from starting while the earlier final is pending. A settled final that cannot reconcile the later event raises an incident; the check must be verified against a full staging schema before activation. The policy is for doubles finals; other finals are not changed.

No production migration, main branch merge or Netlify deployment. Full-schema staging validation and release review remain required.
