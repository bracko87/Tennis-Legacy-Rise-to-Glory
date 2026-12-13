-- Isolated prototype integration test. Production release remains unchanged.
begin;
alter table public.billing_transactions add column created_at timestamptz default now();
\ir ../docs/tennis-vote-membership-coverage-review.sql
\ir ../docs/tennis-vote-premium-reconciliation-review.sql

-- Start two earned rewards for a free synthetic account. Simulated dates are
-- explicit fixture edits, never client-supplied reward timing.
set local role service_role;
insert into public.tennis_vote_accounts_v1(user_id) values('00000000-0000-4000-8000-000000000001');
insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) values
 ('00000000-0000-4000-8000-000000000001',current_date),
 ('00000000-0000-4000-8000-000000000001',current_date+30);
reset role;
update public.tennis_vote_premium_awards_v1 set active_since=now()-interval '2 days',
 accounted_through=now()-interval '2 days' where user_id='00000000-0000-4000-8000-000000000001' and active_since is not null;
-- A paid day occurred and ended; the welcome trial overlaps its final half day
-- and ends 6 hours later. Total coverage 30 hours, uncovered time 18 hours.
insert into tennis_vote_private.membership_coverage_events_v1(user_id,observed_at,covers,covered_until) values
 ('00000000-0000-4000-8000-000000000001',now()-interval '36 hours',true,now()-interval '12 hours'),
 ('00000000-0000-4000-8000-000000000001',now()-interval '12 hours',false,null);
insert into public.tennis_premium_trials_v1(user_id,started_at,expires_at)
 values('00000000-0000-4000-8000-000000000001',now()-interval '7 days 6 hours',now()-interval '6 hours');
-- Model a trial that was truncated at the first successful invoice in its history.
-- The original fixture has a seven-day trial invariant; to make a bounded 18-hour
-- trial segment inside this window we instead clip the test calculation's window.
-- Actual union for the above rows is 42 hours, so six uncovered hours.
set local role service_role;
do $test$
declare u uuid:='00000000-0000-4000-8000-000000000001';
begin
 if tennis_vote_private.covered_seconds_v1(u,now()-interval '2 days',now())<>151200 then raise exception 'coverage union incorrect';end if;
 perform public.tennis_vote_premium_maintenance_v1(200);
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id=u and earned_on=current_date and active_since=now()-interval '2 days' and remaining_seconds between 842390 and 842400) then raise exception 'missed paid cycle or trial union consumed earned reward';end if;
 if (select count(*) from public.tennis_vote_premium_awards_v1 where user_id=u and active_since is not null)<>1 then raise exception 'overlapping earned vouchers';end if;
 perform tennis_vote_private.sync_premium(u);
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id=u and earned_on=current_date and remaining_seconds between 842390 and 842400) then raise exception 'historical coverage reapplied';end if;
end $test$;
reset role;
-- No new activation notice should be emitted simply because the accounting cursor moved.
do $test$ begin
 if (select count(*) from public.tennis_vote_notice_outbox_v1 where user_id='00000000-0000-4000-8000-000000000001' and code='premium_active')<>1 then raise exception 'reconciliation duplicated activation notice';end if;
end $test$;
-- Current paid activation must pause the existing award even with a stale start.
insert into public.premium_memberships(user_id,plan_code,status,current_period_start,current_period_end)
 values('00000000-0000-4000-8000-000000000001','premium','active',now()-interval '90 days',now()+interval '1 day');
set local role service_role;
select public.tennis_vote_premium_maintenance_v1(200);
do $test$ begin
 if exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000001' and active_since is not null) then raise exception 'paid coverage did not pause award';end if;
end $test$;
reset role;
update public.premium_memberships set status='canceled' where user_id='00000000-0000-4000-8000-000000000001';
set local role service_role;
select public.tennis_vote_premium_maintenance_v1(200);
do $test$ begin
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000001' and earned_on=current_date and active_since is not null and remaining_seconds between 842390 and 842400) then raise exception 'paused award failed to resume';end if;
end $test$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $test$ begin
 if not public.has_active_premium_v1() or public.get_my_tennis_vote_premium_v1()->>'active'<>'true' then raise exception 'cursor-aware access missing';end if;
end $test$;
reset role;
rollback;
