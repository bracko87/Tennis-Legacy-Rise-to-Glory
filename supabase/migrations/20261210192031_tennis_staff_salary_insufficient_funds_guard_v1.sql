CREATE OR REPLACE FUNCTION public.process_staff_weekly_salary_events_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_abs integer; c record; v_balance bigint; v_created integer:=0; v_posted integer:=0; v_pending integer:=0; v_fin jsonb; v_key text; v_rows integer;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN
    RETURN jsonb_build_object('status','already_running','salary_events_created',0,'posted',0,'pending',0);
  END IF;
  SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO v_abs FROM public.get_current_game_day_internal_v1() d;
  FOR c IN
    SELECT pc.id contract_id,pc.player_id,pc.weekly_salary,s.first_name,s.last_name,days.due_day
    FROM public.player_staff_contracts pc JOIN public.staff_members s ON s.id=pc.staff_id
    CROSS JOIN LATERAL generate_series(pc.start_absolute_day+6,least(v_abs,pc.end_absolute_day),7) days(due_day)
    WHERE pc.status IN ('active','expired')
      AND NOT EXISTS (SELECT 1 FROM public.staff_financial_events e WHERE e.contract_id=pc.id AND e.event_type='weekly_salary' AND e.game_absolute_day=days.due_day AND e.status='posted')
    ORDER BY pc.player_id,days.due_day,pc.id
  LOOP
    INSERT INTO public.staff_financial_events(player_id,contract_id,event_type,amount,status,game_absolute_day)
    VALUES(c.player_id,c.contract_id,'weekly_salary',c.weekly_salary,'pending',c.due_day)
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_rows=ROW_COUNT; v_created:=v_created+v_rows;
    PERFORM public.ensure_player_career_finance_v1(c.player_id);
    SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=c.player_id FOR UPDATE;
    v_key:=format('staff-salary:%s:%s',c.contract_id,c.due_day);
    IF EXISTS (SELECT 1 FROM public.career_finance_transactions WHERE player_id=c.player_id AND idempotency_key=v_key) THEN
      UPDATE public.staff_financial_events SET status='posted',posted_at=coalesce(posted_at,now())
      WHERE contract_id=c.contract_id AND event_type='weekly_salary' AND game_absolute_day=c.due_day AND status='pending';
      GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;
      CONTINUE;
    END IF;
    IF v_balance<c.weekly_salary OR EXISTS (
      SELECT 1 FROM public.staff_financial_events e WHERE e.player_id=c.player_id AND e.event_type='weekly_salary'
        AND e.status='pending' AND (e.game_absolute_day,e.contract_id)<(c.due_day,c.contract_id)
    ) THEN
      v_pending:=v_pending+1;
      CONTINUE;
    END IF;
    v_fin:=public.post_career_finance_transaction_v1(c.player_id,-c.weekly_salary,'staff','weekly_salary',
      format('%s %s — weekly salary',c.first_name,c.last_name),'staff_contract',c.contract_id::text,v_key,
      jsonb_build_object('contract_id',c.contract_id),true,c.due_day);
    IF v_fin->>'status' NOT IN ('posted','already_posted') THEN RAISE EXCEPTION 'Unexpected salary ledger status'; END IF;
    UPDATE public.staff_financial_events SET status='posted',posted_at=now()
    WHERE contract_id=c.contract_id AND event_type='weekly_salary' AND game_absolute_day=c.due_day AND status='pending';
    GET DIAGNOSTICS v_rows=ROW_COUNT; v_posted:=v_posted+v_rows;
  END LOOP;
  RETURN jsonb_build_object('status','processed','current_absolute_day',v_abs,'salary_events_created',v_created,'posted',v_posted,'pending',v_pending);
END;
$function$;
REVOKE ALL ON FUNCTION public.process_staff_weekly_salary_events_v1() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.process_staff_weekly_salary_events_v1() TO service_role;
