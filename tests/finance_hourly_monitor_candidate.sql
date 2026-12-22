-- Run only after the player isolation migration. Separate incident key prevents cron monitor masking partial failure.
CREATE OR REPLACE FUNCTION private.tennis_finance_hourly_monitored_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE r jsonb;
BEGIN
 IF (SELECT speed_multiplier FROM public.get_game_clock_v1())<=0 OR (SELECT is_paused FROM public.game_clock WHERE id=1) THEN RETURN jsonb_build_object('status','paused'); END IF;
 r:=public.process_human_finance_to_current_day_v1(NULL);
 IF r->>'status'='partial_failure' THEN
  PERFORM public.raise_system_incident_v1('cron:process-human-finance-hourly-v1','critical','Player finance processing incomplete','One or more player finance accounts could not be processed. Other accounts were processed independently.','finance:player-partial-failure-v1',r);
 ELSIF r->>'status'='processed' THEN
  PERFORM public.resolve_system_incident_by_dedupe_v1('finance:player-partial-failure-v1','All player finance accounts processed successfully.');
 ELSE
  RAISE EXCEPTION 'Unexpected finance result: %',r;
 END IF;
 RETURN r;
END $f$;
REVOKE ALL ON FUNCTION private.tennis_finance_hourly_monitored_v1() FROM PUBLIC,anon,authenticated;
-- Cron activation deliberately separate, pending local tests.
