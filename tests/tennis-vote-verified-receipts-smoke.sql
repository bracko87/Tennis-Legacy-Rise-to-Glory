-- Disposable verification-only regression on fully integrated release fixture.
-- This file runs inside the existing exact-source test transaction.
do $verify$
begin
 if has_function_privilege('authenticated','public.tennis_vote_record_verified_v1(text,uuid,timestamptz,text)','EXECUTE') or has_table_privilege('authenticated','tennis_vote_private.verified_receipts_v1','INSERT') then raise exception 'receipt forge privilege';end if;
end
$verify$;
update public.tennis_vote_rollout_v1 set enabled=true;
update public.tennis_vote_providers_v1 set enabled=true,policy_evidence='synthetic callback fixture' where required;
set local role service_role;
do $verify$
declare u uuid:='00000000-0000-4000-8000-000000000005'; r jsonb;
begin
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 if r->>'status'<>'disabled' then raise exception 'unconfigured providers enabled';end if;
end
$verify$;
reset role;
update public.tennis_vote_providers_v1 set verification_ready=true where required;
set local role service_role;
do $verify$
declare u uuid:='00000000-0000-4000-8000-000000000005'; k uuid; r jsonb;
begin
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 if r->>'enrolled'<>'true' then raise exception 'fixture enroll failed';end if;
 r:=public.tennis_vote_action_v1(u,'start','arena_top100');k:=(r->>'token')::uuid;
 update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token=k;
 r:=public.tennis_vote_action_v1(u,'claim','arena_top100',k,true);
 if r->>'status'<>'awaiting_verification' then raise exception 'unverified reward path %',r;end if;
 r:=public.tennis_vote_record_verified_v1('browsergamestop',k,clock_timestamp()+interval '24 hours','synthetic-wrong-provider');
 if r->>'status'<>'invalid_intent' then raise exception 'cross-provider proof accepted';end if;
 r:=public.tennis_vote_record_verified_v1('arena_top100',k,clock_timestamp()+interval '12 hours','synthetic-arena-event');
 if r->>'status'<>'verified' then raise exception 'trusted receipt rejected %',r;end if;
 r:=public.tennis_vote_record_verified_v1('arena_top100',k,clock_timestamp()+interval '12 hours','synthetic-arena-event');
 if r->>'status'<>'duplicate' then raise exception 'receipt replay not idempotent';end if;
 r:=public.tennis_vote_action_v1(u,'claim','arena_top100',k,true);
 if r->>'status'<>'verified' then raise exception 'verified claim failed %',r;end if;
 r:=public.tennis_vote_action_v1(u,'claim','arena_top100',k,true);
 if r->>'status'<>'duplicate' then raise exception 'verified claim replay';end if;
 -- Model a UTC-day rollover without changing the provider's rolling cooldown.
 update public.tennis_vote_events_v1 set vote_day=(clock_timestamp() at time zone 'UTC')::date-1 where user_id=u and provider='arena_top100';
 r:=public.tennis_vote_action_v1(u,'start','arena_top100');
 if r->>'status'<>'cooldown' then raise exception 'provider cooldown ignored %',r;end if;
end
$verify$;
reset role;
update public.tennis_vote_rollout_v1 set enabled=false;
update public.tennis_vote_providers_v1 set enabled=false,verification_ready=false;
