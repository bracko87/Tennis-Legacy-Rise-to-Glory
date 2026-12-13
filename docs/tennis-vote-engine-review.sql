-- TVC-003 review candidate. NOT a production migration. Apply only to disposable fixtures.
-- No live rollout until provider eligibility, Premium and notifications are integrated.
create table public.tennis_vote_rollout_v1 (
 id boolean primary key default true check(id),
 enabled boolean not null default false
);
insert into public.tennis_vote_rollout_v1(id) values(true);
create table public.tennis_vote_providers_v1 (
 provider text primary key,
 required boolean not null,
 enabled boolean not null default false,
 policy_evidence text,
 check(not enabled or nullif(btrim(policy_evidence),'') is not null)
);
insert into public.tennis_vote_providers_v1(provider,required) values
 ('vote4us',true),('webgamejp',true),('browsergamestop',true),
 ('browsermmorpg',true),('arena_top100',true),('browsergameradar',true),
 ('onlinesportmanagers',false),('webgamecharts',false);
create table public.tennis_vote_accounts_v1 (
 user_id uuid primary key references auth.users(id) on delete cascade,
 enrolled_at timestamptz not null default now(),
 suspended boolean not null default false,
 cycle integer not null default 0 check(cycle between 0 and 6),
 streak integer not null default 0 check(streak between 0 and 29),
 pending_coins integer not null default 0 check(pending_coins in (0,3,6)),
 monthly_paid integer not null default 0 check(monthly_paid in (0,10,20,30,40)),
 last_completed date
);
create table public.tennis_vote_intents_v1 (
 token uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.tennis_vote_accounts_v1(user_id) on delete cascade,
 provider text not null references public.tennis_vote_providers_v1(provider),
 started_at timestamptz not null,
 claimed_at timestamptz,
 unique(user_id,provider)
);
create table public.tennis_vote_events_v1 (
 user_id uuid not null references public.tennis_vote_accounts_v1(user_id) on delete cascade,
 provider text not null references public.tennis_vote_providers_v1(provider),
 vote_day date not null,
 confirmed_at timestamptz not null,
 token uuid not null unique,
 primary key(user_id,provider,vote_day)
);
create table public.tennis_vote_optional_v1 (
 user_id uuid primary key references public.tennis_vote_accounts_v1(user_id) on delete cascade,
 confirmed_at timestamptz not null
);
-- Durable handoff only. TVC-004 must implement entitlement activation.
create table public.tennis_vote_premium_awards_v1 (
 user_id uuid not null references public.tennis_vote_accounts_v1(user_id) on delete cascade,
 earned_on date not null,
 days integer not null default 10 check(days=10),
 primary key(user_id,earned_on)
);
create unique index tennis_vote_coin_reference_v1 on public.coin_ledger(reference_id)
 where reference_id like 'tennis-vote:v1:%';

do $permissions$
declare t text;
begin
 foreach t in array array['tennis_vote_rollout_v1','tennis_vote_providers_v1','tennis_vote_accounts_v1','tennis_vote_intents_v1','tennis_vote_events_v1','tennis_vote_optional_v1','tennis_vote_premium_awards_v1'] loop
   execute format('alter table public.%I enable row level security',t);
   execute format('revoke all on public.%I from public, anon, authenticated',t);
   execute format('grant select,insert,update,delete on public.%I to service_role',t);
 end loop;
end $permissions$;

-- Only the server role may use this narrow boolean helper. No auth.users grant.
create schema tennis_vote_private;
revoke all on schema tennis_vote_private from public,anon,authenticated;
grant usage on schema tennis_vote_private to service_role;
create function tennis_vote_private.is_eligible(p_user uuid)
returns boolean language sql stable security definer set search_path='' as $eligible$
 select exists(select 1 from auth.users u where u.id=p_user and not coalesce(u.is_anonymous,false)
 and u.email_confirmed_at is not null and u.deleted_at is null and nullif(btrim(u.email),'') is not null)
 and exists(select 1 from public.players p where p.owner_user_id=p_user and p.player_type='human');
$eligible$;
revoke all on function tennis_vote_private.is_eligible(uuid) from public,anon,authenticated;
grant execute on function tennis_vote_private.is_eligible(uuid) to service_role;

create function public.tennis_vote_action_v1(p_user uuid,p_action text,p_provider text default null,p_token uuid default null,p_confirmed boolean default false)
returns jsonb language plpgsql security invoker set search_path='' as $fn$
declare
 v_now timestamptz:=clock_timestamp();
 v_day date:=(v_now at time zone 'UTC')::date;
 a public.tennis_vote_accounts_v1%rowtype;
 i public.tennis_vote_intents_v1%rowtype;
 v_optional timestamptz;
 v_cycle integer;
 v_streak integer;
 v_pending integer;
 v_monthly integer;
 v_paid integer:=0;
 v_balance bigint;
 v_result text:='ok';
 v_reference text;
begin
 if p_action is null or p_action not in ('status','enroll','start','claim') then raise exception 'unsupported action'; end if;
 if not tennis_vote_private.is_eligible(p_user) then
   return jsonb_build_object('status','ineligible');
 end if;
 -- Lock rollout and roster against concurrent administrative changes.
 perform 1 from public.tennis_vote_rollout_v1 where id for share;
 perform 1 from public.tennis_vote_providers_v1 order by provider for share;
 if not exists(select 1 from public.tennis_vote_rollout_v1 where id and enabled)
   or (select count(*) from public.tennis_vote_providers_v1 where required)<>6
   or exists(select 1 from public.tennis_vote_providers_v1 where required and not enabled) then
   return jsonb_build_object('status','disabled');
 end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0));
 -- Refresh time AFTER the per-account lock, including the UTC day.
 v_now:=clock_timestamp(); v_day:=(v_now at time zone 'UTC')::date;
 if p_action='enroll' and p_confirmed is true then
   insert into public.tennis_vote_accounts_v1(user_id) values(p_user) on conflict do nothing;
 end if;
 select * into a from public.tennis_vote_accounts_v1 where user_id=p_user for update;
 if not found then return jsonb_build_object('status','ok','enrolled',false,'serverNow',v_now,'enabledProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where enabled),'[]'::jsonb)); end if;
 if a.suspended then return jsonb_build_object('status','suspended','enrolled',true); end if;
 if a.last_completed<v_day-1 then
   update public.tennis_vote_accounts_v1 set cycle=0,streak=0,pending_coins=0,monthly_paid=0,last_completed=null
   where user_id=p_user returning * into a;
 end if;
 select confirmed_at into v_optional from public.tennis_vote_optional_v1 where user_id=p_user;
 if p_action in ('start','claim') then
   if p_provider is null or not exists(select 1 from public.tennis_vote_providers_v1 where provider=p_provider and enabled and (required or provider='onlinesportmanagers')) then
     return jsonb_build_object('status','provider_disabled');
   end if;
   if (p_provider='onlinesportmanagers' and v_optional+interval '120 hours'>v_now)
     or exists(select 1 from public.tennis_vote_events_v1 where user_id=p_user and provider=p_provider and vote_day=v_day) then
     return jsonb_build_object('status','duplicate');
   end if;
   select * into i from public.tennis_vote_intents_v1 where user_id=p_user and provider=p_provider;
   if p_action='start' then
     if i.token is null or i.claimed_at is not null or i.started_at+interval '30 minutes'<=v_now
       or (p_provider<>'onlinesportmanagers' and (i.started_at at time zone 'UTC')::date<>v_day) then
       insert into public.tennis_vote_intents_v1(user_id,provider,started_at) values(p_user,p_provider,v_now)
       on conflict(user_id,provider) do update set token=gen_random_uuid(),started_at=excluded.started_at,claimed_at=null
       returning * into i;
     end if;
     return jsonb_build_object('status','started','serverNow',v_now,'token',i.token,'claim_after',i.started_at+interval '30 seconds','expires_at',i.started_at+interval '30 minutes');
   end if;
   if p_confirmed is not true or p_token is null or i.token is distinct from p_token or i.claimed_at is not null then
     return jsonb_build_object('status','invalid_intent');
   end if;
   if v_now<i.started_at+interval '30 seconds' then return jsonb_build_object('status','too_early'); end if;
   if v_now>=i.started_at+interval '30 minutes' or (p_provider<>'onlinesportmanagers' and (i.started_at at time zone 'UTC')::date<>v_day) then
     return jsonb_build_object('status','expired');
   end if;
   update public.tennis_vote_intents_v1 set claimed_at=v_now where token=i.token;
   if p_provider='onlinesportmanagers' then
     insert into public.tennis_vote_optional_v1(user_id,confirmed_at) values(p_user,v_now)
     on conflict(user_id) do update set confirmed_at=excluded.confirmed_at;
     v_optional:=v_now;
   else
     insert into public.tennis_vote_events_v1(user_id,provider,vote_day,confirmed_at,token)
     values(p_user,p_provider,v_day,v_now,i.token);
     if a.last_completed is distinct from v_day and not exists(
       select 1 from public.tennis_vote_providers_v1 p where p.required
       and not exists(select 1 from public.tennis_vote_events_v1 e where e.user_id=p_user and e.provider=p.provider and e.vote_day=v_day)
     ) then
       v_cycle:=a.cycle+1; v_streak:=a.streak+1;
       v_pending:=a.pending_coins+case when v_cycle in(2,4) then 3 when v_cycle=7 then 4 else 0 end;
       v_monthly:=a.monthly_paid;
       if v_cycle=7 then v_paid:=v_pending;v_pending:=0;v_cycle:=0; end if;
       if v_streak=30 then
         v_paid:=45-v_monthly;v_pending:=0;v_cycle:=0;v_streak:=0;
       end if;
       if v_paid>0 then
         v_reference:='tennis-vote:v1:'||p_user::text||':'||v_day::text;
         insert into public.user_wallets(user_id) values(p_user) on conflict do nothing;
         update public.user_wallets set coins_balance=coins_balance+v_paid,
           lifetime_coins_earned=lifetime_coins_earned+v_paid,updated_at=v_now
         where user_id=p_user returning coins_balance into strict v_balance;
         insert into public.coin_ledger(user_id,amount,balance_after,entry_type,description,reference_id)
         values(p_user,v_paid,v_balance,'promo','Tennis voting challenge reward',v_reference);
       end if;
       -- Wallet settlement must precede the award's entitlement/coverage lock.
       -- Stripe invoice settlement uses the same wallet-before-coverage order.
       -- Both mutations remain atomic in this single transaction.
       if v_streak=0 then
         insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) values(p_user,v_day);
       end if;
       update public.tennis_vote_accounts_v1 set cycle=v_cycle,streak=v_streak,pending_coins=v_pending,
         monthly_paid=case when v_streak=0 then 0 else v_monthly+v_paid end,last_completed=v_day
       where user_id=p_user returning * into a;
     end if;
   end if;
   v_result:='self_confirmed';
 end if;
 return jsonb_build_object('status',v_result,'enrolled',true,'serverNow',v_now,'enabledProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where enabled),'[]'::jsonb),'cycle',a.cycle,'streak',a.streak,
   'pendingCoins',a.pending_coins,'monthlyPaid',a.monthly_paid,'lastCompleted',a.last_completed,'paid',v_paid,
   'completed',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_events_v1 where user_id=p_user and vote_day=v_day),'[]'::jsonb),
   'pendingIntents',coalesce((select jsonb_agg(jsonb_build_object('provider',provider,'token',token,'claim_after',started_at+interval '30 seconds','expires_at',started_at+interval '30 minutes')) from public.tennis_vote_intents_v1
     where user_id=p_user and claimed_at is null and started_at+interval '30 minutes'>v_now and (provider='onlinesportmanagers' or (started_at at time zone 'UTC')::date=v_day)),'[]'::jsonb),
   'optionalConfirmedAt',v_optional,'optionalNextAt',v_optional+interval '120 hours');
end
$fn$;
revoke all on function public.tennis_vote_action_v1(uuid,text,text,uuid,boolean) from public,anon,authenticated;
grant execute on function public.tennis_vote_action_v1(uuid,text,text,uuid,boolean) to service_role;
