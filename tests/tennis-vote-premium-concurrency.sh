#!/usr/bin/env bash
# CI-only disposable fixture. Exercise the exact day-30 reward against a
# competing transaction with the observed Stripe wallet-before-membership order.
set -euo pipefail
export PGHOST=127.0.0.1 PGUSER=postgres PGDATABASE=tennis_vote_fixture
[[ "${GITHUB_ACTIONS:-}" == true && "$PGDATABASE" == tennis_vote_fixture ]] || exit 1
psql -v ON_ERROR_STOP=1 -c 'alter table public.billing_transactions add column created_at timestamptz default now();' -f docs/tennis-vote-membership-coverage-review.sql -f docs/tennis-vote-premium-reconciliation-review.sql
u=00000000-0000-4000-8000-000000000005
psql -v ON_ERROR_STOP=1 -v uid="$u" <<'SQL'
set role service_role;
select public.tennis_vote_action_v1(:'uid','enroll',null,null,true);
insert into public.user_wallets(user_id) values(:'uid');
update public.tennis_vote_accounts_v1 set cycle=1,streak=29,pending_coins=0,monthly_paid=40,last_completed=(now() at time zone 'UTC')::date-1 where user_id=:'uid';
insert into public.tennis_vote_events_v1(user_id,provider,vote_day,confirmed_at,token)
select :'uid',provider,(now() at time zone 'UTC')::date,now(),gen_random_uuid()
from public.tennis_vote_providers_v1 where required and provider<>'vote4us';
select public.tennis_vote_action_v1(:'uid','start','vote4us');
update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where user_id=:'uid' and provider='vote4us';
SQL
token=$(psql -At -c "select token from public.tennis_vote_intents_v1 where user_id='$u' and provider='vote4us'")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Writer holds the wallet while the voting claim begins. Next, writer inserts
# a paid membership, acquires the coverage lock and commits. Any inverted lock
# ordering would deadlock or exceed the lock timeout instead of settling both.
PGAPPNAME=tvc_billing_race psql -v ON_ERROR_STOP=1 -v uid="$u" >"$tmp/billing" 2>&1 <<'SQL' &
begin;
set local lock_timeout='10s';
update public.user_wallets set coins_balance=coins_balance+30,lifetime_coins_earned=lifetime_coins_earned+30 where user_id=:'uid';
select pg_sleep(3);
insert into public.premium_memberships(user_id,plan_code,status,current_period_start,current_period_end)
values(:'uid','premium','active',now()-interval '90 days',now()+interval '1 day');
commit;
SQL
billing=$!
ready=0
for i in $(seq 1 50); do
 if [[ $(psql -At -c "select count(*) from pg_stat_activity where application_name='tvc_billing_race' and wait_event='PgSleep'") == 1 ]]; then ready=1;break;fi
 sleep 0.1
done
[[ "$ready" == 1 ]] || { cat "$tmp/billing"; exit 1; }
PGAPPNAME=tvc_claim_race psql -v ON_ERROR_STOP=1 -At -c "set statement_timeout='15s';set lock_timeout='10s';set role service_role;select public.tennis_vote_action_v1('$u','claim','vote4us','$token',true)->>'status';" >"$tmp/claim" 2>&1 &
claim=$!
status=0
wait "$billing" || status=1
wait "$claim" || status=1
cat "$tmp/billing" "$tmp/claim"
[[ "$status" == 0 ]]
grep -qx self_confirmed "$tmp/claim"
psql -v ON_ERROR_STOP=1 <<'SQL'
do $test$
declare u uuid:='00000000-0000-4000-8000-000000000005';
begin
 if (select coins_balance from public.user_wallets where user_id=u)<>35 then raise exception 'concurrent paid and voting wallet settlement incorrect';end if;
 if (select count(*) from public.coin_ledger where user_id=u and reference_id like 'tennis-vote:v1:%')<>1 then raise exception 'voting award duplicate';end if;
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id=u and remaining_seconds=864000 and active_since is null and accounted_through is null) then raise exception 'award not fully queued behind paid membership';end if;
 if not exists(select 1 from public.tennis_vote_notice_outbox_v1 where user_id=u and code='day30') then raise exception 'day30 notice missing';end if;
end
$test$;
SQL
# Verify maintenance does not wait behind an in-flight coverage journal writer.
PGAPPNAME=tvc_coverage_race psql -v ON_ERROR_STOP=1 -v uid="$u" >"$tmp/coverage" 2>&1 <<'SQL' &
begin;
update public.premium_memberships set status='canceled' where user_id=:'uid';
select pg_sleep(3);
commit;
SQL
writer=$!
ready=0
for i in $(seq 1 50); do
 if [[ $(psql -At -c "select count(*) from pg_stat_activity where application_name='tvc_coverage_race' and wait_event='PgSleep'") == 1 ]]; then ready=1;break;fi
 sleep 0.1
done
[[ "$ready" == 1 ]] || { cat "$tmp/coverage"; exit 1; }
# Direct sync must return without waiting on the uncommitted coverage lock.
psql -v ON_ERROR_STOP=1 -c "set statement_timeout='1000ms';set role service_role;select public.tennis_vote_sync_premium_v1('$u');"
wait "$writer"
psql -v ON_ERROR_STOP=1 -c "set role service_role;select public.tennis_vote_premium_maintenance_v1(200);"
psql -v ON_ERROR_STOP=1 <<'SQL'
do $test$ begin
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000005' and remaining_seconds=864000 and active_since is not null and accounted_through is not null) then raise exception 'queued award not resumed after paid cancellation';end if;
end $test$;
SQL
echo 'PASS: concurrent billing and day-30 settlement, nonblocking coverage reconciliation, and full queued reward'
