-- Review candidate. Apply only after mandatory recovery adapter exists.
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('public.process_staff_weekly_salary_events_v1()'::regprocedure) INTO STRICT d;
 IF position('private.tennis_hotel_recovery_issue_v1' in d)>0 THEN RETURN; END IF;
 revised:=replace(d,'    IF v_balance<c.weekly_salary OR EXISTS (', $patch$
    -- Do not issue a loan for a later salary while an older salary is pending.
    IF v_balance<c.weekly_salary AND NOT EXISTS (
      SELECT 1 FROM public.staff_financial_events e WHERE e.player_id=c.player_id AND e.event_type='weekly_salary'
        AND e.status='pending' AND (e.game_absolute_day,e.contract_id)<(c.due_day,c.contract_id)
    ) THEN
      IF private.tennis_hotel_recovery_issue_v1(c.player_id,c.weekly_salary,v_key,c.due_day) THEN
        SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=c.player_id FOR UPDATE;
      END IF;
    END IF;
    IF v_balance<c.weekly_salary OR EXISTS ($patch$);
 IF revised=d THEN RAISE EXCEPTION 'Salary processor source mismatch'; END IF;
 EXECUTE revised;
END $migration$;
