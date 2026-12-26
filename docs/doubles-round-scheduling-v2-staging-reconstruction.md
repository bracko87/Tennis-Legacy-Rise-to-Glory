# Doubles scheduler — staging reconstruction follow-up

Date: 2026-12-26

## What the Supabase branch test proved

The temporary Supabase branch was created and then deleted as requested. The first schema check ran while the branch status was still `CREATING_PROJECT`; it exposed only two public tables and no doubles scheduler. This is not sufficient evidence that the branch was permanently missing schema. Supabase documentation states that a branch schema is built by applying the migrations in the connected repository; the base project's live database schema is not automatically cloned. A rebase only replays newer production migrations and does not create missing baseline migrations.

The branch was deleted immediately to stop hourly charges. Production was not changed.

## Verified likely source of schema drift

The repository's `supabase/migrations` directory and the production migration history must be compared completely before recreating staging. The previous listing was truncated, so do not claim the repository contains only eleven migrations. The initial branch query was also made before `CREATING_PROJECT` had settled. Both points require verification.

## Next safe workflow — no recurring cloud branch

1. On the user's Windows workstation, from the Tennis Legacy repository root, authenticate/link the Supabase CLI to production using the project ref `cwfznmroiqcyhfkfcrow`. Do not expose or paste the database password into chat.
2. Export a schema-only dump of the relevant application schemas using the current Supabase CLI `db dump --remote` command. Include public and the private scheduler schemas; do not dump production data.
3. Restore the schema into a local isolated PostgreSQL database (user already has local PostgreSQL 17 available) or local Supabase stack if Docker is available. Do not connect any test runner to production.
4. Compare object inventory and signatures (tables, functions, triggers, constraints, indexes, policies) against production using read-only catalog queries. Do not rely on migration-history counts alone.
5. Apply candidate scheduler migration only to isolated local DB; run regression tests and settlement simulations.
6. Only after a reproducible local baseline exists, decide whether another temporary cloud branch is necessary. If so, quote cost again and ask approval first; delete it immediately after validation.

## Current safety state

- No cloud development branch remains.
- No ongoing branch hourly cost.
- Production scheduler unchanged.
- Roadmap ticket remains In Process.
- GitHub implementation branch remains open.
