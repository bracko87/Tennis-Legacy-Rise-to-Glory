-- Exercise the preactivation upgrade before existing full six-site regressions.
SAVEPOINT configured_roster;
\ir ../docs/tennis-vote-configured-roster-review.sql
UPDATE public.tennis_vote_providers_v1 SET required=(provider='browsergameradar');
UPDATE public.tennis_vote_providers_v1 SET enabled=true,self_claim_allowed=true,policy_evidence='disposable synthetic fixture only' WHERE required;
UPDATE public.tennis_vote_rollout_v1 SET enabled=true;
SET LOCAL ROLE service_role;
DO $test$
DECLARE u uuid:='00000000-0000-4000-8000-000000000005';r jsonb;k uuid;
BEGIN
 r:=public.tennis_vote_action_v1(u,'enroll',null,null,true);
 IF r->>'enrolled'<>'true' OR r->'requiredProviders'<>'["browsergameradar"]'::jsonb THEN RAISE EXCEPTION 'one-site roster enrollment %',r; END IF;
 r:=public.tennis_vote_action_v1(u,'start','webgamejp');
 IF r->>'status'<>'provider_disabled' THEN RAISE EXCEPTION 'optional site could claim'; END IF;
 UPDATE public.tennis_vote_accounts_v1 SET cycle=6,streak=6,pending_coins=6,last_completed=(now() at time zone 'UTC')::date-1 WHERE user_id=u;
 r:=public.tennis_vote_action_v1(u,'start','browsergameradar');k:=(r->>'token')::uuid;
 UPDATE public.tennis_vote_intents_v1 SET started_at=clock_timestamp()-interval '31 seconds' WHERE token=k;
 r:=public.tennis_vote_action_v1(u,'claim','browsergameradar',k,true);
 IF (r->>'paid')::int<>10 OR (r->'rewardReceipts'->0->>'amount')::int<>10 THEN RAISE EXCEPTION 'single site reward failed %',r;END IF;
 IF (SELECT count(*) FROM public.coin_ledger WHERE user_id=u AND reference_id LIKE 'tennis-vote:v1:%')<>1 THEN RAISE EXCEPTION 'ledger missing';END IF;
 r:=public.tennis_vote_action_v1(u,'claim','browsergameradar',k,true);
 IF r->>'status'<>'duplicate' THEN RAISE EXCEPTION 'duplicate claim allowed'; END IF;
END
$test$;
RESET ROLE;
ROLLBACK TO SAVEPOINT configured_roster;
RELEASE SAVEPOINT configured_roster;
SAVEPOINT full_checklist;
\ir ../docs/tennis-vote-configured-roster-review.sql
\ir tennis-vote-full-checklist-smoke.sql
ROLLBACK TO SAVEPOINT full_checklist;
RELEASE SAVEPOINT full_checklist;
