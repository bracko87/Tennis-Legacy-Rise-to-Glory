-- Global repayment worker; inactive until global recovery is explicitly enabled.
CREATE OR REPLACE FUNCTION private.tennis_recovery_global_tick_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE p record; l record; v_day integer; v_balance bigint; v_due integer; v_key text; v_principal bigint; v_interest bigint; v_remaining bigint; v_paid integer:=0; v_failed jsonb:='[]'; v_before integer;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN RETURN jsonb_build_object('status','busy'); END IF;
 IF EXISTS(SELECT 1 FROM public.game_clock WHERE id=1 AND is_paused) OR (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0 THEN RETURN jsonb_build_object('status','paused'); END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_day FROM public.get_current_game_day_internal_v1() d;
 FOR p IN SELECT DISTINCT player_id FROM private.tennis_emergency_loans_v1 WHERE status='active' ORDER BY player_id LOOP
  v_before:=v_paid;
  BEGIN
   SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p.player_id FOR UPDATE;
   FOR l IN SELECT * FROM private.tennis_emergency_loans_v1 WHERE player_id=p.player_id AND status='active' ORDER BY loan_no FOR UPDATE LOOP
    v_due:=greatest(l.issued_day+(l.installments_paid+1)*7,coalesce(l.last_installment_day+7,l.issued_day+7));
    IF v_day<v_due THEN CONTINUE; END IF;
    v_key:='installment:'||l.loan_no||':'||(l.installments_paid+1);
    v_principal:=least(2000,l.principal_remaining); v_interest:=least(500,l.interest_remaining);
    IF v_balance<v_principal+v_interest THEN
     PERFORM private.tennis_recovery_pilot_notify_v1(p.player_id,'missed_repayment','missed:'||v_key,jsonb_build_object('loan_no',l.loan_no,'amount',v_principal+v_interest));
     CONTINUE;
    END IF;
    IF v_principal>0 THEN PERFORM private.tennis_recovery_post_v1(p.player_id,-v_principal,'emergency_loan_repayment',v_key||':principal',v_day,jsonb_build_object('loan_no',l.loan_no)); END IF;
    IF v_interest>0 THEN PERFORM private.tennis_recovery_post_v1(p.player_id,-v_interest,'emergency_loan_interest',v_key||':interest',v_day,jsonb_build_object('loan_no',l.loan_no)); END IF;
    v_remaining:=l.principal_remaining+l.interest_remaining-v_principal-v_interest;
    UPDATE private.tennis_emergency_loans_v1 SET principal_remaining=principal_remaining-v_principal,interest_remaining=interest_remaining-v_interest,installments_paid=installments_paid+1,last_installment_day=v_day,status=CASE WHEN v_remaining=0 THEN 'repaid' ELSE 'active' END WHERE player_id=p.player_id AND loan_no=l.loan_no;
    UPDATE private.tennis_financial_recovery_state_v1 SET last_repayment_day=v_day,updated_at=now() WHERE player_id=p.player_id;
    PERFORM private.tennis_recovery_pilot_notify_v1(p.player_id,'repayment',v_key,jsonb_build_object('loan_no',l.loan_no,'amount',v_principal+v_interest,'remaining_debt',v_remaining));
    IF v_remaining=0 THEN PERFORM private.tennis_recovery_pilot_notify_v1(p.player_id,'loan_repaid','repaid:'||l.loan_no,jsonb_build_object('loan_no',l.loan_no)); END IF;
    v_balance:=v_balance-v_principal-v_interest; v_paid:=v_paid+1;
   END LOOP;
  EXCEPTION WHEN OTHERS THEN
   v_paid:=v_before;
   v_failed:=v_failed||jsonb_build_array(jsonb_build_object('player_id',p.player_id,'error',SQLERRM));
   RAISE WARNING 'Recovery repayment failed for %: %',p.player_id,SQLERRM;
  END;
 END LOOP;
 RETURN jsonb_build_object('status',CASE WHEN jsonb_array_length(v_failed)=0 THEN 'processed' ELSE 'partial_failure' END,'installments_paid',v_paid,'failed_players',v_failed);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_global_tick_v1() FROM PUBLIC,anon,authenticated;
-- Scheduling and activation deliberately deferred until verification.
