-- Incremental active-rollout-safe tracking fix. Does not change the required roster, existing wallet or awards.
DO $guard$
BEGIN
 IF (select md5(prosrc) from pg_proc where oid=to_regprocedure('public.tennis_vote_action_v1(uuid,text,text,uuid,boolean)')) IS DISTINCT FROM '2f76620c3fb3b8c4d71ce8609bfd8c79' THEN RAISE EXCEPTION 'TVC source drift'; END IF;
 PERFORM 1 FROM public.tennis_vote_rollout_v1 WHERE id FOR UPDATE;
 PERFORM 1 FROM public.tennis_vote_providers_v1 ORDER BY provider FOR UPDATE;
END
$guard$;
ALTER TABLE public.tennis_vote_events_v1 ADD COLUMN counts_for_rewards boolean NOT NULL DEFAULT true;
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
 v_reward_provider boolean:=false;
 v_next_confirmation jsonb;
 v_tracked jsonb;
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
   or (select count(*) from public.tennis_vote_providers_v1 where required) not between 1 and 6
   or exists(select 1 from public.tennis_vote_providers_v1 where required and (not enabled or not self_claim_allowed)) then
   return jsonb_build_object('status','disabled','rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user));
 end if;
 perform pg_advisory_xact_lock(hashtextextended('tennis-vote-v1:'||p_user::text,0));
 -- Refresh time AFTER the per-account lock, including the UTC day.
 v_now:=clock_timestamp(); v_day:=(v_now at time zone 'UTC')::date;
 select coalesce(jsonb_agg(provider order by provider),'[]'::jsonb) into v_tracked
 from public.tennis_vote_providers_v1 where (required and enabled and self_claim_allowed)
 or (not required and provider in ('vote4us','webgamejp','browsergamestop','browsermmorpg','arena_top100','onlinesportmanagers','browsergameradar'));
 select coalesce(jsonb_object_agg(provider,next_at),'{}'::jsonb) into v_next_confirmation
 from (select provider,max(confirmed_at)+interval '24 hours' as next_at from public.tennis_vote_events_v1
 where user_id=p_user and provider='browsergamestop' group by provider having max(confirmed_at)+interval '24 hours'>v_now) c;
 if p_action='enroll' and p_confirmed is true then
   insert into public.tennis_vote_accounts_v1(user_id) values(p_user) on conflict do nothing;
 end if;
 select * into a from public.tennis_vote_accounts_v1 where user_id=p_user for update;
 if not found then return jsonb_build_object('status','ok','enrolled',false,'serverNow',v_now,'enabledProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where enabled and self_claim_allowed and (required or provider='onlinesportmanagers')),'[]'::jsonb),'requiredProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where required),'[]'::jsonb),'trackedProviders',v_tracked,'nextConfirmationAt',v_next_confirmation); end if;
 if a.suspended then return jsonb_build_object('status','suspended','enrolled',true,'rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user)); end if;
 if a.last_completed<v_day-1 then
   update public.tennis_vote_accounts_v1 set cycle=0,streak=0,pending_coins=0,monthly_paid=0,last_completed=null
   where user_id=p_user returning * into a;
 end if;
 select confirmed_at into v_optional from public.tennis_vote_optional_v1 where user_id=p_user;
 if p_action in ('start','claim') then
   if p_provider is null or not (v_tracked ? p_provider) then
     return jsonb_build_object('status','provider_disabled');
   end if;
   select required and enabled and self_claim_allowed into v_reward_provider
   from public.tennis_vote_providers_v1 where provider=p_provider;
   -- Voluntary check-ins are never wallet-eligible, even if a future roster changes.
   if p_provider='browsergamestop' and v_next_confirmation ? p_provider then
     return jsonb_build_object('status','cooldown','nextAt',v_next_confirmation->p_provider);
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
     insert into public.tennis_vote_events_v1(user_id,provider,vote_day,confirmed_at,token,confirmation_method,counts_for_rewards)
     values(p_user,p_provider,v_day,v_now,i.token,'self_confirmed',v_reward_provider);
     if v_reward_provider and a.last_completed is distinct from v_day and not exists(
       select 1 from public.tennis_vote_providers_v1 p where p.required
       and not exists(select 1 from public.tennis_vote_events_v1 e where e.user_id=p_user and e.provider=p.provider and e.vote_day=v_day and e.counts_for_rewards)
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
   if p_provider='browsergamestop' then v_next_confirmation:=jsonb_build_object(p_provider,v_now+interval '24 hours');end if;
 end if;
 return jsonb_build_object('status',v_result,'enrolled',true,'serverNow',v_now,'enabledProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where enabled and self_claim_allowed and (required or provider='onlinesportmanagers')),'[]'::jsonb),'requiredProviders',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_providers_v1 where required),'[]'::jsonb),'trackedProviders',v_tracked,'nextConfirmationAt',v_next_confirmation,'cycle',a.cycle,'streak',a.streak,
   'pendingCoins',a.pending_coins,'monthlyPaid',a.monthly_paid,'lastCompleted',a.last_completed,'paid',v_paid,
   'rewardReceipts',tennis_vote_private.pending_reward_receipts_v1(p_user),
   'completed',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_events_v1 where user_id=p_user and vote_day=v_day),'[]'::jsonb),
   'rewardCompleted',coalesce((select jsonb_agg(provider order by provider) from public.tennis_vote_events_v1 where user_id=p_user and vote_day=v_day and counts_for_rewards),'[]'::jsonb),
   'pendingIntents',coalesce((select jsonb_agg(jsonb_build_object('provider',provider,'token',token,'claim_after',started_at+interval '30 seconds','expires_at',started_at+interval '30 minutes')) from public.tennis_vote_intents_v1
     where user_id=p_user and claimed_at is null and started_at+interval '30 minutes'>v_now and (provider='onlinesportmanagers' or (started_at at time zone 'UTC')::date=v_day)),'[]'::jsonb),
   'optionalConfirmedAt',v_optional,'optionalNextAt',v_optional+interval '120 hours');
end
$fn$;

