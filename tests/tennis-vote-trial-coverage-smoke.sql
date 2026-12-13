-- Disposable tests of trial history and bounded retention; rollback all changes.
begin;
alter table public.billing_transactions add column created_at timestamptz default now();
\ir ../docs/tennis-vote-membership-coverage-review.sql
\ir ../docs/tennis-vote-premium-reconciliation-review.sql
\ir ../docs/tennis-vote-trial-coverage-review.sql
do $test$
begin
 if has_table_privilege('authenticated','tennis_vote_private.trial_coverage_events_v1','SELECT')
 or has_table_privilege('service_role','tennis_vote_private.trial_coverage_events_v1','INSERT')
 or has_function_privilege('authenticated','tennis_vote_private.prune_coverage_history_v1(integer)','EXECUTE') then raise exception 'private history exposed';end if;
 if not exists(select 1 from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000004' and covers) then raise exception 'initial trial coverage missing';end if;
end $test$;
-- A historical trial date rewrite must not erase already observed access.
update public.tennis_premium_trials_v1 set started_at=now()-interval '8 days',expires_at=now()-interval '1 day'
 where user_id='00000000-0000-4000-8000-000000000004';
do $test$ begin
 if (select count(*) from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000004')<>2 then raise exception 'trial rewrite not journaled';end if;
 if not exists(select 1 from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000004' and covers and covered_until>now()) then raise exception 'original trial history lost';end if;
end $test$;
-- A paid invoice with an old created_at ends the current trial only at its
-- observed transaction boundary. It must not retroactively revoke history.
insert into public.tennis_premium_trials_v1(user_id,started_at,expires_at)
 values('00000000-0000-4000-8000-000000000001',now(),now()+interval '7 days');
insert into public.billing_transactions(user_id,kind,status,created_at)
 values('00000000-0000-4000-8000-000000000001','premium_invoice','paid',now()-interval '3 days');
do $test$ begin
 if (select count(*) from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000001')<>1 then raise exception 'invoice observation was not deferred';end if;
end $test$;
set constraints tennis_vote_invoice_trial_coverage_v1 immediate;
do $test$ begin
 if (select count(*) from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000001')<>2 then raise exception 'deferred invoice boundary missing';end if;
 if exists(select 1 from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000001' and observed_at<now()) then raise exception 'invoice history was backdated';end if;
end $test$;
savepoint invoice_rollback;
delete from public.billing_transactions where user_id='00000000-0000-4000-8000-000000000001' and kind='premium_invoice';
rollback to invoice_rollback;
do $test$ begin
 if (select count(*) from tennis_vote_private.trial_coverage_events_v1 where user_id='00000000-0000-4000-8000-000000000001')<>2 then raise exception 'rollback leaked coverage event';end if;
end $test$;

-- Explicit deterministic historical fixture: active accounting cursor is
-- three days old. Both streams have prior and subsequent coverage events.
delete from tennis_vote_private.membership_coverage_events_v1;
delete from tennis_vote_private.trial_coverage_events_v1;
set local role service_role;
insert into public.tennis_vote_accounts_v1(user_id) values('00000000-0000-4000-8000-000000000005');
insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) values('00000000-0000-4000-8000-000000000005',current_date);
reset role;
update public.tennis_vote_premium_awards_v1 set active_since=now()-interval '3 days',accounted_through=now()-interval '3 days' where user_id='00000000-0000-4000-8000-000000000005';
insert into tennis_vote_private.membership_coverage_events_v1(user_id,observed_at,covers,covered_until) values
 ('00000000-0000-4000-8000-000000000005',now()-interval '6 days',true,null),
 ('00000000-0000-4000-8000-000000000005',now()-interval '5 days',false,null),
 ('00000000-0000-4000-8000-000000000005',now()-interval '4 days',true,now()-interval '2 days'),
 ('00000000-0000-4000-8000-000000000005',now()-interval '2 days',false,null);
insert into tennis_vote_private.trial_coverage_events_v1(user_id,observed_at,covers,covered_until) values
 ('00000000-0000-4000-8000-000000000005',now()-interval '6 days',false,null),
 ('00000000-0000-4000-8000-000000000005',now()-interval '4 days',true,now()-interval '1 day'),
 ('00000000-0000-4000-8000-000000000005',now()-interval '1 day',false,null);
set local role service_role;
do $test$
declare u uuid:='00000000-0000-4000-8000-000000000005'; before_seconds numeric; n integer;
begin
 before_seconds:=tennis_vote_private.covered_seconds_v1(u,now()-interval '3 days',now());
 if before_seconds<>172800 then raise exception 'coverage union incorrect before cleanup';end if;
 n:=tennis_vote_private.prune_coverage_history_v1(200);
 if n<>3 then raise exception 'wrong retention removal count %',n;end if;
 if tennis_vote_private.covered_seconds_v1(u,now()-interval '3 days',now())<>before_seconds then raise exception 'cleanup changed unsettled entitlement';end if;
 if tennis_vote_private.prune_coverage_history_v1(200)<>0 then raise exception 'cleanup not idempotent';end if;
end $test$;
reset role;
rollback;
