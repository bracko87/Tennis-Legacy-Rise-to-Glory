-- Run in a disposable transaction after configured roster migration.
\ir ../docs/tennis-vote-full-checklist-review.sql
UPDATE public.tennis_vote_providers_v1 SET required=(provider='browsergameradar');
UPDATE public.tennis_vote_providers_v1 SET enabled=true,self_claim_allowed=true,policy_evidence='synthetic local fixture' WHERE required;
UPDATE public.tennis_vote_rollout_v1 SET enabled=true;
SET LOCAL ROLE service_role;
DO $test$
DECLARE u uuid:='00000000-0000-4000-8000-000000000005'; other uuid:='00000000-0000-4000-8000-000000000006';r jsonb;k uuid;p text;
BEGIN
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 IF jsonb_array_length(r->'trackedProviders')<>7 OR r->'requiredProviders'<>'["browsergameradar"]'::jsonb THEN RAISE EXCEPTION 'tracking roster mismatch %',r; END IF;
 r:=public.tennis_vote_action_v1(u,'start','webgamecharts');
 IF r->>'status'<>'provider_disabled' THEN RAISE EXCEPTION 'unavailable site enabled';END IF;
 UPDATE public.tennis_vote_accounts_v1 SET cycle=6,streak=6,pending_coins=6,last_completed=(now() at time zone 'UTC')::date-1 WHERE user_id=u;
 FOREACH p IN ARRAY ARRAY['vote4us','webgamejp','browsergamestop','browsermmorpg','arena_top100','onlinesportmanagers'] LOOP
  r:=public.tennis_vote_action_v1(u,'start',p);k:=(r->>'token')::uuid;
  IF r->>'status'<>'started' THEN RAISE EXCEPTION 'start failed %',r; END IF;
  r:=public.tennis_vote_action_v1(u,'claim',p,k,true);
  IF r->>'status'<>'too_early' THEN RAISE EXCEPTION 'voluntary early claim %',r;END IF;
  UPDATE public.tennis_vote_intents_v1 SET started_at=clock_timestamp()-interval '31 seconds' WHERE token=k;
  r:=public.tennis_vote_action_v1(u,'claim',p,k,true);
  IF r->>'status'<>'self_confirmed' OR (r->>'paid')::int<>0 OR (r->>'streak')::int<>6 OR jsonb_array_length(r->'rewardReceipts')<>0 THEN RAISE EXCEPTION 'voluntary changed rewards %',r;END IF;
  r:=public.tennis_vote_action_v1(u,'claim',p,k,true);
  IF r->>'status' NOT IN ('duplicate','cooldown') THEN RAISE EXCEPTION 'voluntary duplicate %',r;END IF;
 END LOOP;
 r:=public.tennis_vote_action_v1(u,'status');
 IF jsonb_array_length(r->'completed')<>5 OR jsonb_array_length(r->'rewardCompleted')<>0 OR r->>'optionalConfirmedAt' IS NULL THEN RAISE EXCEPTION 'voluntary progress not persisted %',r; END IF;
 IF EXISTS(select 1 from public.coin_ledger where user_id=u and reference_id like 'tennis-vote:v1:%') THEN RAISE EXCEPTION 'voluntary ledger entry';END IF;
 r:=public.tennis_vote_action_v1(u,'start','browsergameradar');k:=(r->>'token')::uuid;
 UPDATE public.tennis_vote_intents_v1 SET started_at=clock_timestamp()-interval '31 seconds' WHERE token=k;
 r:=public.tennis_vote_action_v1(u,'claim','browsergameradar',k,true);
 IF (r->>'paid')::int<>10 OR jsonb_array_length(r->'completed')<>6 OR r->'rewardCompleted'<>'["browsergameradar"]'::jsonb OR (r->'rewardReceipts'->0->>'amount')::int<>10 THEN RAISE EXCEPTION 'reward completion %',r;END IF;
 IF (select count(*) from public.coin_ledger where user_id=u and reference_id like 'tennis-vote:v1:%')<>1 THEN RAISE EXCEPTION 'ledger count';END IF;
END
$test$;
RESET ROLE;
