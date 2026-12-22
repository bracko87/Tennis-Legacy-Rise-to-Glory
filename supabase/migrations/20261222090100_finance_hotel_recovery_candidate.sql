-- Review only: mandatory hotel loan adapter. Keep disabled until repayment worker is ready.
CREATE OR REPLACE FUNCTION private.tennis_hotel_recovery_issue_v1(p_player uuid,p_required bigint,p_key text,p_day integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_balance bigint; v_n integer; v_issue_day integer; v_state private.tennis_financial_recovery_state_v1%ROWTYPE;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN false; END IF;
 IF p_required<=0 OR p_key IS NULL OR (p_key NOT LIKE 'tournament-hotel:%' AND p_key NOT LIKE 'staff-salary:%') OR p_day IS NULL THEN RAISE EXCEPTION 'Invalid mandatory obligation'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.players WHERE id=p_player AND player_type='human' AND owner_user_id IS NOT NULL) THEN RETURN false; END IF;
 PERFORM public.ensure_player_career_finance_v1(p_player);
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 IF v_balance>=p_required THEN RETURN true; END IF;
 INSERT INTO private.tennis_financial_recovery_state_v1(player_id) VALUES(p_player) ON CONFLICT DO NOTHING;
 SELECT * INTO STRICT v_state FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF v_state.bankruptcy_day IS NOT NULL OR p_required-v_balance>10000 THEN RETURN false; END IF;
 SELECT coalesce(max(loan_no),0) INTO v_n FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player;
 IF v_n>=3 OR EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND obligation_key=p_key) THEN RETURN false; END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_issue_day FROM public.get_current_game_day_internal_v1() d;
 IF p_day>v_issue_day THEN RAISE EXCEPTION 'Future hotel obligation'; END IF;
 v_n:=v_n+1;
 INSERT INTO private.tennis_emergency_loans_v1(player_id,loan_no,issued_day,obligation_key) VALUES(p_player,v_n,v_issue_day,p_key);
 PERFORM private.tennis_recovery_post_v1(p_player,10000,'emergency_loan_issued','loan:'||v_n,v_issue_day,jsonb_build_object('loan_no',v_n,'principal',10000,'interest',2500,'total',12500));
 PERFORM private.tennis_recovery_pilot_notify_v1(p_player,'loan_issued','loan:'||v_n,jsonb_build_object('loan_no',v_n,'remaining',3-v_n));
 IF v_n=3 THEN PERFORM private.tennis_recovery_notify_v1(p_player,'loan_final','final-loan:'||v_n,jsonb_build_object('loan_no',v_n)); END IF;
 RETURN true;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_hotel_recovery_issue_v1(uuid,bigint,text,integer) FROM PUBLIC,anon,authenticated;
-- Intentionally no activation or integration into public debit path in this migration.
