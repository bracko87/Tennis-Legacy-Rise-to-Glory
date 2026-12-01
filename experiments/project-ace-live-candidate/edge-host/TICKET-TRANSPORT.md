# Single-use hosted worker transport

Production pg_net has broad queue grants, so the existing reusable-token transport
must not be enabled without correcting those grants. This alternative uses random
256-bit capabilities, stores only hashes in the private schema, and consumes each
capability atomically with a single due-work claim. It sends no service key or
reusable token through pg_net. The Edge worker uses its built-in server-only service
role key. A reader of the shared request queue could still intercept and preempt
the exact intended request once; they cannot create a valid ticket, choose work or
obtain a match checkpoint from the Edge response. The shared queue ACL remains a
separate availability/security concern, and no global grants are changed here.

Deploy the ticket-index.ts entrypoint with ticket-handler.mjs and the CI-verified
generated engine-bundle.mjs, using custom ticket authorization (verify_jwt=false).
The private enqueue routine permits an idle probe only with no selection or active
match and admission disabled. No cron job is created by the migration. Register
and enable the two-second job only when the first controlled selection is approved;
stop it when the canary is drained. Do not send the old persistent scheduler token.
