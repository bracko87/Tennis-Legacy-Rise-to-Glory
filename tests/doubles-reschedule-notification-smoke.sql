\ir ../docs/doubles-reschedule-notification-review.sql
INSERT INTO public.players SELECT ('00000000-0000-4000-8000-00000000000'||i)::uuid,case when i in (1,3) then ('10000000-0000-4000-8000-00000000000'||i)::uuid end,'Fixture',i::text FROM generate_series(1,4) i;
INSERT INTO public.tournament_doubles_teams VALUES('20000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002'),('20000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000004');
INSERT INTO public.tournament_series VALUES('30000000-0000-4000-8000-000000000001','Fixture Open','Fujairah');
INSERT INTO public.tournament_editions VALUES('30000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001');
INSERT INTO public.tournament_world_competitions VALUES('30000000-0000-4000-8000-000000000003','30000000-0000-4000-8000-000000000002');
INSERT INTO public.tournament_doubles_matches VALUES('40000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000003','Quarterfinal','scheduled','20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002',4,4,null,2,'standard');
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=600;
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=600;
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=1200,schedule_reason='conflict_rescheduled';
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=1200;
DO $test$
BEGIN
 IF (select count(*) from public.user_notifications where notification_code='doubles.match.scheduled')<>2 OR
 (select count(*) from public.user_notifications where notification_code='doubles.match.rescheduled' and payload->>'previous_start_minute'='600' and payload->>'start_minute'='1200' and payload->>'schedule_reason'='conflict_rescheduled' and message like '%10:00%20:00%' and route like '%/doubles')<>2 THEN RAISE EXCEPTION 'initial/reschedule payload or recipients wrong'; END IF;
 IF (select count(*) from public.user_notifications)<>4 THEN RAISE EXCEPTION 'duplicate'; END IF;
END
$test$;
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=null;
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=1200;
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=null;
UPDATE public.tournament_doubles_matches SET scheduled_start_minute=600,schedule_reason='standard';
UPDATE public.tournament_doubles_matches SET court_number=3;
DO $test$
BEGIN
 IF (select count(*) from public.user_notifications)<>8 OR
 (select count(*) from public.user_notifications where notification_code='doubles.match.rescheduled' and payload->>'previous_start_minute'='1200' and payload->>'start_minute'='600')<>2 OR
 (select count(*) from public.user_notifications where payload->>'previous_court_number'='2' and payload->>'court_number'='3' and message like '%no specific reason%')<>2 THEN RAISE EXCEPTION 'cleared slot, repeat or court-only change wrong'; END IF;
 IF has_function_privilege('public','public.notify_doubles_match_scheduled_v1()','execute') THEN RAISE EXCEPTION 'unexpected public grant'; END IF;
END
$test$;
