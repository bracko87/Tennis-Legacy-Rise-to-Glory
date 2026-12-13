-- TVC-007 trial history and retention review candidate. Disposable fixtures only.
-- Requires membership coverage and cursor reconciliation prototypes.
-- No changes to original billing, referral or trial functions.
create table tennis_vote_private.trial_coverage_events_v1 (
 event_id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 observed_at timestamptz not null default clock_timestamp(),
 covers boolean not null,
 covered_until timestamptz,
 check(covers or covered_until is null)
);
alter table tennis_vote_private.trial_coverage_events_v1 enable row level security;
revoke all on tennis_vote_private.trial_coverage_events_v1 from public,anon,authenticated,service_role;
revoke all on sequence tennis_vote_private.trial_coverage_events_v1_event_id_seq from public,anon,authenticated,service_role;
create index tennis_vote_trial_coverage_lookup_v1 on tennis_vote_private.trial_coverage_events_v1(user_id,observed_at,event_id);

-- Store the effective entitlement as observed at a serialized write boundary.
-- Never reinterpret older coverage using a newly edited trial date or a
-- subsequently inserted invoice whose created_at predates its transaction.
create function tennis_vote_private.snapshot_trial_coverage_v1(p_user uuid)
returns void language plpgsql security definer set search_path='' as $snapshot$
declare v_now timestamptz; v_covers boolean:=false; v_until timestamptz;
 prior tennis_vote_private.trial_coverage_events_v1%rowtype;
begin
 if p_user is null then return;end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||p_user::text,0));
 if not exists(select 1 from auth.users where id=p_user) then return;end if;
 v_now:=clock_timestamp();
 select true,case when t.reserved_for_launch then null else t.expires_at end
 into v_covers,v_until
 from public.tennis_premium_trials_v1 t
 where t.user_id=p_user
 and not exists(select 1 from public.billing_transactions b where b.user_id=p_user
   and b.kind='premium_invoice' and b.status='paid')
 and ((t.reserved_for_launch and exists(select 1 from control_center_private.tennis_premium_launch_control_v1 c where c.id and c.unpaused_at is null))
 or (not t.reserved_for_launch and t.expires_at>v_now));
 v_covers:=coalesce(v_covers,false);
 select * into prior from tennis_vote_private.trial_coverage_events_v1
 where user_id=p_user order by observed_at desc,event_id desc limit 1;
 if found and prior.covers is not distinct from v_covers and prior.covered_until is not distinct from v_until then return;end if;
 if not found and not v_covers then return;end if;
 insert into tennis_vote_private.trial_coverage_events_v1(user_id,observed_at,covers,covered_until)
 values(p_user,v_now,v_covers,v_until);
end
$snapshot$;
revoke all on function tennis_vote_private.snapshot_trial_coverage_v1(uuid) from public,anon,authenticated,service_role;

create function tennis_vote_private.record_trial_coverage_v1()
returns trigger language plpgsql security definer set search_path='' as $trial$
begin
 if tg_op='UPDATE' and old.user_id is distinct from new.user_id then
   -- Lock affected identities in a deterministic order.
   perform tennis_vote_private.snapshot_trial_coverage_v1(least(old.user_id,new.user_id));
   perform tennis_vote_private.snapshot_trial_coverage_v1(greatest(old.user_id,new.user_id));
 elsif tg_op='DELETE' then
   perform tennis_vote_private.snapshot_trial_coverage_v1(old.user_id);
 else
   perform tennis_vote_private.snapshot_trial_coverage_v1(new.user_id);
 end if;
 return null;
end
$trial$;
revoke all on function tennis_vote_private.record_trial_coverage_v1() from public,anon,authenticated,service_role;
create trigger tennis_vote_trial_coverage_v1 after insert or update of user_id,started_at,expires_at,reserved_for_launch or delete
 on public.tennis_premium_trials_v1 for each row execute function tennis_vote_private.record_trial_coverage_v1();

-- A paid invoice is an independent condition of trial access. Defer the
-- observation to transaction completion: Stripe writes its wallet and
-- membership before this boundary. Do not lock coverage at invoice insertion.
-- Existing writers must never force this constraint trigger to IMMEDIATE.
create function tennis_vote_private.record_invoice_trial_coverage_v1()
returns trigger language plpgsql security definer set search_path='' as $invoice$
declare old_user uuid; new_user uuid;
begin
 if tg_op<>'INSERT' then
  if old.kind='premium_invoice' and old.status='paid' then old_user:=old.user_id;end if;
 end if;
 if tg_op<>'DELETE' then
  if new.kind='premium_invoice' and new.status='paid' then new_user:=new.user_id;end if;
 end if;
 if old_user is not null and new_user is not null and old_user<>new_user then
  perform tennis_vote_private.snapshot_trial_coverage_v1(least(old_user,new_user));
  perform tennis_vote_private.snapshot_trial_coverage_v1(greatest(old_user,new_user));
 elsif coalesce(old_user,new_user) is not null then
  perform tennis_vote_private.snapshot_trial_coverage_v1(coalesce(old_user,new_user));
 end if;
 return null;
end
$invoice$;
revoke all on function tennis_vote_private.record_invoice_trial_coverage_v1() from public,anon,authenticated,service_role;
create constraint trigger tennis_vote_invoice_trial_coverage_v1
 after insert or update or delete on public.billing_transactions
 deferrable initially deferred for each row execute function tennis_vote_private.record_invoice_trial_coverage_v1();

-- Seed only existing trial state; earned awards begin after initial installation.
-- The launch gate must be verified open before this candidate is integrated:
-- a future global gate change without per-trial writes needs a separate journal.
do $seed$
declare u uuid;
begin
 for u in select user_id from public.tennis_premium_trials_v1 order by user_id loop
  perform tennis_vote_private.snapshot_trial_coverage_v1(u);
 end loop;
end
$seed$;

create or replace function tennis_vote_private.covered_seconds_v1(p_user uuid,p_from timestamptz,p_to timestamptz)
returns numeric language sql stable security definer set search_path='' as $union$
 with events as (
  select 1 stream,event_id,observed_at,covers,covered_until
  from tennis_vote_private.membership_coverage_events_v1 where user_id=p_user and observed_at<=p_to
  union all
  select 2 stream,event_id,observed_at,covers,covered_until
  from tennis_vote_private.trial_coverage_events_v1 where user_id=p_user and observed_at<=p_to
 ), ordered as (
  select *,lead(observed_at) over(partition by stream order by observed_at,event_id) next_at from events
 ), bounds as (
  select greatest(p_from,observed_at) lo,least(p_to,coalesce(next_at,p_to),coalesce(covered_until,p_to)) hi
  from ordered where covers
 ), merged as (
  select range_agg(case when hi>lo then tstzrange(lo,hi,'[)') else null end) ranges from bounds
 )
 select case when p_user is null or p_from is null or p_to is null or p_to<=p_from then 0::numeric
 else coalesce((select sum(extract(epoch from upper(r)-lower(r))) from merged cross join lateral unnest(ranges) r),0::numeric) end;
$union$;

-- Retain the most recent event at/before the oldest unreconciled award cursor
-- for EACH stream. Never remove events after that boundary. Queued awards
-- have no history dependency until they activate. Preserve a recent one-day
-- buffer for operational diagnostics. Process bounded batches; never wait on
-- either voting or coverage locks. No user-facing access to private history.
create function tennis_vote_private.prune_coverage_history_v1(p_limit integer default 200)
returns integer language plpgsql security definer set search_path='' as $prune$
declare u uuid; cutoff timestamptz; n integer; total integer:=0;
begin
 for u in
  with cursors as (
   select user_id,min(accounted_through) boundary from public.tennis_vote_premium_awards_v1
   where active_since is not null group by user_id
  ), old_events as (
   select e.user_id,1 stream from tennis_vote_private.membership_coverage_events_v1 e left join cursors c on c.user_id=e.user_id
   where e.observed_at<least(clock_timestamp()-interval '1 day',coalesce(c.boundary,clock_timestamp()))
   union all
   select e.user_id,2 stream from tennis_vote_private.trial_coverage_events_v1 e left join cursors c on c.user_id=e.user_id
   where e.observed_at<least(clock_timestamp()-interval '1 day',coalesce(c.boundary,clock_timestamp()))
  )
  select distinct user_id from old_events group by user_id,stream having count(*)>1
  order by user_id limit greatest(1,least(coalesce(p_limit,200),500))
 loop
  if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then continue;end if;
  if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-coverage-v1:'||u::text,0)) then continue;end if;
  select least(clock_timestamp()-interval '1 day',coalesce(min(accounted_through),clock_timestamp()))
  into cutoff from public.tennis_vote_premium_awards_v1 where user_id=u and active_since is not null;
  delete from tennis_vote_private.membership_coverage_events_v1 e
   where e.user_id=u and e.observed_at<cutoff and e.event_id<>(select event_id
    from tennis_vote_private.membership_coverage_events_v1 where user_id=u and observed_at<cutoff order by observed_at desc,event_id desc limit 1);
  get diagnostics n=row_count;total:=total+n;
  delete from tennis_vote_private.trial_coverage_events_v1 e
   where e.user_id=u and e.observed_at<cutoff and e.event_id<>(select event_id
    from tennis_vote_private.trial_coverage_events_v1 where user_id=u and observed_at<cutoff order by observed_at desc,event_id desc limit 1);
  get diagnostics n=row_count;total:=total+n;
 end loop;
 return total;
end
$prune$;
revoke all on function tennis_vote_private.prune_coverage_history_v1(integer) from public,anon,authenticated;
grant execute on function tennis_vote_private.prune_coverage_history_v1(integer) to service_role;
-- Still review-only. Prove deferred invoice ordering, rollback and concurrent
-- trial/billing mutations before incorporating in release SQL or scheduling cleanup.
