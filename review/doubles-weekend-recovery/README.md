# Doubles weekend recovery — review only
Do not merge or deploy. Production remains read-only. This is a policy prototype, not a SQL migration.

## Incident
- Mérida ATP final 96d9fc23-0c29-4f1b-9203-c40af78a56c6
- Santiago WTA final c64b4cc6-7c4c-4494-9a30-d02fab95a253
- Both Sunday semifinal matches completed at 15:00 game time. Final has no slot; calendar window ended day 57. Both competitions marked completed when singles final completed.
- All eight finalists are AI, active teams, no prior engine job, no health block at query time; location rows show home and no recorded travel legs. Monday slots conflict-free according to existing same-day checks, but this does not prove physical travel feasibility.
- Next singles commitments start Wednesday; no other scheduled week-9 doubles found.

## Integration required
1. Replace hardcoded competition-ID pilot in schedule_doubles_match_v1 with a shared final-date policy for Sunday-ending main draws. Require completed semifinals (including terminal walkover/bye), ensure separate days, preserve future-notice, court, player-count, recovery checks. Retain normal qualification/non-final behavior.
2. Allow exceptional Monday only if venue retention/travel planning proves feasible; store a match-scoped extension and use the identical effective deadline in process_due_doubles_matches_v1, replacing one-off Abu Dhabi exception without invalidating historical rows. Existing worker rejects week 9 outside main draw. Do not change global tournament windows or singles dates.
3. sync_completed_tournament_status_v1 marks competition completed on singles final alone. Distinguish singles completion from overall outstanding doubles, and ensure travel retention for active doubles teams. Audit all consumers before changing status semantics. Current sync_doubles_travel_v1 rebuilds travel for human players only; AI location states cannot be treated as travel proof.
4. Escalate when no safe slot is available. Preserve normal ACE routing, health checks, actual settlement recovery, job deduplication and payouts. Never fabricate results or backdate.
5. For incident recovery, re-run preflight, validate AI scheduling/location semantics and next-event travel, apply a narrowly scoped extension under the existing advisory transaction lock, then verify both matches settle once via normal worker. Do not set winner directly.
6. Integration tests required on isolated PostgreSQL clone: real scheduling and worker acceptance, no singles schedule changes, no premature departure, no duplicate rewards, safe rollback, human travel conflict, expired Monday, season rollover and existing Abu Dhabi exception. Policy test does NOT replace these tests.

## Tests
Run node review/doubles-weekend-recovery/policy.test.mjs. The 13 tests cover the pure policy only. The read-only SQL preflight checks live state; re-run before approval.
