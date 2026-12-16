# Unfinished final priority over next tournament — agreed 2026-12-16

## Required behavior (pending automated integration)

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

The previous weekly doubles scheduling migration and tests are a separate candidate. This document records the newly approved priority rule; the automatic cross-tournament delay/withdrawal orchestrator still needs implementation and end-to-end testing. No Netlify deployment.
