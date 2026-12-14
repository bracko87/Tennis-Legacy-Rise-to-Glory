begin;
-- Verify security and default-off state as the actual production-style server role.
do $$ begin
 if has_table_privilege('service_role','auth.users','SELECT') then raise exception 'fixture must model production auth restriction'; end if;
 if has_function_privilege('authenticated','public.tennis_vote_action_v1(uuid,text,text,uuid,boolean)','EXECUTE') then raise exception 'authenticated can call reward RPC'; end if;
 if has_table_privilege('authenticated','public.tennis_vote_accounts_v1','INSERT') then raise exception 'client can write accounts'; end if;
end $$;
set local role service_role;
do $$
declare u uuid:='00000000-0000-4000-8000-000000000001'; v jsonb;
begin
 v:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 if v->>'status'<>'disabled' then raise exception 'default rollout not disabled: %',v; end if;
end $$;
reset role;
update public.tennis_vote_rollout_v1 set enabled=true;
update public.tennis_vote_providers_v1 set enabled=true,policy_evidence='synthetic fixture only' where required or provider='onlinesportmanagers';
-- A single unavailable required site must prevent the whole challenge from starting.
update public.tennis_vote_providers_v1 set enabled=false where provider='webgamejp';
set local role service_role;
do $$ begin
 if public.tennis_vote_action_v1('00000000-0000-4000-8000-000000000001','enroll',null,null,true)->>'status'<>'disabled' then raise exception 'partial roster enabled'; end if;
end $$;
reset role;
update public.tennis_vote_providers_v1 set enabled=true where provider='webgamejp';
set local role service_role;
do $$
declare
 u uuid:='00000000-0000-4000-8000-000000000001';
 m uuid:='00000000-0000-4000-8000-000000000002';
 g uuid:='00000000-0000-4000-8000-000000000003';
 x uuid:='00000000-0000-4000-8000-000000000004';
 d date:=(clock_timestamp() at time zone 'UTC')::date;
 v jsonb; k uuid; p text;
begin
 if public.tennis_vote_action_v1(g,'enroll',null,null,true)->>'status'<>'ineligible' then raise exception 'guest eligible';end if;
 if public.tennis_vote_action_v1(u,'enroll',null,null,false)->>'enrolled'<>'false' then raise exception 'missing consent allowed';end if;
 perform public.tennis_vote_action_v1(u,'enroll',null,null,true);
 perform public.tennis_vote_action_v1(m,'enroll',null,null,true);
 perform public.tennis_vote_action_v1(x,'enroll',null,null,true);
 update public.tennis_vote_accounts_v1 set cycle=6,streak=6,pending_coins=6,last_completed=d-1 where user_id=u;
 update public.tennis_vote_accounts_v1 set cycle=1,streak=29,pending_coins=0,monthly_paid=40,last_completed=d-1 where user_id=m;
 update public.tennis_vote_accounts_v1 set cycle=4,streak=11,pending_coins=6,monthly_paid=10,last_completed=d-2 where user_id=x;
 insert into public.user_wallets(user_id,coins_balance,lifetime_coins_earned) values(u,100,100),(m,140,140),(x,110,110);
 v:=public.tennis_vote_action_v1(x,'status');
 if (v->>'streak')::int<>0 or (v->>'pendingCoins')::int<>0 or (select coins_balance from public.user_wallets where user_id=x)<>110 then raise exception 'reset failed %',v; end if;
 v:=public.tennis_vote_action_v1(u,'start','vote4us');
 k:=(v->>'token')::uuid;
 if k is null then raise exception 'start failed %',v; end if;
 if public.tennis_vote_action_v1(u,'claim','vote4us',k,true)->>'status'<>'too_early' then raise exception 'early claim allowed'; end if;
 if public.tennis_vote_action_v1(m,'claim','vote4us',k,true)->>'status'<>'invalid_intent' then raise exception 'cross-account token accepted'; end if;
 if (public.tennis_vote_action_v1(u,'status')->'pendingIntents'->0->>'token')::uuid<>k then raise exception 'pending status lost';end if;
 for p in select provider from public.tennis_vote_providers_v1 where required order by provider loop
   v:=public.tennis_vote_action_v1(u,'start',p);
   k:=(v->>'token')::uuid;
   update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
   v:=public.tennis_vote_action_v1(u,'claim',p,k,true);
   if v->>'status'<>'self_confirmed' then raise exception 'weekly claim failed %',v;end if;
   if public.tennis_vote_action_v1(u,'claim',p,k,true)->>'status'<>'duplicate' then raise exception 'duplicate accepted';end if;
   v:=public.tennis_vote_action_v1(m,'start',p);
   k:=(v->>'token')::uuid;
   update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
   v:=public.tennis_vote_action_v1(m,'claim',p,k,true);
   if v->>'status'<>'self_confirmed' then raise exception 'monthly claim failed %',v;end if;
 end loop;
 if (select coins_balance from public.user_wallets where user_id=u)<>110 or (select coins_balance from public.user_wallets where user_id=m)<>145 then raise exception 'settlement wrong';end if;
 if (select count(*) from public.coin_ledger)<>2 or (select sum(amount) from public.coin_ledger)<>15 then raise exception 'ledger wrong';end if;
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id=m and days=10) then raise exception 'premium handoff absent';end if;
 v:=public.tennis_vote_action_v1(u,'start','onlinesportmanagers');
 k:=(v->>'token')::uuid;
 update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
 v:=public.tennis_vote_action_v1(u,'claim','onlinesportmanagers',k,true);
 if v->>'optionalConfirmedAt' is null or (v->>'optionalNextAt')::timestamptz-(v->>'optionalConfirmedAt')::timestamptz<>interval '120 hours' then raise exception 'optional rating incorrect %',v; end if;
 if (select count(*) from public.tennis_vote_events_v1)<>12 or (select count(*) from public.coin_ledger)<>2 then raise exception 'optional modified reward events';end if;
end $$;
-- Held rewards must not reach the wallet before day seven.
do $$
declare
 a uuid:='00000000-0000-4000-8000-000000000005';
 b uuid:='00000000-0000-4000-8000-000000000006';
 u uuid; p text; k uuid; v jsonb;
 d date:=(clock_timestamp() at time zone 'UTC')::date;
begin
 foreach u in array array[a,b] loop
   perform public.tennis_vote_action_v1(u,'enroll',null,null,true);
   insert into public.user_wallets(user_id,coins_balance,lifetime_coins_earned) values(u,100,100);
   update public.tennis_vote_accounts_v1 set cycle=case when u=a then 1 else 3 end,streak=case when u=a then 1 else 3 end,pending_coins=case when u=a then 0 else 3 end,last_completed=d-1 where user_id=u;
   v:=public.tennis_vote_action_v1(u,'start','vote4us');
   k:=(v->>'token')::uuid;
   update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 minutes' where token=k;
   if public.tennis_vote_action_v1(u,'claim','vote4us',k,true)->>'status'<>'expired' then raise exception 'expired intent accepted'; end if;
   for p in select provider from public.tennis_vote_providers_v1 where required order by provider loop
     v:=public.tennis_vote_action_v1(u,'start',p);
     k:=(v->>'token')::uuid;
     update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
     if public.tennis_vote_action_v1(u,'claim',p,k,false)->>'status'<>'invalid_intent' then raise exception 'claim without confirmation accepted';end if;
     v:=public.tennis_vote_action_v1(u,'claim',p,k,true);
     if v->>'status'<>'self_confirmed' then raise exception 'milestone claim failed %',v; end if;
   end loop;
   if (v->>'pendingCoins')::int<>(case when u=a then 3 else 6 end) then raise exception 'held milestone incorrect %',v; end if;
   if (select coins_balance from public.user_wallets where user_id=u)<>100 or exists(select 1 from public.coin_ledger where user_id=u) then raise exception 'premature reward payout'; end if;
 end loop;
end $$;
rollback;
