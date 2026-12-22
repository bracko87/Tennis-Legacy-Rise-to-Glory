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
