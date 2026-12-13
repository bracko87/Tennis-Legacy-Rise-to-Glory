-- TVC-004 review candidate: apply after tennis-vote-engine-review.sql in disposable CI only.
-- Earned access is separate from billing, referral membership and the welcome trial.
alter table public.tennis_vote_premium_awards_v1
 add column remaining_seconds numeric(15,6) not null default 864000,
 add column active_since timestamptz,
 add column finished_at timestamptz,
 add constraint tennis_vote_award_remaining_v1 check(remaining_seconds between 0 and 864000),
 add constraint tennis_vote_award_state_v1 check(
  (remaining_seconds=0 and finished_at is not null and active_since is null)
  or (remaining_seconds>0 and finished_at is null));
create unique index tennis_vote_one_active_award_v1
 on public.tennis_vote_premium_awards_v1(user_id) where active_since is not null;
create index tennis_vote_unfinished_award_v1
 on public.tennis_vote_premium_awards_v1(user_id,earned_on) where finished_at is null;

-- The service role cannot see launch-control records directly. Return only the
-- start of the existing entitlement that blocks use of an earned voucher.
create function tennis_vote_private.premium_block_start(p_user uuid,p_now timestamptz)
returns timestamptz language sql stable security definer set search_path='' as $block$
 select min(b.starts_at) from (
  select coalesce(pm.current_period_start,pm.started_at,p_now) starts_at
    from public.premium_memberships pm where pm.user_id=p_user
    and pm.plan_code='premium' and pm.status='active'
    and (pm.current_period_end is null or pm.current_period_end>p_now)
  union all
  select case when t.reserved_for_launch then p_now else t.started_at end
    from public.tennis_premium_trials_v1 t where t.user_id=p_user
    and not exists(select 1 from public.billing_transactions b where b.user_id=p_user
      and b.kind='premium_invoice' and b.status='paid')
    and ((t.reserved_for_launch and exists(
      select 1 from control_center_private.tennis_premium_launch_control_v1 lc where lc.id and lc.unpaused_at is null))
      or (not t.reserved_for_launch and t.expires_at>p_now))
 ) b;
$block$;
revoke all on function tennis_vote_private.premium_block_start(uuid,timestamptz) from public,anon,authenticated;
grant execute on function tennis_vote_private.premium_block_start(uuid,timestamptz) to service_role;

-- Read-only predicate. Earned access survives disabling new challenge enrollment.
create function tennis_vote_private.has_earned_premium(p_user uuid)
returns boolean language sql stable security invoker set search_path='' as $access$
 select exists(select 1 from public.tennis_vote_premium_awards_v1 a
   where a.user_id=p_user and a.active_since is not null and a.active_since<=now()
   and a.active_since+make_interval(secs=>a.remaining_seconds::double precision)>now());
$access$;
revoke all on function tennis_vote_private.has_earned_premium(uuid) from public,anon,authenticated;
grant execute on function tennis_vote_private.has_earned_premium(uuid) to service_role;

-- One award at a time; each earned 10-day block has its own durable identity.
-- Queue while a membership or the original welcome trial provides access.
-- Pause an active award on reconciliation if a paid upgrade has started.
-- Delayed reconciliation never backdates a newly started queued voucher.
create function tennis_vote_private.sync_premium(p_user uuid)
returns void language plpgsql security invoker set search_path='' as $sync$
declare
 v_now timestamptz;
 v_block timestamptz;
 a public.tennis_vote_premium_awards_v1%rowtype;
 v_left numeric(15,6);
begin
 if p_user is null then return; end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0));
 v_now:=clock_timestamp();
 if not tennis_vote_private.is_eligible(p_user) then return; end if;
 v_block:=tennis_vote_private.premium_block_start(p_user,v_now);
 select * into a from public.tennis_vote_premium_awards_v1
   where user_id=p_user and active_since is not null for update;
 if found then
   -- Stop at the paid period start if it overlaps the award; clamp to the
   -- actual active window. No credit is lost while the user is already covered.
   v_left:=greatest(0,a.remaining_seconds-greatest(0,extract(epoch from
      (least(v_now,coalesce(v_block,v_now))-a.active_since))));
   if v_left=0 or v_block is not null then
     update public.tennis_vote_premium_awards_v1 set remaining_seconds=v_left,
       active_since=null,finished_at=case when v_left=0 then v_now else null end
       where user_id=p_user and earned_on=a.earned_on;
   else
     return;
   end if;
 end if;
 if v_block is not null then return; end if;
 select * into a from public.tennis_vote_premium_awards_v1
 where user_id=p_user and finished_at is null and active_since is null
 order by earned_on limit 1 for update;
 if found then
   update public.tennis_vote_premium_awards_v1 set active_since=v_now
   where user_id=p_user and earned_on=a.earned_on;
 end if;
end
$sync$;
revoke all on function tennis_vote_private.sync_premium(uuid) from public,anon,authenticated;
grant execute on function tennis_vote_private.sync_premium(uuid) to service_role;

create function tennis_vote_private.on_premium_award()
returns trigger language plpgsql security invoker set search_path='' as $trigger$
begin
 perform tennis_vote_private.sync_premium(new.user_id);
 return new;
end
$trigger$;
revoke all on function tennis_vote_private.on_premium_award() from public,anon,authenticated;
grant execute on function tennis_vote_private.on_premium_award() to service_role;
create trigger tennis_vote_award_activate_v1 after insert on public.tennis_vote_premium_awards_v1
 for each row execute function tennis_vote_private.on_premium_award();

-- Service-only maintenance entry point; TVC-005 installs a scheduled caller.
-- Also callable by the verified Edge endpoint for the current account.
create function public.tennis_vote_sync_premium_v1(p_user uuid)
returns void language sql security invoker set search_path='' as $one$
 select tennis_vote_private.sync_premium(p_user);
$one$;
revoke all on function public.tennis_vote_sync_premium_v1(uuid) from public,anon,authenticated;
grant execute on function public.tennis_vote_sync_premium_v1(uuid) to service_role;

create function public.tennis_vote_premium_maintenance_v1(p_limit integer default 200)
returns integer language plpgsql security invoker set search_path='' as $maint$
declare
 u uuid;
 v_count integer:=0;
 v_now timestamptz:=clock_timestamp();
begin
 for u in
  select distinct a.user_id from public.tennis_vote_premium_awards_v1 a
   where a.finished_at is null and tennis_vote_private.is_eligible(a.user_id)
   and ((a.active_since is not null and (
      a.active_since+make_interval(secs=>a.remaining_seconds::double precision)<=v_now
      or tennis_vote_private.premium_block_start(a.user_id,v_now) is not null))
    or (a.active_since is null
      and tennis_vote_private.premium_block_start(a.user_id,v_now) is null
      and not exists(select 1 from public.tennis_vote_premium_awards_v1 current
          where current.user_id=a.user_id and current.active_since is not null)))
   order by a.user_id limit greatest(1,least(coalesce(p_limit,200),500))
 loop
   perform tennis_vote_private.sync_premium(u);
   v_count:=v_count+1;
 end loop;
 return v_count;
end
$maint$;
revoke all on function public.tennis_vote_premium_maintenance_v1(integer) from public,anon,authenticated;
grant execute on function public.tennis_vote_premium_maintenance_v1(integer) to service_role;

-- Own-account read access only, never a client write or client-selected user ID.
grant select on public.tennis_vote_premium_awards_v1 to authenticated;
create policy tennis_vote_award_read_own_v1 on public.tennis_vote_premium_awards_v1
 for select to authenticated using ((select auth.uid())=user_id);
create function public.get_my_tennis_vote_premium_v1()
returns jsonb language sql stable security invoker set search_path='' as $status$
 select jsonb_build_object(
   'active',coalesce(bool_or(a.active_since<=now() and
       a.active_since+make_interval(secs=>a.remaining_seconds::double precision)>now()),false),
   'started_at',max(a.active_since) filter(where a.active_since+make_interval(secs=>a.remaining_seconds::double precision)>now()),
   'expires_at',max(a.active_since+make_interval(secs=>a.remaining_seconds::double precision)) filter(where a.active_since is not null and a.active_since+make_interval(secs=>a.remaining_seconds::double precision)>now()),
   'queued_seconds',coalesce(sum(a.remaining_seconds) filter(where a.active_since is null and a.finished_at is null),0)
 ) from public.tennis_vote_premium_awards_v1 a where a.user_id=(select auth.uid());
$status$;
revoke all on function public.get_my_tennis_vote_premium_v1() from public,anon,authenticated;
grant execute on function public.get_my_tennis_vote_premium_v1() to authenticated;
