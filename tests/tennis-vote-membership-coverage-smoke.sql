-- Prototype only: no persistent change to the tested release candidate.
begin;
\ir ../docs/tennis-vote-membership-coverage-review.sql
do $test$
begin
 if has_schema_privilege('authenticated','tennis_vote_private','USAGE') or has_table_privilege('authenticated','tennis_vote_private.membership_coverage_events_v1','SELECT') or has_table_privilege('service_role','tennis_vote_private.membership_coverage_events_v1','INSERT') then raise exception 'coverage journal exposed';end if;
 if has_function_privilege('authenticated','tennis_vote_private.membership_covered_seconds_v1(uuid,timestamptz,timestamptz)','EXECUTE') then raise exception 'coverage query exposed';end if;
 if not exists(select 1 from tennis_vote_private.membership_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000002' and covers) then raise exception 'initial paid coverage missing';end if;
end $test$;
-- Actual trigger captures a short activation/deactivation even without a cron run.
insert into public.premium_memberships(user_id,plan_code,status,started_at,current_period_start,current_period_end)
 values('00000000-0000-4000-8000-000000000001','free','active',now()-interval '90 days',now()-interval '90 days',null);
set local role service_role;
-- Simulate Stripe's wallet lock ordering without acquiring a vote lock.
insert into public.user_wallets(user_id) values('00000000-0000-4000-8000-000000000001');
update public.user_wallets set coins_balance=coins_balance where user_id='00000000-0000-4000-8000-000000000001';
reset role;
update public.premium_memberships set plan_code='premium',current_period_end=clock_timestamp()+interval '1 day' where user_id='00000000-0000-4000-8000-000000000001';
update public.premium_memberships set monthly_coin_reward=30 where user_id='00000000-0000-4000-8000-000000000001';
update public.premium_memberships set status='canceled' where user_id='00000000-0000-4000-8000-000000000001';
do $test$
declare u uuid:='00000000-0000-4000-8000-000000000001';
begin
 if (select count(*) from tennis_vote_private.membership_coverage_events_v1 where user_id=u)<>2 then raise exception 'transition/no-op count incorrect';end if;
 if exists(select 1 from tennis_vote_private.membership_coverage_events_v1 where user_id=u and observed_at<now()-interval '1 minute') then raise exception 'stale period start was used';end if;
 if exists(select 1 from pg_locks where pid=pg_backend_pid() and locktype='advisory') then raise exception 'billing captured a voting advisory lock';end if;
end $test$;
-- Model exact historical boundaries deterministically; events are disjoint.
delete from tennis_vote_private.membership_coverage_events_v1;
insert into tennis_vote_private.membership_coverage_events_v1(user_id,observed_at,covers,covered_until) values
 ('00000000-0000-4000-8000-000000000001','2026-01-01 00:01:00+00',true,'2026-01-01 00:04:00+00'),
 ('00000000-0000-4000-8000-000000000001','2026-01-01 00:02:00+00',true,'2026-01-01 00:05:00+00'),
 ('00000000-0000-4000-8000-000000000001','2026-01-01 00:03:00+00',false,null),
 ('00000000-0000-4000-8000-000000000001','2026-01-01 00:05:00+00',true,'2026-01-01 00:07:00+00'),
 ('00000000-0000-4000-8000-000000000001','2026-01-01 00:08:00+00',true,null),
 ('00000000-0000-4000-8000-000000000001','2026-01-01 00:08:00+00',false,null),
 ('00000000-0000-4000-8000-000000000002','2026-01-01 00:00:00+00',true,null);
set local role service_role;
do $test$
declare u uuid:='00000000-0000-4000-8000-000000000001';
begin
 if tennis_vote_private.membership_covered_seconds_v1(u,'2026-01-01 00:00:00+00','2026-01-01 00:10:00+00')<>240 then raise exception 'renewal, cancellation, natural expiry or same-time ordering wrong';end if;
 if tennis_vote_private.membership_covered_seconds_v1(u,'2026-01-01 00:02:30+00','2026-01-01 00:05:30+00')<>60 then raise exception 'partial interval clipping wrong';end if;
 if tennis_vote_private.membership_covered_seconds_v1(u,'2026-01-01 00:09:00+00','2026-01-01 00:10:00+00')<>0 then raise exception 'coverage survived cancellation';end if;
 if tennis_vote_private.membership_covered_seconds_v1(u,'2026-01-01 00:10:00+00','2026-01-01 00:00:00+00')<>0 then raise exception 'negative window';end if;
 if tennis_vote_private.membership_covered_seconds_v1('00000000-0000-4000-8000-000000000002','2026-01-01 00:00:00+00','2026-01-01 00:10:00+00')<>600 then raise exception 'indefinite or account isolation wrong';end if;
end $test$;
reset role;
-- Journal updates must follow billing commit/rollback, never outlive a rollback.
savepoint billing_attempt;
update public.premium_memberships set status='active' where user_id='00000000-0000-4000-8000-000000000001';
rollback to billing_attempt;
do $test$ begin
 if (select count(*) from tennis_vote_private.membership_coverage_events_v1)<>7 then raise exception 'rolled-back billing history leaked';end if;
end $test$;
rollback;
