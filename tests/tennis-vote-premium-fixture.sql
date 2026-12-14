-- Synthetic Premium contracts; no production data.
create function auth.uid() returns uuid language sql stable as $uid$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$uid$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated,service_role;
create schema control_center_private;
create table control_center_private.tennis_premium_launch_control_v1(id boolean primary key,unpaused_at timestamptz);
insert into control_center_private.tennis_premium_launch_control_v1 values(true,now());
create table public.premium_memberships(user_id uuid primary key references auth.users(id),plan_code text not null,status text not null,started_at timestamptz not null default now(),current_period_start timestamptz,current_period_end timestamptz,monthly_coin_reward integer default 0);
create table public.tennis_premium_trials_v1(user_id uuid primary key references auth.users(id),started_at timestamptz not null,expires_at timestamptz not null,reserved_for_launch boolean not null default false,check(expires_at=started_at+interval '7 days'));
create table public.billing_transactions(user_id uuid references auth.users(id),kind text,status text);
grant select on public.premium_memberships,public.tennis_premium_trials_v1,public.billing_transactions to service_role;
insert into public.premium_memberships(user_id,plan_code,status,current_period_start,current_period_end,monthly_coin_reward) values
 ('00000000-0000-4000-8000-000000000002','premium','active',now()-interval '5 days',now()+interval '25 days',30);
insert into public.tennis_premium_trials_v1(user_id,started_at,expires_at) values
 ('00000000-0000-4000-8000-000000000004',now()-interval '2 days',now()+interval '5 days');
insert into public.billing_transactions values('00000000-0000-4000-8000-000000000002','premium_invoice','paid');
