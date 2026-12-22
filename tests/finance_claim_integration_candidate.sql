BEGIN;
-- Candidate only. Install and activate separately after integrated testing.
CREATE OR REPLACE FUNCTION private.tennis_recovery_hotel_claim_v1(p_player uuid,p_key text,p_amount bigint,p_day integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE b bigint; c record;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN NULL; END IF;
 IF p_amount<=0 OR p_key NOT LIKE 'tournament-hotel:%' OR p_day IS NULL THEN RAISE EXCEPTION 'Invalid hotel claim'; END IF;
 SELECT balance INTO STRICT b FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player AND bankruptcy_day IS NOT NULL) THEN RETURN NULL; END IF;
 SELECT * INTO c FROM private.tennis_recovery_debt_claims_v1 WHERE player_id=p_player AND claim_key=p_key;
 IF FOUND THEN RETURN jsonb_build_object('status','deferred_debt','amount',-c.amount,'remaining',c.remaining,'balance',b); END IF;
 IF b>=p_amount THEN RETURN NULL; END IF;
 INSERT INTO private.tennis_recovery_debt_claims_v1(player_id,claim_key,amount,remaining,created_day) VALUES(p_player,p_key,p_amount,p_amount,p_day);
 RETURN jsonb_build_object('status','deferred_debt','amount',-p_amount,'remaining',p_amount,'balance',b);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_hotel_claim_v1(uuid,text,bigint,integer) FROM PUBLIC,anon,authenticated;
-- Integration and collection intentionally deferred pending caller status contract verification.

DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('public.post_tournament_hotel_night_v1(uuid,uuid,integer)'::regprocedure) INTO STRICT d;
 IF position('private.tennis_recovery_hotel_claim_v1' in d)>0 THEN RETURN; END IF;
 revised:=replace(d,'  v_total integer;','  v_total integer; v_claim jsonb;');
 revised:=replace(revised,'  return public.post_career_finance_transaction_v1(', $patch$
  IF NOT EXISTS(SELECT 1 FROM public.career_finance_transactions WHERE player_id=p_player_id AND idempotency_key=format('tournament-hotel:%s:%s',p_competition_id,p_absolute_day)) THEN
   v_claim:=private.tennis_recovery_hotel_claim_v1(p_player_id,format('tournament-hotel:%s:%s',p_competition_id,p_absolute_day),v_total,p_absolute_day);
   IF v_claim IS NOT NULL THEN RETURN v_claim; END IF;
  END IF;
  return public.post_career_finance_transaction_v1($patch$);
 IF position('v_claim:=private.tennis_recovery_hotel_claim_v1' in revised)=0 OR position('v_claim jsonb' in revised)=0 THEN RAISE EXCEPTION 'Hotel source mismatch'; END IF;
 EXECUTE revised;
END $migration$;
CREATE OR REPLACE FUNCTION private.tennis_recovery_collect_claims_v1(p_player uuid,p_day integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE b bigint; c record; paid bigint; total bigint:=0;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN 0; END IF;
 SELECT balance INTO STRICT b FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 FOR c IN SELECT * FROM private.tennis_recovery_debt_claims_v1 WHERE player_id=p_player AND remaining>0 ORDER BY created_day,claim_key FOR UPDATE LOOP
  -- Preserve one month's rent in cash.
  paid:=least(greatest(b-500,0),c.remaining);
  IF paid<=0 THEN EXIT; END IF;
  PERFORM private.tennis_recovery_post_v1(p_player,-paid,'bankruptcy_debt_recovery','claim:'||c.claim_key||':'||c.remaining,p_day,jsonb_build_object('claim_key',c.claim_key));
  UPDATE private.tennis_recovery_debt_claims_v1 SET remaining=remaining-paid WHERE player_id=p_player AND claim_key=c.claim_key;
  b:=b-paid; total:=total+paid;
 END LOOP;
 RETURN total;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_collect_claims_v1(uuid,integer) FROM PUBLIC,anon,authenticated;
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('private.tennis_recovery_worker_v1(bigint)'::regprocedure) INTO STRICT d;
 IF position('private.tennis_recovery_collect_claims_v1' in d)>0 THEN RETURN; END IF;
 revised:=replace(d,'    PERFORM private.tennis_recovery_rent_tick_v1(p.player_id,v_day);','    PERFORM private.tennis_recovery_collect_claims_v1(p.player_id,v_day);'||chr(10)||'    PERFORM private.tennis_recovery_rent_tick_v1(p.player_id,v_day);');
 IF revised=d THEN RAISE EXCEPTION 'Worker source mismatch'; END IF;
 EXECUTE revised;
END $migration$;
COMMIT;
