begin;
do $$
begin
 if (select count(*) from public.tennis_vote_notice_copy_v1)<>88 then raise exception 'localization incomplete';end if;
 if has_function_privilege('authenticated','public.tennis_vote_set_suspension_v1(uuid,uuid,boolean,text)','EXECUTE') then raise exception 'client admin access';end if;
 if has_table_privilege('authenticated','public.tennis_vote_notice_outbox_v1','SELECT') then raise exception 'outbox exposed';end if;
end $$;
update public.tennis_vote_rollout_v1 set enabled=true;
update public.tennis_vote_providers_v1 set enabled=true,policy_evidence='fixture' where required;
set local role service_role;
do $$
declare u uuid:='00000000-0000-4000-8000-000000000001';
 m uuid:='00000000-0000-4000-8000-000000000002';
 a uuid:='00000000-0000-4000-8000-000000000006';
 d date:=(clock_timestamp() at time zone 'UTC')::date;
 v jsonb; p text; k uuid;
begin
 perform public.tennis_vote_action_v1(u,'enroll',null,null,true);
 perform public.tennis_vote_action_v1(u,'enroll',null,null,true);
 perform public.tennis_vote_action_v1(m,'enroll',null,null,true);
 -- Simulate final daily milestone state as in engine tests.
 update public.tennis_vote_accounts_v1 set cycle=6,streak=6,pending_coins=6,last_completed=d-1 where user_id=u;
 for p in select provider from public.tennis_vote_providers_v1 where required loop
   v:=public.tennis_vote_action_v1(u,'start',p); k:=(v->>'token')::uuid;
   update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
   v:=public.tennis_vote_action_v1(u,'claim',p,k,true);
 end loop;
 if (select coins_balance from public.user_wallets where user_id=u)<>10 then raise exception 'wallet milestone failed';end if;
 if (select count(*) from public.tennis_vote_notice_outbox_v1 where user_id=u and code='day7')<>1 then raise exception 'missing day7 notice';end if;
 if (select count(*) from public.tennis_vote_notice_outbox_v1 where user_id=u and code='enrolled')<>1 then raise exception 'duplicate enrollment notice';end if;
 begin
  perform public.tennis_vote_set_suspension_v1(m,u,true,'not an administrator');
  raise exception 'unauthorized administrator accepted';
 exception when insufficient_privilege then null;
 end;
 if not public.tennis_vote_set_suspension_v1(a,u,true,'synthetic review') then raise exception 'suspend failed';end if;
 if public.tennis_vote_set_suspension_v1(a,u,true,'duplicate') then raise exception 'duplicate suspension';end if;
 if public.tennis_vote_action_v1(u,'status')->>'status'<>'suspended' then raise exception 'suspension not enforced';end if;
 if not public.tennis_vote_set_suspension_v1(a,u,false,'synthetic resolution') then raise exception 'restore failed';end if;
 if (select count(*) from public.tennis_vote_admin_audit_v1)<>2 then raise exception 'audit missing';end if;
 if (select coins_balance from public.user_wallets where user_id=u)<>10 then raise exception 'admin changed secured Coins';end if;
 -- Maintenance resets only stale progress and sends one reset notification.
 update public.tennis_vote_accounts_v1 set cycle=4,streak=11,pending_coins=6,monthly_paid=10,last_completed=d-2 where user_id=u;
 update public.tennis_vote_accounts_v1 set cycle=1,streak=1,last_completed=d-1 where user_id=m;
 insert into public.tennis_vote_premium_awards_v1(user_id,earned_on) values(m,d);
 if not exists(select 1 from public.tennis_vote_notice_outbox_v1 where user_id=m and code='premium_queued') then raise exception 'queued notice missing';end if;
end $$;
reset role;
insert into public.fixture_notice_failure values('community.vote.day7');
insert into public.notification_preferences values('00000000-0000-4000-8000-000000000002','community.vote.reminder',false);
set local role service_role;
select public.tennis_vote_maintenance_v1(200);
select public.tennis_vote_maintenance_v1(200);
do $$
declare u uuid:='00000000-0000-4000-8000-000000000001';
 m uuid:='00000000-0000-4000-8000-000000000002';
begin
 if (select streak from public.tennis_vote_accounts_v1 where user_id=u)<>0 then raise exception 'stale streak not reset';end if;
 if (select count(*) from public.tennis_vote_notice_outbox_v1 where user_id=u and code='reset')<>1 then raise exception 'reset notice duplicate/missing';end if;
 if not exists(select 1 from public.tennis_vote_notice_outbox_v1 where user_id=u and code='day7' and delivered_at is null and attempts=1) then raise exception 'failure not retriable';end if;
 if (select coins_balance from public.user_wallets where user_id=u)<>10 then raise exception 'delivery failure affected wallet';end if;
 perform tennis_vote_private.queue_notice(m,'reminder',(now() at time zone 'UTC')::date::text);
 perform tennis_vote_private.queue_notice(m,'reminder',(now() at time zone 'UTC')::date::text);
end $$;
reset role;
delete from public.fixture_notice_failure;
update public.tennis_vote_notice_outbox_v1 set next_attempt_at=now() where delivered_at is null;
set local role service_role;
select public.tennis_vote_flush_notices_v1(200);
select public.tennis_vote_flush_notices_v1(200);
reset role;
do $$
begin
 if (select count(*) from public.user_notifications where notification_code='community.vote.day7' and title='10 Coins gesichert')<>1 then raise exception 'German reward delivery failed';end if;
 if (select count(*) from public.user_notifications where notification_code='community.vote.premium_queued' and title='Zarađeni Premium na čekanju')<>1 then raise exception 'Serbian queue notice failed';end if;
 if exists(select 1 from public.user_notifications where notification_code='community.vote.reminder') then raise exception 'reminder preference ignored';end if;
 if exists(select 1 from public.tennis_vote_notice_outbox_v1 where delivered_at is null) then raise exception 'outbox not drained';end if;
end $$;
rollback;
