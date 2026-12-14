-- ProPeloton-style manual confirmations; never external proof.
-- No callbacks, external voting API or automated votes.
-- Each provider is disabled until its rules permit the proposed manual reward flow.
alter table public.tennis_vote_providers_v1 add column self_claim_allowed boolean not null default false;
alter table public.tennis_vote_events_v1 add column confirmation_method text not null default 'self_confirmed'
 check(confirmation_method='self_confirmed');
-- A popup receipt is created only after the actual wallet and ledger write.
-- All three writes are in the same transaction. An acknowledgement never pays.
create table tennis_vote_private.reward_receipts_v1 (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 reference_id text not null unique,
 created_at timestamptz not null default clock_timestamp(),
 acknowledged_at timestamptz,
 check(reference_id like 'tennis-vote:v1:%')
);
create index tennis_vote_reward_pending_v1 on tennis_vote_private.reward_receipts_v1(user_id,created_at,id) where acknowledged_at is null;
alter table tennis_vote_private.reward_receipts_v1 enable row level security;
revoke all on tennis_vote_private.reward_receipts_v1 from public,anon,authenticated,service_role;
grant select,insert,update on tennis_vote_private.reward_receipts_v1 to service_role;
create function tennis_vote_private.pending_reward_receipts_v1(p_user uuid)
returns jsonb language sql stable security invoker set search_path='' as $receipts$
 select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'amount',r.amount,'balanceAfter',r.balance_after,'reference',r.reference_id) order by r.created_at,r.id),'[]'::jsonb)
 from (
  select p.id,p.reference_id,p.created_at,l.amount,l.balance_after
  from tennis_vote_private.reward_receipts_v1 p
  join public.coin_ledger l on l.reference_id=p.reference_id and l.user_id=p.user_id
  where p.user_id=p_user and p.acknowledged_at is null and l.amount>0 and l.entry_type='promo'
  order by p.created_at,p.id limit 10
 ) r;
$receipts$;
revoke all on function tennis_vote_private.pending_reward_receipts_v1(uuid) from public,anon,authenticated;
grant execute on function tennis_vote_private.pending_reward_receipts_v1(uuid) to service_role;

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
begin
 if p_action is null or p_action not in ('status','enroll','start','claim','reward_ack') then raise exception 'unsupported action'; end if;
 if not tennis_vote_private.is_eligible(p_user) then
   return jsonb_build_object('status','ineligible');
 end if;
 -- Acknowledgement is account-scoped and remains available when new rewards
 -- are disabled or the participant is suspended. It cannot grant Coins.
 if p_action='reward_ack' then
   if p_token is null or not exists(select 1 from tennis_vote_private.reward_receipts_v1 where id=p_token and user_id=p_user) then
     return jsonb_build_object('status','invalid_receipt');
   end if;
   update tennis_vote_private.reward_receipts_v1 set acknowledged_at=coalesce(acknowledged_at,clock_timestamp()) where id=p_token and user_id=p_user;
   return jsonb_build_object('status','ok','rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user));
 end if;
 -- Lock rollout and roster against concurrent administrative changes.
 perform 1 from public.tennis_vote_rollout_v1 where id for share;
 perform 1 from public.tennis_vote_providers_v1 order by provider for share;
 if not exists(select 1 from public.tennis_vote_rollout_v1 where id and enabled)
   or (select count(*) from public.tennis_vote_providers_v1 where required)<>6
   or exists(select 1 from public.tennis_vote_providers_v1 where required and (not enabled or not self_claim_allowed)) then
   return jsonb_build_object('status','disabled','rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user));
 end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0));
 -- Refresh time AFTER the per-account lock, including the UTC day.
 v_now:=clock_timestamp(); v_day:=(v_now at time zone 'UTC')::date;
 if p_action='enroll' and p_confirmed is true then
   insert into public.tennis_vote_accounts_v1(user_id) values(p_user) on conflict do nothing;
 end if;
 select * into a from public.tennis_vote_accounts_v1 where user_id=p_user for update;
 if not found then return jsonb_build_object('status','ok','enrolled',false,'serverNow',v_now,'enabledProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where enabled),'[]'::jsonb)); end if;
 if a.suspended then return jsonb_build_object('status','suspended','enrolled',true,'rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user)); end if;
 if a.last_completed<v_day-1 then
   update public.tennis_vote_accounts_v1 set cycle=0,streak=0,pending_coins=0,monthly_paid=0,last_completed=null
   where user_id=p_user returning * into a;
 end if;
 select confirmed_at into v_optional from public.tennis_vote_optional_v1 where user_id=p_user;
 if p_action in ('start','claim') then
   if p_provider is null or not exists(select 1 from public.tennis_vote_providers_v1 where provider=p_provider and enabled and self_claim_allowed and (required or provider='onlinesportmanagers')) then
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
     insert into public.tennis_vote_events_v1(user_id,provider,vote_day,confirmed_at,token,confirmation_method)
     values(p_user,p_provider,v_day,v_now,i.token,'self_confirmed');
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
         insert into tennis_vote_private.reward_receipts_v1(user_id,reference_id) values(p_user,v_reference);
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
   'rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user),
   'completed',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_events_v1 where user_id=p_user and vote_day=v_day),'[]'::jsonb),
   'pendingIntents',coalesce((select jsonb_agg(jsonb_build_object('provider',provider,'token',token,'claim_after',started_at+interval '30 seconds','expires_at',started_at+interval '30 minutes')) from public.tennis_vote_intents_v1
     where user_id=p_user and claimed_at is null and started_at+interval '30 minutes'>v_now and (provider='onlinesportmanagers' or (started_at at time zone 'UTC')::date=v_day)),'[]'::jsonb),
   'optionalConfirmedAt',v_optional,'optionalNextAt',v_optional+interval '120 hours');
end
$fn$;

-- Preserve integrated Premium history maintenance even with new rewards disabled.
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
 and not exists(select 1 from public.tennis_vote_providers_v1 where required and (not enabled or not self_claim_allowed)) then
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
