# Ace doubles D01 — isolated pre-calculated prototype

Run `node experiments/ace-doubles-d01/verify.cjs`.

This pure deterministic point-level simulator takes four distinct player IDs, normalized 0–100 serve/return/rally/net skills, a uint32 seed, and explicit rules. Returns exact scores, point events, service/return point statistics and winner; no live input, database, network, scheduler or production hooks. Teams and receiver positions are fixed within this prototype, including across sets. Rules support best of three, advantage or no-ad, 7-point set tiebreak and either a 10-point deciding match tiebreak or full third set. No-ad receiver choice is preselected. Tournament-specific format resolution, authentic calibration, tactics, chemistry, surface/fatigue modifiers, shot statistics, rest/equipment/rewards, persistence, replay UI, and national fixtures are NOT integrated. No historical results should be reconstructed. This is D01 review only; not a deployment candidate.

National-team follow-up: captain can select squad, lineup and pairings; only the authenticated owner of the actual singles participant can submit Ace live tactics; AI/offline use automation. No live tactical changes for any doubles, including national doubles. Verify at server/RPC boundary, not UI only. Keep Ace admission and production unchanged.

Authoring verification: 500 deterministic synthetic scenarios and four invalid inputs executed in JS; Node CI and real database/browser acceptance still required.
