-- Review only. Rent must be explicitly configured before activation.
CREATE OR REPLACE FUNCTION private.tennis_recovery_worker_v1(p_monthly_rent bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE p record; v_day integer; r jsonb; failures jsonb:='[]'; v_bankrupt integer:=0; v_rent integer:=0;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN private.tennis_recovery_pilot_tick_v1(); END IF;
 IF p_monthly_rent IS NULL OR p_monthly_rent<=0 THEN RAISE EXCEPTION 'Monthly rent must be configured'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('tennis_staff_weekly_salary_v1',0)) THEN RETURN jsonb_build_object('status','busy'); END IF;
 IF EXISTS(SELECT 1 FROM public.game_clock WHERE id=1 AND is_paused) OR (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0 THEN RETURN jsonb_build_object('status','paused'); END IF;
 SELECT public.game_day_absolute_v1(d.season,d.month,d.day) INTO STRICT v_day FROM public.get_current_game_day_internal_v1() d;
 r:=private.tennis_recovery_global_tick_v1();
 IF r->>'status' NOT IN ('processed','partial_failure') THEN RETURN r; END IF;
 failures:=coalesce(r->'failed_players','[]'::jsonb);
 FOR p IN SELECT player_id FROM private.tennis_financial_recovery_state_v1 ORDER BY player_id LOOP
  BEGIN
   IF EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p.player_id AND bankruptcy_day IS NULL) THEN
    IF (private.tennis_recovery_bankruptcy_v1(p.player_id,v_day,p_monthly_rent)->>'status')='bankrupt' THEN v_bankrupt:=v_bankrupt+1; END IF;
   END IF;
   IF EXISTS(SELECT 1 FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p.player_id AND renting_since_day IS NOT NULL) THEN
    PERFORM private.tennis_recovery_rent_tick_v1(p.player_id,v_day);
    v_rent:=v_rent+1;
   END IF;
  EXCEPTION WHEN OTHERS THEN
   failures:=failures||jsonb_build_array(jsonb_build_object('player_id',p.player_id,'error',SQLERRM));
   RAISE WARNING 'Financial recovery failed for %: %',p.player_id,SQLERRM;
  END;
 END LOOP;
 RETURN jsonb_build_object('status',CASE WHEN jsonb_array_length(failures)=0 THEN 'processed' ELSE 'partial_failure' END,'repayments',r,'bankruptcies',v_bankrupt,'rental_accounts',v_rent,'failed_players',failures);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_worker_v1(bigint) FROM PUBLIC,anon,authenticated;
