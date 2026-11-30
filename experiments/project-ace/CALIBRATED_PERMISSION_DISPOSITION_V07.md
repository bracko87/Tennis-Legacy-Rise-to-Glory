# Ace permission disposition — review only, no production migration

Metadata-only observation 2026-11-30, PostgreSQL 17, using the previously approved reference-catalog scope. No application rows, SQL routine bodies, credentials or user identifiers read. For each of public.tournament_matches, public.tournament_match_sets and public.tournament_match_player_stats: authenticated has SELECT and TRUNCATE; no INSERT or UPDATE (including column-level) or DELETE; exactly one direct TRUNCATE grant, zero PUBLIC, inherited or alternate SET ROLE TRUNCATE grants; schema USAGE true; no superuser, BYPASSRLS, owner membership or ability to SET ROLE to owner. anon has none of the checked table DML/SELECT/TRUNCATE rights. service_role has SELECT, INSERT, UPDATE, DELETE and TRUNCATE, and BYPASSRLS. RLS enabled, not forced on all three. This does not establish API exploitability, absence of indirect RPC paths, full role membership/ownership security or all-schema acceptance.

Recommended narrow correction, **not applied**, subject to separate explicit production change approval, fresh metadata preflight, reviewed grantor/grant-option details, caller compatibility check, backup/recovery plan and change-window controls:

```sql
REVOKE TRUNCATE ON public.tournament_matches,
 public.tournament_match_sets,
 public.tournament_match_player_stats FROM authenticated;
```

Retain authenticated SELECT and service_role authority. Before commit recheck effective permissions and actor roles, expected schema and table identity, grantor options, absence of inherited/PUBLIC/SET-role paths, RLS/read policies and authorized server paths; abort/rollback if any unexpected change. A later rollback must restore only reviewed original privileges/grantor details. No broad revocation, schema alteration or dispatcher change. TRUNCATE bypasses row-level security, but the existence of the grant alone does not demonstrate a reachable application exploit.

Existing disposable CI fixture is extended with a savepoint-protected positive TRUNCATE control under RLS, exact three-table revoke, inherited and PUBLIC grant negative controls, column-level permission checks, preserved reads and server writes, and transaction rollback. Verification pending for this commit. No live permissions modified. The production grant finding remains unresolved until independently authorized and verified.

## Remaining release gates

1. All three CI workflows on the exact candidate (including captured tactics).
2. Complete current-schema authorization review and separate disposition of three direct grants; audit actual caller/RPC paths and other protected tables independently.
3. Explicit authorization for a minimized, private AI-only authentic-data comparison with captured tactics, exact before-simulation evidence and retention/deletion rules. Prior schema-only metadata approval does not authorize actual player-data export. Human profile acceptance remains separate.
4. Isolated admin browser pilot explicitly using the final calibrated engine, with exclusive ownership, result/finance/ranking reconciliation, stop/drain and rollback evidence.
5. Candidate-bound final review and separate explicit approval for any production rollout.

No production activation or data access authorization is inferred.
