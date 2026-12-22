-- Isolate player finance failures without advancing failed player checkpoints.
-- Review migration: does not enable global loans or change balances.
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('public.process_human_finance_to_current_day_v1(uuid)'::regprocedure) INTO d;
 IF position('v_failed jsonb' in d)>0 THEN RETURN; END IF;
 revised := replace(d,'v_reconcile jsonb;', 'v_reconcile jsonb; v_failed jsonb := ''[]''::jsonb; v_days_before integer;');
 revised := replace(revised,'perform public.ensure_player_career_finance_v1(p.id);','v_days_before := v_days;
    BEGIN
    perform public.ensure_player_career_finance_v1(p.id);');
 revised := replace(revised,'v_players:=v_players+1;','v_players:=v_players+1;
    EXCEPTION WHEN OTHERS THEN
      v_days := v_days_before;
      v_failed := v_failed || jsonb_build_array(jsonb_build_object(''player_id'',p.id,''sqlstate'',SQLSTATE,''error'',SQLERRM));
      RAISE WARNING ''Finance processing failed for player %: %'',p.id,SQLERRM;
    END;');
 revised := replace(revised,'''status'',''processed'',''through_absolute_day''','''status'',case when jsonb_array_length(v_failed)=0 then ''processed'' else ''partial_failure'' end,''failed_players'',v_failed,''through_absolute_day''');
 IF revised=d OR position('EXCEPTION WHEN OTHERS' in revised)=0 OR position('v_days_before := v_days' in revised)=0 OR position('partial_failure' in revised)=0 OR position('v_failed jsonb' in revised)=0 THEN
   RAISE EXCEPTION 'Finance processor source mismatch; migration aborted';
 END IF;
 EXECUTE revised;
END $migration$;
