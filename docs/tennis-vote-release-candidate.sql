-- TVC-007 GENERATED release candidate; NOT installed, NOT an automatic migration.
-- Apply atomically to a disposable database first. Live activation is a separate decision.
-- Regenerate with node scripts/tennis-vote-release-candidate.mjs --write.
DO $preflight$
BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.has_active_premium_v1()')) IS DISTINCT FROM '96ce8479fdb929d54509fa4d775bfe26' THEN
  RAISE EXCEPTION 'TVC source drift: has_active_premium_v1()';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM control_center_private.tennis_premium_launch_control_v1 WHERE id AND unpaused_at IS NOT NULL) THEN
  RAISE EXCEPTION 'TVC requires the original welcome-trial launch gate to be open';
 END IF;
 IF to_regnamespace('tennis_vote_private') IS NOT NULL OR to_regclass('public.tennis_vote_rollout_v1') IS NOT NULL THEN
  RAISE EXCEPTION 'TVC candidate already installed or partial installation detected';
 END IF;
END
$preflight$;

-- BEGIN docs/tennis-vote-engine-review.sql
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
-- END docs/tennis-vote-engine-review.sql

-- BEGIN docs/tennis-vote-premium-review.sql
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
 v_now:=now();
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
 v_now timestamptz:=now();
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
-- END docs/tennis-vote-premium-review.sql

-- BEGIN docs/tennis-vote-premium-access-review.sql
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
-- END docs/tennis-vote-premium-access-review.sql

-- BEGIN docs/tennis-vote-notifications-review.sql
-- TVC-005 candidate: isolated review only, no production deployment.
create table public.tennis_vote_notice_copy_v1 (
 code text not null, locale text not null, title text not null, message text not null,
 primary key(code,locale)
);
insert into public.tennis_vote_notice_copy_v1(code,locale,title,message) values
('enrolled','en','Challenge activated','Complete the eligible voting sites each UTC day.'),
('day2','en','3 Coins pending','Your first milestone is reached. Complete seven days to secure the reward.'),
('day4','en','6 Coins pending','Keep your streak to secure the seven-day reward.'),
('day7','en','10 Coins secured','Your seven-day reward is in your wallet.'),
('day30','en','30-day reward earned','Your cycle totals 45 Coins and includes a ten-day Premium reward.'),
('reset','en','Voting streak reset','A missed day cancelled pending Coins. Previously secured rewards are unchanged.'),
('reminder','en','Voting reminder','Complete today''s eligible sites before 00:00 UTC, respecting their rules.'),
('premium_active','en','Earned Premium active','Your voting reward access has started or resumed.'),
('premium_queued','en','Earned Premium queued','Your reward is reserved until existing Premium ends.'),
('suspended','en','Voting participation suspended','Your challenge is suspended. Contact support for details.'),
('restored','en','Voting participation restored','You can participate in the challenge again.'),
('enrolled','de','Challenge aktiviert','Schließe die berechtigten Abstimmungen jeden UTC-Tag ab.'),
('day2','de','3 Coins ausstehend','Erster Meilenstein erreicht. Schließe sieben Tage ab, um die Belohnung zu sichern.'),
('day4','de','6 Coins ausstehend','Setze deine Serie fort, um die Sieben-Tage-Belohnung zu sichern.'),
('day7','de','10 Coins gesichert','Die Sieben-Tage-Belohnung ist in deinem Guthaben.'),
('day30','de','30-Tage-Belohnung verdient','Dein Zyklus umfasst 45 Coins und zehn Tage Premium.'),
('reset','de','Abstimmungsserie zurückgesetzt','Ein verpasster Tag hat ausstehende Coins gelöscht. Gesicherte Belohnungen bleiben erhalten.'),
('reminder','de','Abstimmungserinnerung','Schließe die heutigen Abstimmungen vor 00:00 UTC gemäß den Seitenregeln ab.'),
('premium_active','de','Verdientes Premium aktiv','Dein Premium aus Abstimmungen wurde gestartet oder fortgesetzt.'),
('premium_queued','de','Verdientes Premium vorgemerkt','Deine Belohnung bleibt bis zum Ende des bestehenden Premium vorgemerkt.'),
('suspended','de','Teilnahme gesperrt','Deine Challenge ist gesperrt. Wende dich an den Support.'),
('restored','de','Teilnahme wiederhergestellt','Du kannst wieder an der Challenge teilnehmen.'),
('enrolled','es','Desafío activado','Completa los sitios elegibles cada día UTC.'),
('day2','es','3 Coins pendientes','Primer hito alcanzado. Completa siete días para asegurar la recompensa.'),
('day4','es','6 Coins pendientes','Mantén la racha para asegurar la recompensa de siete días.'),
('day7','es','10 Coins aseguradas','La recompensa de siete días está en tu saldo.'),
('day30','es','Recompensa de 30 días','Tu ciclo suma 45 Coins y diez días de Premium.'),
('reset','es','Racha reiniciada','Un día perdido anuló las Coins pendientes. Las recompensas aseguradas se conservan.'),
('reminder','es','Recordatorio de votación','Completa los sitios de hoy antes de las 00:00 UTC respetando sus reglas.'),
('premium_active','es','Premium ganado activo','Tu acceso Premium de votación comenzó o se reanudó.'),
('premium_queued','es','Premium ganado en espera','La recompensa se reserva hasta que termine el Premium actual.'),
('suspended','es','Participación suspendida','El desafío está suspendido. Contacta con soporte.'),
('restored','es','Participación restaurada','Puedes volver a participar en el desafío.'),
('enrolled','fr','Défi activé','Complétez les sites éligibles chaque jour UTC.'),
('day2','fr','3 Coins en attente','Premier palier atteint. Terminez sept jours pour obtenir la récompense.'),
('day4','fr','6 Coins en attente','Poursuivez votre série pour obtenir la récompense de sept jours.'),
('day7','fr','10 Coins acquis','Votre récompense de sept jours est dans votre portefeuille.'),
('day30','fr','Récompense de 30 jours','Votre cycle totalise 45 Coins et dix jours de Premium.'),
('reset','fr','Série réinitialisée','Un jour manqué annule les Coins en attente. Les récompenses acquises sont conservées.'),
('reminder','fr','Rappel de vote','Complétez les sites du jour avant 00 h UTC en respectant leurs règles.'),
('premium_active','fr','Premium gagné actif','Votre accès Premium par les votes a commencé ou repris.'),
('premium_queued','fr','Premium gagné en attente','La récompense est réservée jusqu’à la fin du Premium actuel.'),
('suspended','fr','Participation suspendue','Votre défi est suspendu. Contactez l’assistance.'),
('restored','fr','Participation rétablie','Vous pouvez à nouveau participer au défi.'),
('enrolled','it','Sfida attivata','Completa i siti idonei ogni giorno UTC.'),
('day2','it','3 Coins in attesa','Primo traguardo raggiunto. Completa sette giorni per assicurarti il premio.'),
('day4','it','6 Coins in attesa','Continua la serie per assicurarti il premio di sette giorni.'),
('day7','it','10 Coins ottenuti','Il premio di sette giorni è nel tuo saldo.'),
('day30','it','Premio di 30 giorni','Il ciclo totalizza 45 Coins e dieci giorni di Premium.'),
('reset','it','Serie azzerata','Un giorno saltato annulla i Coins in attesa. I premi già ottenuti restano.'),
('reminder','it','Promemoria di voto','Completa i siti di oggi entro le 00:00 UTC rispettando le regole.'),
('premium_active','it','Premium ottenuto attivo','L’accesso Premium da votazioni è iniziato o ripreso.'),
('premium_queued','it','Premium ottenuto in attesa','Il premio è riservato fino alla fine del Premium attuale.'),
('suspended','it','Partecipazione sospesa','La sfida è sospesa. Contatta l’assistenza.'),
('restored','it','Partecipazione ripristinata','Puoi partecipare di nuovo alla sfida.'),
('enrolled','pt','Desafio ativado','Conclua os sites elegíveis a cada dia UTC.'),
('day2','pt','3 Coins pendentes','Primeira meta atingida. Complete sete dias para garantir a recompensa.'),
('day4','pt','6 Coins pendentes','Mantenha a sequência para garantir a recompensa de sete dias.'),
('day7','pt','10 Coins garantidas','A recompensa de sete dias está no seu saldo.'),
('day30','pt','Recompensa de 30 dias','O ciclo totaliza 45 Coins e dez dias de Premium.'),
('reset','pt','Sequência reiniciada','Um dia perdido cancelou as Coins pendentes. As recompensas garantidas permanecem.'),
('reminder','pt','Lembrete de votação','Conclua os sites de hoje antes de 00:00 UTC, respeitando as regras.'),
('premium_active','pt','Premium conquistado ativo','Seu acesso Premium por votação começou ou foi retomado.'),
('premium_queued','pt','Premium conquistado em espera','A recompensa fica reservada até o fim do Premium atual.'),
('suspended','pt','Participação suspensa','Seu desafio está suspenso. Contate o suporte.'),
('restored','pt','Participação restaurada','Você pode participar do desafio novamente.'),
('enrolled','ru','Испытание активировано','Завершайте голосования на допустимых сайтах каждый день UTC.'),
('day2','ru','3 Coins ожидают','Первый этап пройден. Завершите семь дней для получения награды.'),
('day4','ru','6 Coins ожидают','Продолжайте серию для получения награды за семь дней.'),
('day7','ru','10 Coins получены','Награда за семь дней зачислена в кошелёк.'),
('day30','ru','Награда за 30 дней','За цикл получено 45 Coins и десять дней Premium.'),
('reset','ru','Серия сброшена','Пропущенный день отменил ожидающие Coins. Полученные награды сохранены.'),
('reminder','ru','Напоминание о голосовании','Завершите сегодняшние голосования до 00:00 UTC с соблюдением правил сайтов.'),
('premium_active','ru','Заработанный Premium активен','Доступ Premium за голосование начался или возобновился.'),
('premium_queued','ru','Заработанный Premium в очереди','Награда сохранена до окончания текущего Premium.'),
('suspended','ru','Участие приостановлено','Испытание приостановлено. Обратитесь в поддержку.'),
('restored','ru','Участие восстановлено','Вы снова можете участвовать в испытании.'),
('enrolled','sr','Izazov aktiviran','Završi glasanja na odgovarajućim sajtovima svakog UTC dana.'),
('day2','sr','3 Coins na čekanju','Prvi cilj je dostignut. Završi sedam dana za sigurnu nagradu.'),
('day4','sr','6 Coins na čekanju','Nastavi niz da osiguraš sedmodnevnu nagradu.'),
('day7','sr','10 Coins osigurano','Sedmodnevna nagrada je u tvom novčaniku.'),
('day30','sr','Nagrada za 30 dana','Ciklus donosi ukupno 45 Coins i deset dana Premiuma.'),
('reset','sr','Niz glasanja poništen','Propušten dan poništava Coins na čekanju. Osigurane nagrade ostaju.'),
('reminder','sr','Podsetnik za glasanje','Završi današnja glasanja pre 00:00 UTC uz poštovanje pravila sajtova.'),
('premium_active','sr','Zarađeni Premium aktivan','Premium iz glasanja je aktiviran ili nastavljen.'),
('premium_queued','sr','Zarađeni Premium na čekanju','Nagrada je rezervisana do isteka postojećeg Premiuma.'),
('suspended','sr','Učešće suspendovano','Izazov je suspendovan. Obrati se podršci.'),
('restored','sr','Učešće obnovljeno','Ponovo možeš učestvovati u izazovu.');
insert into public.notification_catalog(code,category,label,reason,trigger_event,trigger_condition,trigger_mechanism,source_name,title_template,message_template,default_route,severity,default_in_app,default_email,default_push,is_user_configurable,is_active)
select 'community.vote.'||code,'account',title,'Voting challenge',code,'Voting milestone or maintenance','transactional outbox','tennis_vote',title,message,'/game/overview',
 case when code in ('reset','suspended','reminder') then 'warning' else 'success' end,true,false,false,code='reminder',true
from public.tennis_vote_notice_copy_v1 where locale='en';
create table public.tennis_vote_notice_outbox_v1 (
 user_id uuid not null references auth.users(id) on delete cascade,
 event_key text not null, code text not null,
 created_at timestamptz not null default now(), delivered_at timestamptz,
 attempts integer not null default 0, next_attempt_at timestamptz not null default now(),
 last_error text, primary key(user_id,event_key)
);
create index tennis_vote_notice_due_v1 on public.tennis_vote_notice_outbox_v1(next_attempt_at,created_at) where delivered_at is null;
create table public.tennis_vote_admin_audit_v1 (
 id uuid primary key default gen_random_uuid(), actor_id uuid not null,
 user_id uuid not null, suspended boolean not null, reason text not null,
 created_at timestamptz not null default now()
);
do $acl$
declare t text;
begin
 foreach t in array array['tennis_vote_notice_copy_v1','tennis_vote_notice_outbox_v1','tennis_vote_admin_audit_v1'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from public,anon,authenticated',t);
  execute format('grant select,insert,update on public.%I to service_role',t);
 end loop;
end $acl$;
-- Audit entries are append-only for the service role.
revoke update on public.tennis_vote_admin_audit_v1 from service_role;
create function tennis_vote_private.queue_notice(p_user uuid,p_code text,p_key text)
returns void language sql security invoker set search_path='' as $queue$
 insert into public.tennis_vote_notice_outbox_v1(user_id,code,event_key)
 values(p_user,p_code,'tennis-vote:v1:'||p_code||':'||p_key) on conflict do nothing;
$queue$;
create function tennis_vote_private.account_notice()
returns trigger language plpgsql security invoker set search_path='' as $account$
begin
 if tg_op='INSERT' then
  perform tennis_vote_private.queue_notice(new.user_id,'enrolled','once');
 elsif new.last_completed is distinct from old.last_completed then
  if new.last_completed is null and old.streak>0 then
   perform tennis_vote_private.queue_notice(new.user_id,'reset',old.last_completed::text);
  elsif new.last_completed is not null then
   if old.streak=29 and new.streak=0 then
    perform tennis_vote_private.queue_notice(new.user_id,'day30',new.last_completed::text);
   elsif old.cycle=6 and new.cycle=0 then
    perform tennis_vote_private.queue_notice(new.user_id,'day7',new.last_completed::text);
   elsif new.cycle in (2,4) then
    perform tennis_vote_private.queue_notice(new.user_id,'day'||new.cycle::text,new.last_completed::text);
   end if;
  end if;
 end if;
 return new;
end $account$;
create trigger tennis_vote_account_notice_v1 after insert or update on public.tennis_vote_accounts_v1
 for each row execute function tennis_vote_private.account_notice();
create function tennis_vote_private.award_notice()
returns trigger language plpgsql security invoker set search_path='' as $award$
begin
 if tg_op='INSERT' then
  -- The activation trigger may already have updated the row. Read its final state.
  if exists(select 1 from public.tennis_vote_premium_awards_v1 a where a.user_id=new.user_id and a.earned_on=new.earned_on and a.active_since is null and a.finished_at is null) then
   perform tennis_vote_private.queue_notice(new.user_id,'premium_queued',new.earned_on::text);
  end if;
 elsif new.active_since is not null and old.active_since is distinct from new.active_since then
  perform tennis_vote_private.queue_notice(new.user_id,'premium_active',new.earned_on::text||':'||new.active_since::text);
 end if;
 return new;
end $award$;
-- Alphabetically after tennis_vote_award_activate_v1.
create trigger tennis_vote_award_notice_v1 after insert or update on public.tennis_vote_premium_awards_v1
 for each row execute function tennis_vote_private.award_notice();

create function public.tennis_vote_flush_notices_v1(p_limit integer default 200)
returns jsonb language plpgsql security invoker set search_path='' as $flush$
declare n public.tennis_vote_notice_outbox_v1%rowtype; c public.tennis_vote_notice_copy_v1%rowtype;
 lang text; v_player uuid; delivered integer:=0; failed integer:=0;
begin
 for n in select * from public.tennis_vote_notice_outbox_v1
   where delivered_at is null and next_attempt_at<=now()
   order by next_attempt_at,created_at,user_id,event_key
   limit greatest(1,least(coalesce(p_limit,200),500)) for update skip locked
 loop
  begin
   -- Do not deliver a stale reminder after a completed day or a suspension.
   if n.code='reminder' and not exists(select 1 from public.tennis_vote_accounts_v1 a
     where a.user_id=n.user_id and not a.suspended and a.streak>0
     and a.last_completed=(now() at time zone 'UTC')::date-1
     and n.event_key='tennis-vote:v1:reminder:'||(now() at time zone 'UTC')::date::text) then
    update public.tennis_vote_notice_outbox_v1 set delivered_at=now(),last_error=null where user_id=n.user_id and event_key=n.event_key;
    delivered:=delivered+1;
    continue;
   end if;
   select locale into lang from public.user_language_preferences where user_id=n.user_id;
   select * into c from public.tennis_vote_notice_copy_v1 where code=n.code and locale=coalesce(lang,'en');
   if not found then select * into strict c from public.tennis_vote_notice_copy_v1 where code=n.code and locale='en'; end if;
   select id into v_player from public.players where owner_user_id=n.user_id and player_type='human' order by id limit 1;
   perform public.emit_notification_v1(n.user_id,v_player,'community.vote.'||n.code,c.title,c.message,'/game/overview','{}'::jsonb,n.event_key);
   -- Null can mean opted out or already delivered; never retry either case.
   update public.tennis_vote_notice_outbox_v1 set delivered_at=now(),last_error=null where user_id=n.user_id and event_key=n.event_key;
   delivered:=delivered+1;
  exception when others then
   update public.tennis_vote_notice_outbox_v1 set attempts=attempts+1,last_error=sqlstate,
    next_attempt_at=now()+make_interval(mins=>least(1440,15*(attempts+1)))
    where user_id=n.user_id and event_key=n.event_key;
   failed:=failed+1;
  end;
 end loop;
 return jsonb_build_object('delivered',delivered,'failed',failed);
end $flush$;

-- No client call: a verified server admin endpoint supplies the authenticated actor.
create function public.tennis_vote_set_suspension_v1(p_actor uuid,p_user uuid,p_suspended boolean,p_reason text)
returns boolean language plpgsql security invoker set search_path='' as $admin$
declare v_audit uuid;
begin
 if not exists(select 1 from public.app_admins where user_id=p_actor and role='admin' and is_active) then
  raise exception 'Administrator required' using errcode='42501';
 end if;
 if p_suspended is null or length(btrim(coalesce(p_reason,''))) not between 3 and 1000 then raise exception 'Reason required';end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0));
 update public.tennis_vote_accounts_v1 set suspended=p_suspended where user_id=p_user and suspended is distinct from p_suspended;
 if not found then return false; end if;
 -- Preserve all earned rewards and counters; stale streaks reset normally.
 delete from public.tennis_vote_intents_v1 where user_id=p_user and claimed_at is null;
 insert into public.tennis_vote_admin_audit_v1(actor_id,user_id,suspended,reason)
 values(p_actor,p_user,p_suspended,btrim(p_reason)) returning id into v_audit;
 perform tennis_vote_private.queue_notice(p_user,case when p_suspended then 'suspended' else 'restored' end,v_audit::text);
 return true;
end $admin$;

create function public.tennis_vote_maintenance_v1(p_limit integer default 200)
returns jsonb language plpgsql security invoker set search_path='' as $maint$
declare u uuid; d date:=(clock_timestamp() at time zone 'UTC')::date;
 lim integer:=greatest(1,least(coalesce(p_limit,200),500)); reset_count integer:=0; reminder_count integer:=0;
 premium_count integer; notice_result jsonb; n integer;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-maintenance-v1',0)) then return jsonb_build_object('status','busy');end if;
 perform 1 from public.tennis_vote_rollout_v1 where id for share;
 perform 1 from public.tennis_vote_providers_v1 order by provider for share;
 if exists(select 1 from public.tennis_vote_rollout_v1 where enabled)
 and (select count(*) from public.tennis_vote_providers_v1 where required)=6
 and not exists(select 1 from public.tennis_vote_providers_v1 where required and not enabled) then
  for u in select user_id from public.tennis_vote_accounts_v1 where not suspended and last_completed<d-1 order by last_completed,user_id limit lim
  loop
   if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then
    update public.tennis_vote_accounts_v1 set cycle=0,streak=0,pending_coins=0,monthly_paid=0,last_completed=null
    where user_id=u and not suspended and last_completed<d-1;
    get diagnostics n=row_count; reset_count:=reset_count+n;
   end if;
  end loop;
  if extract(hour from clock_timestamp() at time zone 'UTC')>=21 then
   for u in select a.user_id from public.tennis_vote_accounts_v1 a where not a.suspended and a.streak>0 and a.last_completed=d-1
    and not exists(select 1 from public.tennis_vote_notice_outbox_v1 o where o.user_id=a.user_id and o.event_key='tennis-vote:v1:reminder:'||d::text)
    order by a.user_id limit lim
   loop
    if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then
     if exists(select 1 from public.tennis_vote_accounts_v1 where user_id=u and not suspended and streak>0 and last_completed=d-1) then
      perform tennis_vote_private.queue_notice(u,'reminder',d::text); reminder_count:=reminder_count+1;
     end if;
    end if;
   end loop;
  end if;
 end if;
 -- Earned Premium and committed notifications continue even when new votes are disabled.
 premium_count:=public.tennis_vote_premium_maintenance_v1(lim);
 notice_result:=public.tennis_vote_flush_notices_v1(lim);
 return jsonb_build_object('status','ok','reset',reset_count,'reminders',reminder_count,'premium',premium_count,'notices',notice_result);
end $maint$;
revoke all on function tennis_vote_private.queue_notice(uuid,text,text),tennis_vote_private.account_notice(),tennis_vote_private.award_notice(),public.tennis_vote_flush_notices_v1(integer),public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text),public.tennis_vote_maintenance_v1(integer) from public,anon,authenticated;
grant execute on function tennis_vote_private.queue_notice(uuid,text,text),tennis_vote_private.account_notice(),tennis_vote_private.award_notice(),public.tennis_vote_flush_notices_v1(integer),public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text),public.tennis_vote_maintenance_v1(integer) to service_role;
-- END docs/tennis-vote-notifications-review.sql

-- BEGIN docs/tennis-vote-premium-direct-access-review.sql
-- TVC-006 candidate, reviewed against current production function definitions (read-only).
-- Apply only after vote engine, earned Premium, and notifications candidates.
-- Guard original bodies; a changed upstream definition must be re-reviewed.
-- Existing ownership, ACLs, signatures and function attributes are preserved.
DO $guard$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.ensure_private_life_starter_home_v1(uuid)')) IS DISTINCT FROM '1802bfbc129a14f5b96517d9ffdd0fb5' THEN
    RAISE EXCEPTION 'TVC source drift: ensure_private_life_starter_home_v1(uuid)';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.get_my_tennis_premium_trial_v1(text)')) IS DISTINCT FROM 'b51b9a2c55915432ca2087db79c96b9d' THEN
    RAISE EXCEPTION 'TVC source drift: get_my_tennis_premium_trial_v1(text)';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.process_premium_tournament_watch_openings_v1()')) IS DISTINCT FROM 'd0cac8185c0fe60025b01df0e7490d87' THEN
    RAISE EXCEPTION 'TVC source drift: process_premium_tournament_watch_openings_v1()';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.process_private_life_running_costs_to_current_v1()')) IS DISTINCT FROM 'cd007c6ff99709b11bf169e9bb9ef6c8' THEN
    RAISE EXCEPTION 'TVC source drift: process_private_life_running_costs_to_current_v1()';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.ensure_private_life_starter_home_v1(p_player_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_player record;
  v_existing record;
  v_location public.private_life_property_locations%rowtype;
  v_location_code text;
  v_country_name text;
  v_price bigint;
  v_owned_id uuid:=gen_random_uuid();
  v_is_premium boolean:=false;
  v_baseline record;
  v_starter public.private_life_asset_catalog%rowtype;
  v_multiplier integer:=10000;
  v_rate_adjustment integer:=0;
begin
  select id,owner_user_id,player_type,country_code,home_city
  into v_player
  from public.players
  where id=p_player_id;

  if v_player.id is null or v_player.home_city is null or btrim(v_player.home_city)='' then
    return null;
  end if;

  if v_player.player_type='human' then
    if v_player.owner_user_id is null then return null; end if;

    select exists(
      select 1
      from public.premium_memberships pm
      where pm.user_id=v_player.owner_user_id
        and pm.plan_code='premium'
        and pm.status='active'
        and (pm.current_period_end is null or pm.current_period_end>now())
    ) or exists (
      select 1 from public.tennis_premium_trials_v1 trial
      where trial.user_id=v_player.owner_user_id and trial.expires_at>now()
    ) or tennis_vote_private.has_earned_premium(v_player.owner_user_id) into v_is_premium;

    if not v_is_premium then
      return null;
    end if;
  end if;

  select *
  into v_starter
  from public.private_life_asset_catalog c
  where c.code='apt_starter_city'
    and c.category='apartment'
    and c.active=true
  limit 1;

  if v_starter.code is null then
    raise exception 'Compact City Flat starter apartment is not active.';
  end if;

  v_multiplier:=coalesce((v_starter.metadata->>'price_multiplier_bps')::integer,10000);
  v_rate_adjustment:=coalesce((v_starter.metadata->>'value_rate_adjustment_bps')::integer,0);

  select coalesce(c.name,upper(coalesce(v_player.country_code,'XX')))
  into v_country_name
  from public.countries c
  where upper(c.code)=upper(coalesce(v_player.country_code,''))
  limit 1;
  v_country_name:=coalesce(v_country_name,upper(coalesce(v_player.country_code,'XX')));

  -- A standard starter home may only use a city that actually offers the
  -- Compact City Flat category. One-Bedroom-only cities do not qualify.
  select l.*
  into v_location
  from public.private_life_property_locations l
  join public.private_life_property_catalog_availability a
    on a.location_code=l.code
   and a.catalog_code='apt_starter_city'
   and a.active=true
  where l.active=true
    and l.marketplace_enabled=true
    and upper(l.country_code)=upper(coalesce(v_player.country_code,''))
    and lower(l.city)=lower(v_player.home_city)
  order by l.sort_order,l.code
  limit 1;

  if v_location.code is null then
    -- Reuse existing private starter locations after a career reset.
    -- All players share the same unique (country_code,city) location row.
    -- This never changes the storefront's property catalog availability.
    select l.*
    into v_location
    from public.private_life_property_locations l
    where l.active=true
      and l.marketplace_enabled=false
      and upper(l.country_code)=upper(coalesce(v_player.country_code,''))
      and lower(l.city)=lower(v_player.home_city)
    order by case
      when l.code='starter_home_'||replace(p_player_id::text,'-','') then 0
      when l.code='home_'||replace(p_player_id::text,'-','') then 1
      else 2 end, l.sort_order,l.code
    limit 1;

    if v_location.code is null then
      -- A marketplace city may lack an entry-level flat offering. Reuse
      -- its city location for this private starter asset without adding
      -- any new publicly purchasable property listings.
      select l.* into v_location
      from public.private_life_property_locations l
      where upper(l.country_code)=upper(coalesce(v_player.country_code,''))
        and lower(l.city)=lower(v_player.home_city)
      order by l.active desc,l.sort_order,l.code
      limit 1;
    end if;

    if v_location.code is null then
      select *
      into v_baseline
      from public.private_life_country_property_baseline_v1(v_player.country_code);

      if v_baseline.tier is null then
        select *
        into v_baseline
        from public.private_life_property_price_tiers
        where tier=4;
      end if;

      v_location_code:='starter_home_'||replace(p_player_id::text,'-','');

      insert into public.private_life_property_locations(
        code,country_code,country_name,city,apartment_base_price,house_base_price,
        annual_value_rate_bps,marketplace_enabled,active,sort_order
      ) values(
        v_location_code,
        upper(coalesce(v_player.country_code,'XX')),
        v_country_name,
        v_player.home_city,
        v_baseline.apartment_base_price,
        v_baseline.house_base_price,
        v_baseline.annual_value_rate_bps,
        false,true,9999
      )
      -- A concurrent signup can create the same city first. Do not
      -- overwrite marketplace flags or prices when that happens.
      on conflict do nothing;

      select *
      into v_location
      from public.private_life_property_locations
      where upper(country_code)=upper(coalesce(v_player.country_code,''))
        and lower(city)=lower(v_player.home_city)
      order by active desc,sort_order,code
      limit 1;
      if v_location.code is null then
        raise exception 'Selected starter home location is unavailable.';
      end if;
    elsif v_location.code in (
      'starter_home_'||replace(p_player_id::text,'-',''),
      'home_'||replace(p_player_id::text,'-','')
    ) then
      -- Reprice only a private location created for this player.
      -- Never mutate a reused city belonging to another player.
      select *
      into v_baseline
      from public.private_life_country_property_baseline_v1(v_player.country_code);

      if v_baseline.tier is not null then
        update public.private_life_property_locations
        set country_name=v_country_name,
            apartment_base_price=v_baseline.apartment_base_price,
            house_base_price=v_baseline.house_base_price,
            annual_value_rate_bps=v_baseline.annual_value_rate_bps,
            marketplace_enabled=false,
            updated_at=now()
        where code=v_location.code
        returning * into v_location;
      end if;
    end if;
  end if;

  select o.id,o.sold_absolute_day,o.catalog_code,o.location_code,o.purchase_price
  into v_existing
  from public.private_life_player_assets o
  where o.player_id=p_player_id
    and o.acquisition_type='starter_home'
  order by o.created_at
  limit 1;

  v_price:=greatest(1,round(v_location.apartment_base_price::numeric*v_multiplier::numeric/10000)::bigint);

  if v_existing.id is not null then
    if v_existing.sold_absolute_day is null
       and (
         v_existing.catalog_code is distinct from v_starter.code
         or v_existing.location_code is distinct from v_location.code
       ) then
      update public.private_life_player_assets
      set catalog_code=v_starter.code,
          location_code=v_location.code,
          purchase_price=v_price,
          annual_running_cost_override=0,
          annual_value_rate_bps_override=greatest(-5000,least(5000,v_location.annual_value_rate_bps+v_rate_adjustment)),
          resale_discount_bps_override=v_starter.resale_discount_bps,
          prestige_override=v_starter.prestige,
          trade_locked=false,
          updated_at=now()
      where id=v_existing.id;
    end if;
    return v_existing.id;
  end if;

  insert into public.private_life_player_assets(
    id,player_id,catalog_code,location_code,acquisition_type,purchase_absolute_day,purchase_price,
    annual_running_cost_override,annual_value_rate_bps_override,resale_discount_bps_override,
    prestige_override,trade_locked
  ) values(
    v_owned_id,p_player_id,v_starter.code,v_location.code,'starter_home',0,v_price,
    0,greatest(-5000,least(5000,v_location.annual_value_rate_bps+v_rate_adjustment)),
    v_starter.resale_discount_bps,v_starter.prestige,false
  );

  return v_owned_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_tennis_premium_trial_v1(p_action text DEFAULT 'status'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user uuid := auth.uid();
  v_player uuid;
  v_player_created_at timestamptz;
  v_launch_scheduled timestamptz;
  v_launch_actual timestamptz;
  v_reserve_for_launch boolean := false;
  v_start_anchor timestamptz;
  v_email text;
  v_email_hash text;
  v_trial public.tennis_premium_trials_v1%rowtype;
  v_paid_active boolean := false;
  v_paid_before boolean := false;
  v_claimed integer := 0;
  v_started boolean := false;
  v_earned_active boolean := false;
  v_now timestamptz := now();
  v_action text := coalesce(p_action,'status');
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if v_action not in ('status','dismiss_welcome','dismiss_expired') then
    raise exception 'Unsupported trial action';
  end if;

  select p.id,p.created_at into v_player,v_player_created_at from public.players p
  where p.owner_user_id=v_user and p.player_type='human'
  order by p.created_at limit 1;
  if v_player is null then return jsonb_build_object('state','not_ready'); end if;

  -- Serialize all status / creation calls for this account.
  perform pg_advisory_xact_lock(hashtext('tennis_premium_trial:'||v_user::text));

  SELECT scheduled_at,unpaused_at INTO v_launch_scheduled,v_launch_actual
  FROM control_center_private.tennis_premium_launch_control_v1 WHERE id=true;
  IF v_launch_scheduled IS NULL THEN
    RAISE EXCEPTION 'Premium trial launch configuration missing';
  END IF;
  v_reserve_for_launch := v_launch_actual IS NULL;
  select * into v_trial from public.tennis_premium_trials_v1 where user_id=v_user;

  select exists(
    select 1 from public.premium_memberships m
    where m.user_id=v_user and m.plan_code='premium' and m.status='active'
      and (m.current_period_end is null or m.current_period_end>v_now)
  ) into v_paid_active;

  -- A Stripe purchaser, even after cancellation, should not be offered a new trial.
  select exists (
    select 1 from public.billing_transactions b
    where b.user_id=v_user and b.kind='premium_invoice' and b.status='paid'
  ) into v_paid_before;

  if v_trial.user_id is null and not v_paid_active and not v_paid_before then
    select u.email into v_email from auth.users u where u.id=v_user;
    -- Current verified account email; no raw address is persisted.
    v_email_hash := md5(lower(trim(coalesce(nullif(v_email,''),v_user::text))));
    insert into public.tennis_premium_trial_claims_v1(email_claim_hash)
      values(v_email_hash) on conflict do nothing;
    get diagnostics v_claimed = row_count;
    -- During the one-time prelaunch restart, an older email claim may remain
    -- after its historical player/trial was removed. Restore this launch
    -- cohort's reserved trial only if no CURRENT trial owns the email hash.
    -- After launch, retain strict one-trial-per-email enforcement.
    if v_claimed=1 or (
      v_reserve_for_launch and not exists (
        select 1 from public.tennis_premium_trials_v1 current_trial
        where current_trial.email_claim_hash=v_email_hash
      )
    ) then
      -- Prelaunch players share the ACTUAL first-unpause timestamp.
      -- Players created after the release begin on their own first entry.
      v_start_anchor := CASE
        WHEN v_reserve_for_launch THEN v_launch_scheduled
        WHEN v_player_created_at < v_launch_actual THEN v_launch_actual
        ELSE v_now END;
      insert into public.tennis_premium_trials_v1(
        user_id,email_claim_hash,started_at,expires_at,
        reserved_for_launch,launch_cohort)
      values(v_user,v_email_hash,v_start_anchor,v_start_anchor+interval '7 days',
        v_reserve_for_launch,
        v_reserve_for_launch OR v_player_created_at < v_launch_actual)
      on conflict do nothing returning * into v_trial;
      v_started := v_trial.user_id is not null and not v_reserve_for_launch;
    end if;
  end if;

  -- A restored test account may have a reserved trial but no character at
  -- the launch moment. Start it on first game entry after creating a player.
  IF v_trial.user_id IS NOT NULL AND v_trial.reserved_for_launch
    AND NOT v_reserve_for_launch AND NOT v_paid_active AND NOT v_paid_before THEN
    v_start_anchor := CASE WHEN v_player_created_at <= v_launch_actual
      THEN v_launch_actual ELSE v_now END;
    UPDATE public.tennis_premium_trials_v1
    SET started_at=v_start_anchor,expires_at=v_start_anchor+interval '7 days',
      reserved_for_launch=false,
      launch_cohort=(v_player_created_at <= v_launch_actual),
      welcome_dismissed_at=NULL,expiry_dismissed_at=NULL,
      started_notified_at=NULL,reminder_notified_at=NULL,expired_notified_at=NULL
    WHERE user_id=v_user AND reserved_for_launch
    RETURNING * INTO v_trial;
    v_started:=true;
  END IF;

  if v_trial.user_id is null then
    return jsonb_build_object('state',case when v_paid_active then 'subscribed' else 'ineligible' end,
      'is_premium',v_paid_active,'show_welcome',false,'show_expired',false);
  end if;

  -- Reserved trials grant preview access, but spend NO days while the
  -- initial game clock remains paused. Do not emit started/expiry notices.
  IF v_trial.reserved_for_launch THEN
    IF v_paid_active OR v_paid_before THEN
      RETURN jsonb_build_object(
        'state',CASE WHEN v_paid_active THEN 'subscribed' ELSE 'ineligible' END,
        'is_premium',v_paid_active,'show_welcome',false,'show_expired',false);
    END IF;
    IF NOT v_reserve_for_launch THEN
      RAISE EXCEPTION 'Launch entitlement not activated after game unpause';
    END IF;
    RETURN jsonb_build_object(
      'state','pending_launch','is_premium',true,'trial_started',false,
      'launch_scheduled_at',v_launch_scheduled,
      'started_at',null,'expires_at',null,'seconds_left',604800,
      'show_welcome',false,'show_expired',false);
  END IF;

  if v_action='dismiss_welcome' then
    update public.tennis_premium_trials_v1
      set welcome_dismissed_at=coalesce(welcome_dismissed_at,v_now)
      where user_id=v_user;
  elsif v_action='dismiss_expired' and v_trial.expires_at<=v_now then
    update public.tennis_premium_trials_v1
      set expiry_dismissed_at=coalesce(expiry_dismissed_at,v_now)
      where user_id=v_user;
  end if;

  select * into v_trial from public.tennis_premium_trials_v1 where user_id=v_user;

  -- A subsequent paid upgrade wins over trial expiry, including pop-ups.
  if v_paid_active or v_paid_before then
    return jsonb_build_object(
      'state',case when v_paid_active then 'subscribed' else 'ineligible' end,
      'is_premium',v_paid_active,
      'show_welcome',false,'show_expired',false,
      'started_at',v_trial.started_at,'expires_at',v_trial.expires_at);
  end if;

  -- On trial expiry, reconcile an existing earned voucher before sending a lock notice.
  if v_trial.expires_at<=v_now and exists(select 1 from public.tennis_vote_premium_awards_v1 a
    where a.user_id=v_user and a.finished_at is null) then
    perform tennis_vote_private.sync_premium(v_user);
    v_earned_active := tennis_vote_private.has_earned_premium(v_user);
  end if;

  if v_trial.started_notified_at is null then
    perform public.emit_notification_v1(
      v_user,v_player,'premium.trial.started',
      'Your 7-day Premium trial has started',
      'Welcome! Explore Private Life and ranking protection. No card or payment is needed.',
      '/game/pro-packages',jsonb_build_object('trial_started_at',v_trial.started_at),
      case when v_trial.launch_cohort
        then 'tennis_premium_trial_started_launch_2026:'||v_user::text
        else 'tennis_premium_trial_started:'||v_user::text end
    );
    update public.tennis_premium_trials_v1
      set started_notified_at=v_now where user_id=v_user;
  end if;

  if v_trial.expires_at<=v_now and v_trial.expired_notified_at is null then
    if not v_earned_active then
      perform public.emit_notification_v1(
      v_user,v_player,'premium.trial.expired',
      'Your free Premium trial has ended',
      'You can keep playing for free. Private Life and ranking-protection actions are locked until you subscribe. Your career is safe.',
      '/game/pro-packages',jsonb_build_object('trial_expires_at',v_trial.expires_at),
      'tennis_premium_trial_expired:'||v_user::text
      );
    end if;
    update public.tennis_premium_trials_v1 set expired_notified_at=v_now
      where user_id=v_user;
  elsif v_trial.expires_at>v_now and v_trial.expires_at<=v_now+interval '24 hours'
    and v_trial.reminder_notified_at is null then
    perform public.emit_notification_v1(
      v_user,v_player,'premium.trial.reminder',
      'Your Premium trial ends within 24 hours',
      'You still have Premium access. You can continue for free afterwards or explore plans. There is no automatic charge.',
      '/game/pro-packages',jsonb_build_object('trial_expires_at',v_trial.expires_at),
      'tennis_premium_trial_reminder:'||v_user::text
    );
    update public.tennis_premium_trials_v1 set reminder_notified_at=v_now
      where user_id=v_user;
  end if;

  return jsonb_build_object(
    'state',case when v_trial.expires_at>v_now then 'active' else 'expired' end,
    'trial_started',v_started,
    'is_premium',v_trial.expires_at>v_now,
    'started_at',v_trial.started_at,'expires_at',v_trial.expires_at,
    'seconds_left',greatest(0,ceil(extract(epoch from v_trial.expires_at-v_now))),
    'show_welcome',v_trial.welcome_dismissed_at is null and v_trial.expires_at>v_now,
    'show_expired',v_trial.expiry_dismissed_at is null and v_trial.expires_at<=v_now and not v_earned_active
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_premium_tournament_watch_openings_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_now bigint;v_attempts integer:=0;v_sent integer:=0;
  v_open bigint;v_close bigint;v_timeline jsonb;v_id uuid;
  r record;
begin
  select game_total_seconds into v_now from public.get_game_clock_v1();
  for r in
    select tw.player_id,tw.competition_id,p.owner_user_id,ts.name,e.season_number
    from public.player_premium_tournament_watches tw
    join public.players p on p.id=tw.player_id and p.player_type='human'
      and p.owner_user_id is not null and p.moderation_status<>'rejected'
    join public.tournament_world_competitions wc on wc.id=tw.competition_id
      and wc.world=p.world and wc.status<>'canceled'
    join public.tournament_editions e on e.id=wc.tournament_edition_id and e.status<>'canceled'
    join public.tournament_series ts on ts.id=e.tournament_series_id and ts.is_active
    join lateral public.get_competition_window_v1(tw.competition_id) win on true
    where e.season_number=floor(v_now/(366*86400))::integer+1
      -- Only tournaments near their normal application period: prevents older
      -- and distant starred events from starving due reminders in the batch.
      and win.start_absolute_day between floor(v_now/86400)::integer+6
        and floor(v_now/86400)::integer+29
      and (exists(select 1 from public.premium_memberships pm
        where pm.user_id=p.owner_user_id and pm.plan_code='premium' and pm.status='active'
          and (pm.current_period_end is null or pm.current_period_end>now()))
        or exists(select 1 from public.tennis_premium_trials_v1 tr
          where tr.user_id=p.owner_user_id and tr.expires_at>now())
        or tennis_vote_private.has_earned_premium(p.owner_user_id))
      and not exists(select 1 from public.tournament_applications a
        where a.player_id=tw.player_id and a.competition_id=tw.competition_id
          and a.status in('applied','accepted_main_draw','accepted_qualification'))
      and not exists(select 1 from public.tournament_entries te
        where te.player_id=tw.player_id and te.competition_id=tw.competition_id
          and te.entry_status='active')
      and not exists(select 1 from public.user_notifications n
        where n.user_id=p.owner_user_id
          and n.event_key='premium-watch-open:'||tw.player_id::text||':'||tw.competition_id::text)
    order by tw.created_at
    limit 1500
  loop
    v_timeline:=public.get_tournament_entry_timeline_v1(r.competition_id);
    v_open:=(v_timeline->>'applications_open_game_second')::bigint;
    v_close:=(v_timeline->>'normal_close_game_second')::bigint;
    if v_now>=v_open and v_now<v_close then
      v_attempts:=v_attempts+1;
      v_id:=public.emit_notification_v1(
        r.owner_user_id,r.player_id,'tournament.application.watch_open',
        'Tournament applications open · '||r.name,
        'The application window is open for '||r.name||'. Apply before it closes.',
        '/game/tournaments/'||r.competition_id::text,
        jsonb_build_object(
          'competition_id',r.competition_id,'tournament_name',r.name,
          'season',r.season_number,'application_open_day',floor(v_open/86400),
          'application_close_day',floor(v_close/86400),
          'action_url','/game/tournaments/'||r.competition_id::text
        ),
        'premium-watch-open:'||r.player_id::text||':'||r.competition_id::text
      );
      if v_id is not null then v_sent:=v_sent+1; end if;
    end if;
  end loop;
  return jsonb_build_object('checked_open',v_attempts,'notifications_sent',v_sent);
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_private_life_running_costs_to_current_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  d record;
  p record;
  v_abs integer;
  v_result jsonb;
  v_players integer:=0;
  v_events integer:=0;
  v_total bigint:=0;
begin
  select * into d from public.get_current_game_day_internal_v1();
  v_abs:=public.game_day_absolute_v1(d.season,d.month,d.day);

  for p in
    select distinct pl.id
    from public.players pl
    left join public.premium_memberships pm on pm.user_id=pl.owner_user_id
    join public.private_life_player_assets a on a.player_id=pl.id
    where pl.player_type='human'
      and pl.owner_user_id is not null
      and (
        (pm.plan_code='premium' and pm.status='active'
          and (pm.current_period_end is null or pm.current_period_end>now()))
        or exists (
          select 1 from public.tennis_premium_trials_v1 tr
          where tr.user_id=pl.owner_user_id and tr.expires_at>now()
        ) or tennis_vote_private.has_earned_premium(pl.owner_user_id)
      )
  loop
    v_players:=v_players+1;
    v_result:=public.process_private_life_running_costs_for_player_v1(p.id,v_abs);
    v_events:=v_events+coalesce((v_result->>'events')::integer,0);
    v_total:=v_total+coalesce((v_result->>'total_cost')::bigint,0);
  end loop;

  return jsonb_build_object(
    'status','completed',
    'current_absolute_day',v_abs,
    'players_processed',v_players,
    'cost_events',v_events,
    'total_cost',v_total
  );
end;
$function$;
-- END docs/tennis-vote-premium-direct-access-review.sql

-- BEGIN docs/tennis-vote-membership-coverage-review.sql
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
-- END docs/tennis-vote-membership-coverage-review.sql

-- BEGIN docs/tennis-vote-premium-reconciliation-review.sql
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
-- END docs/tennis-vote-premium-reconciliation-review.sql

-- BEGIN docs/tennis-vote-trial-coverage-review.sql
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
-- END docs/tennis-vote-trial-coverage-review.sql

-- BEGIN docs/tennis-vote-verified-receipts-review.sql
-- TVC-008 verified vote receipt review candidate. No external callbacks configured.
-- Applies only after the core engine. Required rewards fail closed until every
-- configured provider has an approved, working verification adapter.
alter table public.tennis_vote_providers_v1
 add column verification_ready boolean not null default false,
 add column min_interval_seconds integer not null default 86400 check(min_interval_seconds between 0 and 172800);
update public.tennis_vote_providers_v1 set min_interval_seconds=43200 where provider='arena_top100';
-- Radar uses calendar-day voting; its signed callback supplies next UTC midnight.
update public.tennis_vote_providers_v1 set min_interval_seconds=0 where provider='browsergameradar';
create table tennis_vote_private.verified_receipts_v1(
 token uuid primary key,
 user_id uuid not null references public.tennis_vote_accounts_v1(user_id) on delete cascade,
 provider text not null references public.tennis_vote_providers_v1(provider),
 verified_at timestamptz not null,
 next_vote_at timestamptz not null,
 external_event_id text,
 check(next_vote_at>=verified_at),
 check(external_event_id is null or length(external_event_id) between 1 and 128),
 unique(provider,external_event_id)
);
alter table tennis_vote_private.verified_receipts_v1 enable row level security;
revoke all on tennis_vote_private.verified_receipts_v1 from public,anon,authenticated,service_role;
grant select,insert on tennis_vote_private.verified_receipts_v1 to service_role;
create index tennis_vote_verified_provider_time_v1 on tennis_vote_private.verified_receipts_v1(user_id,provider,next_vote_at desc);

-- Trusted adapter RPC. The public browser claim endpoint never calls this RPC.
-- The token is an opaque per-intent ID, not an account identifier or email.
create function public.tennis_vote_record_verified_v1(
 p_provider text,p_token uuid,p_next_vote_at timestamptz default null,p_external_event_id text default null)
returns jsonb language plpgsql security invoker set search_path='' as $receipt$
declare i public.tennis_vote_intents_v1%rowtype;
 a public.tennis_vote_accounts_v1%rowtype;
 p public.tennis_vote_providers_v1%rowtype;
 v_now timestamptz; v_next timestamptz;
begin
 if p_provider is null or p_token is null or (p_external_event_id is not null and length(p_external_event_id) not between 1 and 128) then
  return jsonb_build_object('status','invalid_receipt');end if;
 perform 1 from public.tennis_vote_rollout_v1 where id for share;
 perform 1 from public.tennis_vote_providers_v1 order by provider for share;
 if not exists(select 1 from public.tennis_vote_rollout_v1 where id and enabled)
 or (select count(*) from public.tennis_vote_providers_v1 where required)<>6
 or exists(select 1 from public.tennis_vote_providers_v1 where required and (not enabled or not verification_ready)) then
  return jsonb_build_object('status','disabled');end if;
 select * into p from public.tennis_vote_providers_v1 where provider=p_provider and required and enabled and verification_ready;
 if not found then return jsonb_build_object('status','provider_disabled');end if;
 select * into i from public.tennis_vote_intents_v1 where token=p_token and provider=p_provider;
 if not found then
  if exists(select 1 from tennis_vote_private.verified_receipts_v1 where token=p_token and provider=p_provider) then return jsonb_build_object('status','duplicate');end if;
  return jsonb_build_object('status','invalid_intent');
 end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||i.user_id::text,0));
 v_now:=clock_timestamp();
 select * into i from public.tennis_vote_intents_v1 where token=p_token and provider=p_provider;
 if not found then return jsonb_build_object('status','invalid_intent');end if;
 if exists(select 1 from tennis_vote_private.verified_receipts_v1 where token=p_token and provider=p_provider) then return jsonb_build_object('status','duplicate');end if;
 if p_external_event_id is not null and exists(select 1 from tennis_vote_private.verified_receipts_v1 where provider=p_provider and external_event_id=p_external_event_id) then return jsonb_build_object('status','duplicate_event');end if;
 select * into a from public.tennis_vote_accounts_v1 where user_id=i.user_id;
 if not found or a.suspended or not tennis_vote_private.is_eligible(i.user_id) then return jsonb_build_object('status','ineligible');end if;
 if i.claimed_at is not null or i.started_at>v_now or i.started_at+interval '30 minutes'<=v_now
 or (i.started_at at time zone 'UTC')::date<>(v_now at time zone 'UTC')::date then return jsonb_build_object('status','expired');end if;
 if exists(select 1 from public.tennis_vote_events_v1 where user_id=i.user_id and provider=p_provider and vote_day=(v_now at time zone 'UTC')::date) then return jsonb_build_object('status','duplicate');end if;
 if exists(select 1 from tennis_vote_private.verified_receipts_v1 where user_id=i.user_id and provider=p_provider and next_vote_at>v_now) then return jsonb_build_object('status','cooldown');end if;
 if p_next_vote_at is not null and (p_next_vote_at<v_now-interval '5 minutes' or p_next_vote_at>v_now+interval '7 days') then return jsonb_build_object('status','invalid_receipt');end if;
 v_next:=greatest(v_now+make_interval(secs=>p.min_interval_seconds),coalesce(p_next_vote_at,v_now));
 insert into tennis_vote_private.verified_receipts_v1(token,user_id,provider,verified_at,next_vote_at,external_event_id)
 values(p_token,i.user_id,p_provider,v_now,v_next,p_external_event_id) on conflict do nothing;
 if not found then return jsonb_build_object('status','duplicate_event');end if;
 return jsonb_build_object('status','verified');
end
$receipt$;
revoke all on function public.tennis_vote_record_verified_v1(text,uuid,timestamptz,text) from public,anon,authenticated;
grant execute on function public.tennis_vote_record_verified_v1(text,uuid,timestamptz,text) to service_role;

-- Replace the original action with the same settlement logic plus verified
-- receipt and rolling-provider cooldown gates. The 30-second and UTC-day
-- rules remain; optional ratings never enter the reward ledger.
create or replace function public.tennis_vote_action_v1(p_user uuid,p_action text,p_provider text default null,p_token uuid default null,p_confirmed boolean default false)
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
 v_next timestamptz;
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
   or exists(select 1 from public.tennis_vote_providers_v1 where required and (not enabled or not verification_ready)) then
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
     if p_provider<>'onlinesportmanagers' then
       select max(next_vote_at) into v_next from tennis_vote_private.verified_receipts_v1
        where user_id=p_user and provider=p_provider;
       -- Allow a player to reopen an existing unclaimed, verified intent.
       if v_next>v_now and not (i.token is not null and i.claimed_at is null
          and i.started_at+interval '30 minutes'>v_now
          and (i.started_at at time zone 'UTC')::date=v_day
          and exists(select 1 from tennis_vote_private.verified_receipts_v1 r where r.token=i.token)) then
          return jsonb_build_object('status','cooldown','nextVoteAt',v_next,'serverNow',v_now);
       end if;
     end if;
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
   if p_provider<>'onlinesportmanagers' and not exists(
     select 1 from tennis_vote_private.verified_receipts_v1 r
     where r.token=i.token and r.user_id=p_user and r.provider=p_provider
   ) then return jsonb_build_object('status','awaiting_verification','serverNow',v_now);end if;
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
   v_result:=case when p_provider='onlinesportmanagers' then 'self_confirmed' else 'verified' end;
 end if;
 return jsonb_build_object('status',v_result,'enrolled',true,'serverNow',v_now,'enabledProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where enabled),'[]'::jsonb),'cycle',a.cycle,'streak',a.streak,
   'pendingCoins',a.pending_coins,'monthlyPaid',a.monthly_paid,'lastCompleted',a.last_completed,'paid',v_paid,
   'completed',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_events_v1 where user_id=p_user and vote_day=v_day),'[]'::jsonb),
   'pendingIntents',coalesce((select jsonb_agg(jsonb_build_object('provider',provider,'token',token,'claim_after',started_at+interval '30 seconds','expires_at',started_at+interval '30 minutes','verified',provider='onlinesportmanagers' or exists(select 1 from tennis_vote_private.verified_receipts_v1 r where r.token=tennis_vote_intents_v1.token))) from public.tennis_vote_intents_v1
     where user_id=p_user and claimed_at is null and started_at+interval '30 minutes'>v_now and (provider='onlinesportmanagers' or (started_at at time zone 'UTC')::date=v_day)),'[]'::jsonb),
   'providerNextAt',coalesce((select jsonb_object_agg(provider,next_at) from (select provider,max(next_vote_at) next_at from tennis_vote_private.verified_receipts_v1 where user_id=p_user group by provider) cooldowns),'{}'::jsonb),
   'optionalConfirmedAt',v_optional,'optionalNextAt',v_optional+interval '120 hours');
end
$fn$;

-- Do not reset streaks while verification is unconfigured; retain earned access and prune history safely.
create or replace function public.tennis_vote_maintenance_v1(p_limit integer default 200)
returns jsonb language plpgsql security invoker set search_path='' as $maint$
declare u uuid; d date:=(clock_timestamp() at time zone 'UTC')::date;
 lim integer:=greatest(1,least(coalesce(p_limit,200),500)); reset_count integer:=0; reminder_count integer:=0;
 premium_count integer; history_count integer; notice_result jsonb; n integer;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('tennis-vote-maintenance-v1',0)) then return jsonb_build_object('status','busy');end if;
 perform 1 from public.tennis_vote_rollout_v1 where id for share;
 perform 1 from public.tennis_vote_providers_v1 order by provider for share;
 if exists(select 1 from public.tennis_vote_rollout_v1 where enabled)
 and (select count(*) from public.tennis_vote_providers_v1 where required)=6
 and not exists(select 1 from public.tennis_vote_providers_v1 where required and (not enabled or not verification_ready)) then
  for u in select user_id from public.tennis_vote_accounts_v1 where not suspended and last_completed<d-1 order by last_completed,user_id limit lim
  loop
   if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then
    update public.tennis_vote_accounts_v1 set cycle=0,streak=0,pending_coins=0,monthly_paid=0,last_completed=null
    where user_id=u and not suspended and last_completed<d-1;
    get diagnostics n=row_count; reset_count:=reset_count+n;
   end if;
  end loop;
  if extract(hour from clock_timestamp() at time zone 'UTC')>=21 then
   for u in select a.user_id from public.tennis_vote_accounts_v1 a where not a.suspended and a.streak>0 and a.last_completed=d-1
    and not exists(select 1 from public.tennis_vote_notice_outbox_v1 o where o.user_id=a.user_id and o.event_key='tennis-vote:v1:reminder:'||d::text)
    order by a.user_id limit lim
   loop
    if pg_try_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||u::text,0)) then
     if exists(select 1 from public.tennis_vote_accounts_v1 where user_id=u and not suspended and streak>0 and last_completed=d-1) then
      perform tennis_vote_private.queue_notice(u,'reminder',d::text); reminder_count:=reminder_count+1;
     end if;
    end if;
   end loop;
  end if;
 end if;
 -- Earned Premium and committed notifications continue even when new votes are disabled.
 premium_count:=public.tennis_vote_premium_maintenance_v1(lim);
 history_count:=tennis_vote_private.prune_coverage_history_v1(lim);
 notice_result:=public.tennis_vote_flush_notices_v1(lim);
 return jsonb_build_object('status','ok','reset',reset_count,'reminders',reminder_count,'premium',premium_count,'coveragePruned',history_count,'notices',notice_result);
end $maint$;
-- END docs/tennis-vote-verified-receipts-review.sql

-- Fail closed: verify initial installed state before the enclosing transaction commits.
DO $postflight$
BEGIN
 IF (SELECT count(*) FROM public.tennis_vote_rollout_v1 WHERE id AND NOT enabled)<>1
 OR (SELECT count(*) FROM public.tennis_vote_providers_v1 WHERE required)<>6
 OR EXISTS(SELECT 1 FROM public.tennis_vote_providers_v1 WHERE enabled OR verification_ready)
 OR EXISTS(SELECT 1 FROM public.tennis_vote_accounts_v1)
 THEN RAISE EXCEPTION 'TVC initial rollout not safely disabled'; END IF;
 IF has_function_privilege('authenticated','public.tennis_vote_action_v1(uuid,text,text,uuid,boolean)','EXECUTE')
 OR has_function_privilege('anon','public.tennis_vote_action_v1(uuid,text,text,uuid,boolean)','EXECUTE')
 OR has_function_privilege('authenticated','public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text)','EXECUTE')
 OR has_function_privilege('authenticated','public.tennis_vote_maintenance_v1(integer)','EXECUTE')
 OR has_function_privilege('authenticated','public.tennis_vote_record_verified_v1(text,uuid,timestamptz,text)','EXECUTE')
 OR has_table_privilege('authenticated','tennis_vote_private.verified_receipts_v1','INSERT')
 OR has_table_privilege('authenticated','public.tennis_vote_premium_awards_v1','INSERT')
 OR NOT has_table_privilege('authenticated','public.tennis_vote_premium_awards_v1','SELECT')
 OR NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.tennis_vote_premium_awards_v1'::regclass AND relrowsecurity)
 THEN RAISE EXCEPTION 'TVC permission contract failed'; END IF;
END
$postflight$;
