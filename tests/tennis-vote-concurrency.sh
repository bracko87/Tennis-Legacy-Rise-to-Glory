#!/usr/bin/env bash
# Disposable CI database only. Exercise two real concurrent transactions.
set -euo pipefail
export PGHOST=127.0.0.1 PGUSER=postgres PGDATABASE=tennis_vote_fixture
[[ "$PGDATABASE" == tennis_vote_fixture ]] || exit 1
psql -v ON_ERROR_STOP=1 <<'SQL'
update public.tennis_vote_rollout_v1 set enabled=true;
update public.tennis_vote_providers_v1 set enabled=true,policy_evidence='synthetic concurrency fixture' where required;
set role service_role;
select public.tennis_vote_action_v1('00000000-0000-4000-8000-000000000001','enroll',null,null,true);
update public.tennis_vote_accounts_v1 set cycle=6,streak=6,pending_coins=6,last_completed=(now() at time zone 'UTC')::date-1 where user_id='00000000-0000-4000-8000-000000000001';
insert into public.tennis_vote_events_v1(user_id,provider,vote_day,confirmed_at,token)
select '00000000-0000-4000-8000-000000000001',provider,(now() at time zone 'UTC')::date,now(),gen_random_uuid()
from public.tennis_vote_providers_v1 where required and provider<>'vote4us';
select public.tennis_vote_action_v1('00000000-0000-4000-8000-000000000001','start','vote4us');
update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where provider='vote4us';
SQL
token=$(psql -At -c "select token from public.tennis_vote_intents_v1 where provider='vote4us'")
claim() {
 psql -v ON_ERROR_STOP=1 -At -c "set role service_role; select public.tennis_vote_action_v1('00000000-0000-4000-8000-000000000001','claim','vote4us','$token',true)->>'status';"
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
claim >"$tmp/a" & a=$!
claim >"$tmp/b" & b=$!
wait "$a";wait "$b"
cat "$tmp/a" "$tmp/b"
[[ $(cat "$tmp/a" "$tmp/b" | grep -c '^self_confirmed$') == 1 ]]
[[ $(cat "$tmp/a" "$tmp/b" | grep -c '^duplicate$') == 1 ]]
psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
 if (select count(*) from public.coin_ledger)<>1 or (select sum(amount) from public.coin_ledger)<>10 then raise exception 'concurrent duplicate payout';end if;
 if (select coins_balance from public.user_wallets where user_id='00000000-0000-4000-8000-000000000001')<>10 then raise exception 'wallet payout mismatch';end if;
 if (select count(*) from public.tennis_vote_notice_outbox_v1 where code='day7')<>1 then raise exception 'concurrent duplicate notice';end if;
end $$;
SQL
echo 'PASS: concurrent duplicate claim produces exactly one wallet credit and notification'
