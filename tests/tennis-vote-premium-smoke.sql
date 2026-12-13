begin;
-- Test only synthetic users. No activation of production rollout.
do $$
begin
 if has_schema_privilege('service_role','control_center_private','USAGE') then raise exception 'incorrect launch permissions';end if;
 if has_function_privilege('authenticated','public.tennis_vote_sync_premium_v1(uuid)','EXECUTE') then raise exception 'client may activate arbitrary awards';end if;
 if has_table_privilege('authenticated','public.tennis_vote_premium_awards_v1','INSERT') then raise exception 'client may forge award';end if;
end $$;
set local role service_role;
insert into public.tennis_vote_accounts_v1(user_id) values
 ('00000000-0000-4000-8000-000000000001'),
 ('00000000-0000-4000-8000-000000000002'),
 ('00000000-0000-4000-8000-000000000004');
insert into public.tennis_vote_premium_awards_v1(user_id,earned_on)
 select user_id,current_date from public.tennis_vote_accounts_v1;
do $$
declare f uuid:='00000000-0000-4000-8000-000000000001';
 p uuid:='00000000-0000-4000-8000-000000000002';
 t uuid:='00000000-0000-4000-8000-000000000004';
begin
 if not tennis_vote_private.has_earned_premium(f) then raise exception 'free user not activated';end if;
 if tennis_vote_private.has_earned_premium(p) or tennis_vote_private.has_earned_premium(t) then raise exception 'paid/trial voucher not queued';end if;
 if (select count(*) from public.tennis_vote_premium_awards_v1 where active_since is null and remaining_seconds=864000)<>2 then raise exception 'queued duration wrong';end if;
 -- A repeat award waits behind the active one.
 insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) values(f,current_date+30);
 if (select count(*) from public.tennis_vote_premium_awards_v1 where user_id=f and active_since is not null)<>1 then raise exception 'overlapping entitlement';end if;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $$
declare v jsonb;
begin
 v:=public.get_my_tennis_vote_premium_v1();
 if v->>'active'<>'true' or (v->>'queued_seconds')::numeric<>864000 then raise exception 'own status wrong %',v;end if;
 if not public.has_active_premium_v1() then raise exception 'central authorization missing';end if;
 if (select count(*) from public.tennis_vote_premium_awards_v1)<>2 then raise exception 'RLS leaks another account';end if;
end $$;
reset role;
-- Simulate existing paid membership and trial ending without changing grant duration.
update public.premium_memberships set current_period_end=now()-interval '1 second' where user_id='00000000-0000-4000-8000-000000000002';
update public.tennis_premium_trials_v1 set started_at=now()-interval '8 days',expires_at=now()-interval '1 day' where user_id='00000000-0000-4000-8000-000000000004';
set local role service_role;
select public.tennis_vote_premium_maintenance_v1(200);
do $$
begin
 if (select count(*) from public.tennis_vote_premium_awards_v1 where active_since is not null and remaining_seconds=864000)<>3 then raise exception 'automatic queue activation failed';end if;
end $$;
reset role;
-- Simulate a paid upgrade after two days of the first free award.
update public.tennis_vote_premium_awards_v1 set active_since=now()-interval '2 days'
 where user_id='00000000-0000-4000-8000-000000000001' and active_since is not null;
insert into public.premium_memberships(user_id,plan_code,status,current_period_start,current_period_end,monthly_coin_reward)
 values('00000000-0000-4000-8000-000000000001','premium','active',now()-interval '1 day',now()+interval '29 days',30);
set local role service_role;
select public.tennis_vote_premium_maintenance_v1(200);
do $$
begin
 if (select remaining_seconds from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000001' and earned_on=current_date)<>777600 then raise exception 'paid overlap consumed voucher';end if;
 if (select count(*) from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000001' and active_since is not null)<>0 then raise exception 'paid upgrade did not pause earned access';end if;
end $$;
reset role;
update public.premium_memberships set current_period_end=now()-interval '1 second' where user_id='00000000-0000-4000-8000-000000000001';
set local role service_role;
select public.tennis_vote_premium_maintenance_v1(200);
-- Expire first block, activate second, then expire second.
update public.tennis_vote_premium_awards_v1 set active_since=now()-interval '11 days'
 where user_id='00000000-0000-4000-8000-000000000001' and active_since is not null;
select public.tennis_vote_premium_maintenance_v1(200);
do $$
begin
 if not exists(select 1 from public.tennis_vote_premium_awards_v1 where user_id='00000000-0000-4000-8000-000000000001' and earned_on=current_date+30 and active_since is not null and remaining_seconds=864000) then raise exception 'second voucher not activated';end if;
end $$;
update public.tennis_vote_premium_awards_v1 set active_since=now()-interval '11 days'
 where user_id='00000000-0000-4000-8000-000000000001' and active_since is not null;
select public.tennis_vote_premium_maintenance_v1(200);
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $$ begin
 if public.has_active_premium_v1() or public.get_my_tennis_vote_premium_v1()->>'active'<>'false' then raise exception 'expired reward retains access';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from public.billing_transactions)<>1 or (select sum(monthly_coin_reward) from public.premium_memberships)<>60 then raise exception 'billing changed';end if;
 if exists(select 1 from public.tennis_premium_trials_v1 where expires_at<>started_at+interval '7 days') then raise exception 'trial altered';end if;
 if exists(select 1 from public.coin_ledger) or exists(select 1 from public.user_wallets) then raise exception 'premium creates Coins';end if;
end $$;
rollback;
