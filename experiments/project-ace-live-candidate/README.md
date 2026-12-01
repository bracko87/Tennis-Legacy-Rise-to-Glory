# Project Ace live canary — production-facing candidate, not an authorized release

Accepted base: `ace-official-career-review-0.8.2`. All eight accepted worker files are preserved. The prior 24 deterministic match tests and the new live-worker mocked-transport test run against these exact sources. The database test uses a new private local PostgreSQL 17 instance; it restores exact archived preparation, safe-start and replay finalization routines and archived table DDL with a structural subset of keys plus synthetic profiles, calendar, feeders, completion sink and rescheduling. It does not use a production connection.

## Run

```bash
bash verify.sh
```

Only after PASS, `bash stage-repo.sh` creates an isolated Git worktree at the inspected repository pin and stages the candidate code plus the actual replay modal patch. Optional first argument is local repo path. The full frontend build is still a required gate. Nothing is copied into automatic migrations, no Git push or deployment is performed.

## Architecture

- Admission off by default; admin-only selection and enablement are not exposed as client RPCs. A worker heartbeat is required; one active explicitly selected future singles match at a time. Existing prepared Legacy matches keep Legacy. Original travel and health gates execute before the added route. Original safe scheduler lock and active player/court checks prevent overlapping starts; a completed Ace receipt extends the normal rest window from actual settlement game time. Legacy writes and active match mutation are guarded. No placeholder winner.
- Private queue, service-role-only claims/commits/settlement, expiring leases, revision and digest fencing; the trusted worker computes each game using exact Ace source. Five seconds per point, eight-second coaching window. Authenticated owners can submit allowed tactics only for their own participant/current revision. Spectators receive only revealed score and sanitized point events; no RNG, profile, opponent tactics or future point events. The existing replay modal switches to the Ace live panel and falls back to the existing completed replay.
- A finished checkpoint waits until the final point is visible, then its actual projection enters the existing replay table and calls the exact original official finalizer in the same transaction. Completion is idempotent and rollback preserves the active checkpoint. Completed checkpoint/snapshot/coaching data are removed; the official replay and minimal receipt remain. `disable-admissions.sql` stops new admission; do not route an already-owned match back to Legacy. `restore-originals.sql` checks the hook hashes and refuses while a live match or its actual rest window remains.

## Release blockers / limitations

- No local PostgreSQL executable in the authoring environment; runtime acceptance of `verify.sh` is pending. Local JS and TS transpilation syntax are not a full app build or browser acceptance.
- Production preflight requires exact current body, caller, permission, trigger and schema verification. `sql/preflight-readonly.sql` queries those definitions without game data. `sql/install-disabled-review.sql` is a review source and NOT an approved production migration. Full production trigger ordering, health surrender/guest erasure interactions, real rewards, actual worker auth/role and schedule integration remain unverified. The current canary blocks third-party status/participant changes while active, so official withdrawal and guest expiry paths require integration before any activation.
- Wall-clock point reveal does not fully implement the game's pause/resume semantics; running claims stop when the clock is paused, but an already generated game's reveal continues. Actual calibration against authentic matches, daily rest, illness/health setback behavior and weather exertion remain open. No doubles or national-team replacement.
- Requires a supervised always-on server-side Node worker (no browser secret). No hosting target has been provisioned. The supplied worker is a process, not a deployed service. A user service key must never be embedded in the frontend or shared in chat. The production database and live website remain unchanged. No activation commands supplied until the review passes and a real deployment target is verified.
