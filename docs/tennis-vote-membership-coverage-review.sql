-- TVC-007 paid-coverage journal prototype, disposable testing only.
-- NOT included in the release candidate yet. No billing/Stripe function changes.
-- Observed transition time is the database clock at the successful row change.
-- The writer deliberately never acquires the voting advisory lock or touches wallets/awards.
create table tennis_vote_private.membership_coverage_events_v1 (
 event_id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 observed_at timestamptz not null default clock_timestamp(),
 covers boolean not null,
 covered_until timestamptz,
 check(covers or covered_until is null)
);
alter table tennis_vote_private.membership_coverage_events_v1 enable row level security;
revoke all on tennis_vote_private.membership_coverage_events_v1 from public,anon,authenticated,service_role;
revoke all on sequence tennis_vote_private.membership_coverage_events_v1_event_id_seq from public,anon,authenticated,service_role;
create index tennis_vote_membership_coverage_lookup_v1 on tennis_vote_private.membership_coverage_events_v1(user_id,observed_at,event_id);

-- Start observing current entitlements at installation, never infer an old
-- activation time from started_at/current_period_start (which can be stale).
insert into tennis_vote_private.membership_coverage_events_v1(user_id,covers,covered_until)
 select user_id,true,current_period_end from public.premium_memberships
 where plan_code='premium' and status='active'
 and (current_period_end is null or current_period_end>clock_timestamp());

create function tennis_vote_private.record_membership_coverage_v1()
returns trigger language plpgsql security definer set search_path='' as $record$
declare
 old_covers boolean:=false;
 new_covers boolean:=false;
 old_end timestamptz;
 new_end timestamptz;
 u uuid;
begin
 if tg_op<>'INSERT' then
   old_covers:=coalesce(old.plan_code='premium' and old.status='active',false);
   if old_covers then old_end:=old.current_period_end;end if;
 end if;
 if tg_op<>'DELETE' then
   new_covers:=coalesce(new.plan_code='premium' and new.status='active',false);
   if new_covers then new_end:=new.current_period_end;end if;
   u:=new.user_id;
 else
   u:=old.user_id;
 end if;
 -- A change of owner is not part of the production membership contract.
 -- Still record the old owner's termination defensively without mutating billing.
 if tg_op='UPDATE' and old.user_id is distinct from new.user_id then
   if old_covers and exists(select 1 from auth.users where id=old.user_id) then
     insert into tennis_vote_private.membership_coverage_events_v1(user_id,covers)
     values(old.user_id,false);
   end if;
   old_covers:=false;old_end:=null;
 end if;
 if old_covers is not distinct from new_covers and old_end is not distinct from new_end then
   return null;
 end if;
 -- Cascading account erasure must not recreate coverage history.
 if not exists(select 1 from auth.users where id=u) then return null;end if;
 insert into tennis_vote_private.membership_coverage_events_v1(user_id,covers,covered_until)
 values(u,new_covers,new_end);
 return null;
end
$record$;
revoke all on function tennis_vote_private.record_membership_coverage_v1() from public,anon,authenticated,service_role;
create trigger tennis_vote_membership_coverage_v1
 after insert or update of user_id,plan_code,status,current_period_end or delete
 on public.premium_memberships for each row
 execute function tennis_vote_private.record_membership_coverage_v1();

-- A private read-only helper calculates the disjoint paid/referral coverage
-- inside a requested window, including a complete on/off cycle between cron runs.
-- Rows are ordered by timestamp and identity, so multiple same-time events
-- cannot double count; finite periods end even when no cancellation arrives.
create function tennis_vote_private.membership_covered_seconds_v1(p_user uuid,p_from timestamptz,p_to timestamptz)
returns numeric language sql stable security definer set search_path='' as $coverage$
 with ordered as (
  select observed_at,covers,covered_until,
   lead(observed_at) over(order by observed_at,event_id) next_at
  from tennis_vote_private.membership_coverage_events_v1
  where user_id=p_user and observed_at<=p_to
 ), clipped as (
  select greatest(p_from,observed_at) lo,
   least(p_to,coalesce(next_at,p_to),coalesce(covered_until,p_to)) hi
  from ordered where covers
 )
 select case when p_user is null or p_from is null or p_to is null or p_to<=p_from then 0::numeric
 else coalesce((select sum(extract(epoch from hi-lo)) from clipped where hi>lo),0::numeric) end;
$coverage$;
revoke all on function tennis_vote_private.membership_covered_seconds_v1(uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function tennis_vote_private.membership_covered_seconds_v1(uuid,timestamptz,timestamptz) to service_role;
-- Do not wire into sync_premium until reconciliation has a proved commit-race
-- strategy, trial overlap union, expiry recovery, cleanup and concurrent tests.
