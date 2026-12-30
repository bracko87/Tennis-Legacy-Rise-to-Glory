-- Run ONLY after candidate.sql is installed and specific production approval is received.
-- This block changes two finals and their competition lifecycle. No result or winner is forced.
BEGIN;
SELECT pg_advisory_xact_lock(171106,20261117);
DO $$
DECLARE mid uuid; m public.tournament_doubles_matches%rowtype; answer jsonb; eid uuid;
BEGIN
 FOREACH mid IN ARRAY ARRAY['96d9fc23-0c29-4f1b-9203-c40af78a56c6'::uuid,'c64b4cc6-7c4c-4494-9a30-d02fab95a253'::uuid] LOOP
  SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=mid FOR UPDATE;
  IF m.status<>'scheduled' OR m.scheduled_start_minute IS NOT NULL OR m.winner_team_id IS NOT NULL OR lower(m.round_label)<>'final'
     OR EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=mid)
     OR (SELECT count(*) FROM public.tournament_doubles_teams t CROSS JOIN LATERAL unnest(ARRAY[t.player1_id,t.player2_id]) p JOIN public.players pl ON pl.id=p WHERE t.id IN(m.team1_id,m.team2_id) AND t.status='active' AND pl.player_type='ai')<>4
  THEN RAISE EXCEPTION 'Recovery precondition changed: %',mid; END IF;
  answer:=public.schedule_doubles_match_v1(mid);
  IF answer->>'status' IS DISTINCT FROM 'scheduled' OR answer->>'season_week' IS DISTINCT FROM '9' OR answer->>'day' IS DISTINCT FROM '1'
    OR NOT EXISTS(SELECT 1 FROM public.tournament_doubles_matches d WHERE d.id=mid AND d.schedule_reason='exceptional_monday')
  THEN RAISE EXCEPTION 'No safe Monday recovery for %: %',mid,answer; END IF;
  UPDATE public.tournament_world_competitions SET status='in_progress' WHERE id=m.competition_id AND status='completed' RETURNING tournament_edition_id INTO eid;
  IF eid IS NOT NULL THEN UPDATE public.tournament_editions SET status='in_progress' WHERE id=eid AND status='completed'; END IF;
 END LOOP;
END $$;
SELECT id,status,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,schedule_reason FROM public.tournament_doubles_matches WHERE id IN ('96d9fc23-0c29-4f1b-9203-c40af78a56c6','c64b4cc6-7c4c-4494-9a30-d02fab95a253');
COMMIT;
