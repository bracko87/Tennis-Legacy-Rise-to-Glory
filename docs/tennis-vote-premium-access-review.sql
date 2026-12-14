-- TVC-004 central access candidate; no production execution.
-- Preserve the existing paid and welcome-trial predicates exactly, add earned access.
create or replace function public.has_active_premium_v1()
returns boolean language sql stable security definer set search_path to 'public'
as $access$
 select exists (
    select 1 from public.premium_memberships pm
    where pm.user_id=auth.uid() and pm.plan_code='premium'
      and pm.status='active'
      and (pm.current_period_end is null or pm.current_period_end>now())
  ) or exists (
    select 1 from public.tennis_premium_trials_v1 t
    where t.user_id=auth.uid()
      and not exists(
        select 1 from public.billing_transactions b
        where b.user_id=t.user_id and b.kind='premium_invoice' and b.status='paid'
      )
      and (
        (t.reserved_for_launch and exists (
          select 1 from control_center_private.tennis_premium_launch_control_v1 lc
          where lc.id=true and lc.unpaused_at is null
        ))
        or (not t.reserved_for_launch and t.expires_at>now())
      )
  ) or tennis_vote_private.has_earned_premium(auth.uid());
$access$;
revoke all on function public.has_active_premium_v1() from public,anon;
grant execute on function public.has_active_premium_v1() to authenticated,service_role;
