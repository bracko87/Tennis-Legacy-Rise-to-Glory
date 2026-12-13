#!/usr/bin/env bash
# Disposable CI fixture only, after the billing/award concurrency test.
set -euo pipefail
export PGHOST=127.0.0.1 PGUSER=postgres PGDATABASE=tennis_vote_fixture
[[ "${GITHUB_ACTIONS:-}" == true && "$PGDATABASE" == tennis_vote_fixture ]] || exit 1
psql -v ON_ERROR_STOP=1 -f docs/tennis-vote-trial-coverage-review.sql
u=00000000-0000-4000-8000-000000000006
psql -v ON_ERROR_STOP=1 -v uid="$u" <<'SQL'
set role service_role;
select public.tennis_vote_action_v1(:'uid','enroll',null,null,true);
insert into public.user_wallets(user_id) values(:'uid');
insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) values(:'uid',current_date);
reset role;
insert into public.tennis_premium_trials_v1(user_id,started_at,expires_at) values(:'uid',now(),now()+interval '7 days');
SQL
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# The invoice insert must not acquire the coverage lock before membership
# settlement. Its deferred trigger observes the final state at commit.
PGAPPNAME=tvc_first_invoice_race psql -v ON_ERROR_STOP=1 -v uid="$u" >"$tmp/invoice" 2>&1 <<'SQL' &
begin;
set local lock_timeout='10s';
update public.user_wallets set coins_balance=coins_balance+30,lifetime_coins_earned=lifetime_coins_earned+30 where user_id=:'uid';
insert into public.billing_transactions(user_id,kind,status,created_at) values(:'uid','premium_invoice','paid',now()-interval '3 days');
select pg_sleep(3);
insert into public.premium_memberships(user_id,plan_code,status,current_period_start,current_period_end)
values(:'uid','premium','active',now()-interval '90 days',now()+interval '1 day');
commit;
SQL
writer=$!
ready=0
for i in $(seq 1 50); do
 if [[ $(psql -At -c "select count(*) from pg_stat_activity where application_name='tvc_first_invoice_race' and wait_event='PgSleep'") == 1 ]]; then ready=1;break;fi
 sleep 0.1
done
[[ "$ready" == 1 ]] || { cat "$tmp/invoice"; exit 1; }
# A genuine separate transaction must see the committed trial, not the
# uncommitted invoice. Reconciliation pauses the earned voucher.
psql -v ON_ERROR_STOP=1 -c "set statement_timeout='1000ms';set role service_role;select public.tennis_vote_sync_premium_v1('$u');"
psql -v ON_ERROR_STOP=1 <<'SQL'
do $test$
begin
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000006' and active_since is null and remaining_seconds between 863990 and 864000) then raise exception 'trial did not preserve earned time';end if;
end
$test$;
SQL
wait "$writer" || { cat "$tmp/invoice";exit 1; }
psql -v ON_ERROR_STOP=1 <<'SQL'
do $test$
declare u uuid:='00000000-0000-4000-8000-000000000006';
begin
 if (select count(*) from tennis_vote_private.trial_coverage_events_v1 where user_id=u)<>2 then raise exception 'missing trial invoice transition';end if;
 if not exists(select 1 from tennis_vote_private.trial_coverage_events_v1 where user_id=u and not covers and observed_at>now()-interval '1 minute') then raise exception 'first invoice incorrectly backdated';end if;
 if not exists(select 1 from tennis_vote_private.membership_coverage_events_v1 where user_id=u and covers) then raise exception 'paid coverage missing';end if;
end
$test$;
SQL
remaining=$(psql -At -c "select remaining_seconds from public.tennis_vote_premium_awards_v1 where user_id='$u'")
psql -v ON_ERROR_STOP=1 -c "update public.premium_memberships set status='canceled' where user_id='$u';" -c "set role service_role;select public.tennis_vote_sync_premium_v1('$u');"
after=$(psql -At -c "select remaining_seconds from public.tennis_vote_premium_awards_v1 where user_id='$u' and active_since is not null")
[[ "$remaining" == "$after" ]] || { echo 'earned time changed during paid coverage';exit 1; }
echo 'PASS: deferred first-invoice observation, concurrent trial accounting, and exact earned-time resume'
