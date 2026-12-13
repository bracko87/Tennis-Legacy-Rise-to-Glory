-- TVC-007 isolated reconciliation candidate, NOT in generated release SQL.
-- Requires membership coverage journal. Before release, award creation must follow
-- wallet settlement (the previous engine inserts the day-30 award first).
-- No additional history writes from Stripe, no replacement of billing functions.
create or replace function tennis_vote_private.record_membership_coverage_v1()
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
 -- Serialize the history boundary with reconciliation, not with voting or wallet locks.
 if tg_op='UPDATE' and old.user_id is distinct from new.user_id then
   perform pg_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||least(old.user_id::text,new.user_id::text),0));
   perform pg_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||greatest(old.user_id::text,new.user_id::text),0));
 else
   perform pg_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||u::text,0));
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

alter table public.tennis_vote_premium_awards_v1 add column accounted_through timestamptz;
update public.tennis_vote_premium_awards_v1 set accounted_through=active_since where active_since is not null;
alter table public.tennis_vote_premium_awards_v1 add constraint tennis_vote_accounting_cursor_v1
 check((active_since is null and accounted_through is null) or
       (active_since is not null and accounted_through is not null and accounted_through>=active_since));

-- Clip both paid coverage history and the original non-reserved trial to
-- the accounting window, union them, and count each covered instant once.
-- The trial row and first paid invoice date are existing authoritative data;
-- historical trial rewrites / invoice commit races are a separate acceptance gate.
create function tennis_vote_private.covered_seconds_v1(p_user uuid,p_from timestamptz,p_to timestamptz)
returns numeric language sql stable security definer set search_path='' as $union$
 with ordered as (
  select observed_at,covers,covered_until,lead(observed_at) over(order by observed_at,event_id) next_at
  from tennis_vote_private.membership_coverage_events_v1 where user_id=p_user and observed_at<=p_to
 ), bounds as (
  select greatest(p_from,observed_at) lo,least(p_to,coalesce(next_at,p_to),coalesce(covered_until,p_to)) hi
  from ordered where covers
  union all
  select greatest(p_from,t.started_at),least(p_to,t.expires_at,coalesce((
    select min(b.created_at) from public.billing_transactions b where b.user_id=p_user
      and b.kind='premium_invoice' and b.status='paid'
  ),p_to))
  from public.tennis_premium_trials_v1 t where t.user_id=p_user and not t.reserved_for_launch
 ), merged as (
  select range_agg(case when hi>lo then tstzrange(lo,hi,'[)') else null end) ranges from bounds
 )
 select case when p_user is null or p_from is null or p_to is null or p_to<=p_from then 0::numeric
 else coalesce((select sum(extract(epoch from upper(r)-lower(r))) from merged cross join lateral unnest(ranges) r),0::numeric) end;
$union$;
revoke all on function tennis_vote_private.covered_seconds_v1(uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function tennis_vote_private.covered_seconds_v1(uuid,timestamptz,timestamptz) to service_role;

-- Only the committed paid-history writer and this reconciliation take the
-- coverage lock. Reconciliation never waits on either advisory lock.
-- This candidate is not yet a replacement for the release's award trigger.
create or replace function tennis_vote_private.sync_premium(p_user uuid)
returns void language plpgsql security invoker set search_path='' as $sync$
declare
 v_now timestamptz; v_block timestamptz; v_left numeric(15,6);
 a public.tennis_vote_premium_awards_v1%rowtype;
begin
 if p_user is null then return;end if;
 if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0)) then return;end if;
 if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||p_user::text,0)) then return;end if;
 v_now:=clock_timestamp();
 if not tennis_vote_private.is_eligible(p_user) then return;end if;
 v_block:=tennis_vote_private.premium_block_start(p_user,v_now);
 select * into a from public.tennis_vote_premium_awards_v1
  where user_id=p_user and active_since is not null for update;
 if found then
   v_left:=greatest(0,a.remaining_seconds-greatest(0,extract(epoch from v_now-a.accounted_through)
      -tennis_vote_private.covered_seconds_v1(p_user,a.accounted_through,v_now)));
   if v_left=0 or v_block is not null then
     update public.tennis_vote_premium_awards_v1 set remaining_seconds=v_left,
       active_since=null,accounted_through=null,finished_at=case when v_left=0 then v_now else null end
       where user_id=p_user and earned_on=a.earned_on;
   else
     -- Keep the activation identity unchanged: a reconciliation is not a new
     -- award and must not emit a duplicate Premium-activated notice.
     update public.tennis_vote_premium_awards_v1 set remaining_seconds=v_left,accounted_through=v_now
       where user_id=p_user and earned_on=a.earned_on;
     return;
   end if;
 end if;
 if v_block is not null then return;end if;
 select * into a from public.tennis_vote_premium_awards_v1 where user_id=p_user
  and finished_at is null and active_since is null order by earned_on limit 1 for update;
 if found then
   update public.tennis_vote_premium_awards_v1 set active_since=v_now,accounted_through=v_now
    where user_id=p_user and earned_on=a.earned_on;
 end if;
end
$sync$;
create or replace function tennis_vote_private.has_earned_premium(p_user uuid)
returns boolean language sql stable security invoker set search_path='' as $access$
 select exists(select 1 from public.tennis_vote_premium_awards_v1 a
   where a.user_id=p_user and a.active_since is not null and a.active_since<=clock_timestamp()
   and a.accounted_through+make_interval(secs=>a.remaining_seconds::double precision)>clock_timestamp());
$access$;

create or replace function public.get_my_tennis_vote_premium_v1()
returns jsonb language sql stable security invoker set search_path='' as $status$
 select jsonb_build_object(
   'active',coalesce(bool_or(a.active_since<=clock_timestamp() and
       a.accounted_through+make_interval(secs=>a.remaining_seconds::double precision)>clock_timestamp()),false),
   'started_at',max(a.active_since) filter(where a.accounted_through+make_interval(secs=>a.remaining_seconds::double precision)>clock_timestamp()),
   'expires_at',max(a.accounted_through+make_interval(secs=>a.remaining_seconds::double precision)) filter(where a.active_since is not null and a.accounted_through+make_interval(secs=>a.remaining_seconds::double precision)>clock_timestamp()),
   'queued_seconds',coalesce(sum(a.remaining_seconds) filter(where a.active_since is null and a.finished_at is null),0)
 ) from public.tennis_vote_premium_awards_v1 a where a.user_id=(select auth.uid());
$status$;

-- Reconcile even if an entire paid cycle ended between two runs.
-- A skipped/busy account does not wait on a billing transaction.
create or replace function public.tennis_vote_premium_maintenance_v1(p_limit integer default 200)
returns integer language plpgsql security invoker set search_path='' as $maint$
declare u uuid; v_count integer:=0; v_now timestamptz:=clock_timestamp();
begin
 for u in select distinct a.user_id from public.tennis_vote_premium_awards_v1 a
 where a.finished_at is null and tennis_vote_private.is_eligible(a.user_id)
 and ((a.active_since is not null and (
    a.accounted_through+make_interval(secs=>a.remaining_seconds::double precision)<=v_now
    or tennis_vote_private.premium_block_start(a.user_id,v_now) is not null
    or tennis_vote_private.covered_seconds_v1(a.user_id,a.accounted_through,v_now)>0))
  or (a.active_since is null and tennis_vote_private.premium_block_start(a.user_id,v_now) is null
    and not exists(select 1 from public.tennis_vote_premium_awards_v1 current
      where current.user_id=a.user_id and current.active_since is not null)))
 order by a.user_id limit greatest(1,least(coalesce(p_limit,200),500))
 loop
   if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0))
      and pg_try_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||u::text,0)) then
     perform tennis_vote_private.sync_premium(u);v_count:=v_count+1;
   end if;
 end loop;
 return v_count;
end
$maint$;
