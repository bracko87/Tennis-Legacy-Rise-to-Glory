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
