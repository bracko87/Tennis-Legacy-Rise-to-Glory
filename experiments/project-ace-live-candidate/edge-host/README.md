# Supabase-hosted Ace tick review

Alternative to a permanent Node process. The reviewed engine and adapter are bundled
from the repository, with the original eight SHA-256 checks enforced. Each authenticated
request performs one existing worker tick. No match state is held in the Edge isolate.
PostgreSQL leases and checkpoint revisions remain authoritative.

```bash
node experiments/project-ace-live-candidate/edge-host/bundle.mjs
node experiments/project-ace-live-candidate/edge-host/handler.test.mjs
```

The generated engine-bundle.mjs is not committed; build it from the pinned candidate.
The Edge entrypoint is index.ts and needs the handler and generated bundle. The Edge
deployment must use explicit custom authentication (verify_jwt=false), a dedicated
random scheduler token shared via Vault and Edge secrets, and the project's existing
server-only service role environment. ACE_EDGE_ENABLED is off unless explicitly set.
ACE_EXPECTED_PROJECT_URL must match the intended project's HTTPS origin.

The SQL review file is not an automatic migration. It only enqueues HTTP requests
when a selection is enabled or a match is active; the proposed cron job is commented
out. No secrets, production connection, cron job, or actual Edge deployment are
created by these files. Runtime CPU, request cadence and real network authentication
must be tested in a separate development environment before release.
