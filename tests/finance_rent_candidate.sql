-- Review only. Thirty in-game days per rental period, first payment after 30 days.
CREATE OR REPLACE FUNCTION private.tennis_recovery_rent_tick_v1(p_player uuid,p_day integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE s record; r record; v_balance bigint; v_paid bigint; v_count integer:=0;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 SELECT * INTO STRICT s FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF s.renting_since_day IS NULL OR s.monthly_rent<=0 THEN RETURN jsonb_build_object('status','not_renting'); END IF;
 INSERT INTO private.tennis_recovery_rent_periods_v1(player_id,due_day,amount,status)
 SELECT p_player,d,s.monthly_rent,'pending' FROM generate_series(s.renting_since_day+30,p_day,30) d ON CONFLICT DO NOTHING;
 FOR r IN SELECT * FROM private.tennis_recovery_rent_periods_v1 WHERE player_id=p_player AND status='pending' AND due_day<=p_day ORDER BY due_day FOR UPDATE LOOP
  IF v_balance<r.amount THEN RETURN jsonb_build_object('status','rent_pending','rent_periods_paid',v_count); END IF;
  PERFORM private.tennis_recovery_post_v1(p_player,-r.amount,'monthly_apartment_rent','rent:'||r.due_day,p_day,jsonb_build_object('due_day',r.due_day));
  UPDATE private.tennis_recovery_rent_periods_v1 SET status='posted' WHERE player_id=p_player AND due_day=r.due_day;
  v_balance:=v_balance-r.amount; v_count:=v_count+1;
 END LOOP;
 v_paid:=least(v_balance,s.residual_debt);
 IF v_paid>0 THEN
  PERFORM private.tennis_recovery_post_v1(p_player,-v_paid,'bankruptcy_debt_recovery','residual:'||s.residual_debt,p_day,jsonb_build_object('remaining_before',s.residual_debt));
  UPDATE private.tennis_financial_recovery_state_v1 SET residual_debt=residual_debt-v_paid,updated_at=now() WHERE player_id=p_player;
 END IF;
 RETURN jsonb_build_object('status','processed','rent_periods_paid',v_count,'debt_paid',v_paid);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_rent_tick_v1(uuid,integer) FROM PUBLIC,anon,authenticated;
