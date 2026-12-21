BEGIN;
DO $patch$
DECLARE src text; anchor text := 'PERFORM public.ensure_national_team_windows_v1(';
BEGIN
 SELECT replace(pg_get_functiondef('public.process_national_team_deadlines_v1()'::regprocedure),chr(13),'') INTO src;
 IF strpos(src,'pg_try_advisory_xact_lock(171106,20261221)')=0 THEN
 IF strpos(src,anchor)=0 THEN RAISE EXCEPTION 'Unexpected processor definition'; END IF;
 src:=overlay(src placing 'IF NOT pg_catalog.pg_try_advisory_xact_lock(171106,20261221) THEN RETURN jsonb_build_object(''status'',''busy''); END IF;'||chr(10)||'    ' from strpos(src,anchor) for 0);
 EXECUTE src;
 END IF;
END;
$patch$;
SELECT cron.schedule('tennis-national-competition-deadlines-v1','2-57/5 * * * *',
$job$SELECT public.process_national_team_deadlines_v1() WHERE (SELECT speed_multiplier FROM public.get_game_clock_v1()) > 0 AND NOT (SELECT is_paused FROM public.game_clock WHERE id=1);$job$);
COMMIT;
