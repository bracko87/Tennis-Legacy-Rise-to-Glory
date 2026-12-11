-- Executed only in the disposable PostgreSQL CI service, after both hotfix migrations.
\set ON_ERROR_STOP on
DO $$
BEGIN
 IF has_function_privilege('anon','public.get_player_calendar_activity_v1(integer,smallint)','EXECUTE') OR
    NOT has_function_privilege('authenticated','public.get_player_calendar_activity_v1(integer,smallint)','EXECUTE') OR
    has_function_privilege('anon','public.get_overview_dashboard_v2()','EXECUTE') OR
    NOT has_function_privilege('authenticated','public.get_overview_dashboard_v2()','EXECUTE') THEN
   RAISE EXCEPTION 'RPC privileges changed';
 END IF;
END $$;

-- Authenticate as a fixture manager; calls run as authenticated, not postgres.
SELECT set_config('request.jwt.claim.sub',fixture_id(1001)::text,false);
SET ROLE authenticated;
DO $$
DECLARE d jsonb;
BEGIN
 d:=public.get_overview_dashboard_v2();
 IF d #>> '{next_tournament,competition_id}' IS DISTINCT FROM fixture_id(30)::text OR
    d #>> '{next_tournament,discipline}' IS DISTINCT FROM 'doubles' OR
    d #>> '{next_match,partner_name}' IS DISTINCT FROM 'Test Partner' OR
    d #>> '{next_match,opponent_team_name}' IS DISTINCT FROM 'Opponent One / Opponent Two' OR
    d #>> '{next_match,scheduled_start_minute}' IS DISTINCT FROM '600' OR
    d #>> '{next_match,court_number}' IS DISTINCT FROM '2' OR
    d->>'fixture_preserved' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Doubles-only dashboard incorrect: %',d; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(1,1::smallint)
     WHERE day=27 AND source='doubles_tournament_confirmed' AND note LIKE '%Quarterfinal%10:00%') THEN
   RAISE EXCEPTION 'Confirmed doubles missing from calendar';
 END IF;
 IF (SELECT count(*) FROM public.get_player_calendar_activity_v1(1,1::smallint)
     WHERE day=26 AND activity_type='travel')<>1 THEN RAISE EXCEPTION 'Travel day missing/duplicated'; END IF;
 IF (SELECT count(*) FROM public.get_player_calendar_activity_v1(1,1::smallint)
     WHERE source='doubles_tournament_predicted' AND reference_id=fixture_id(30)::text)<>2 THEN
   RAISE EXCEPTION 'Possible rounds missing';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(2,1::smallint)
     WHERE source='doubles_tournament_accepted' AND day=3 AND reference_id=fixture_id(32)::text) THEN
   RAISE EXCEPTION 'Next-season accepted event missing';
 END IF;
END $$;
RESET ROLE;

-- Other managers must not see the first player's fixtures.
SELECT set_config('request.jwt.claim.sub',fixture_id(1005)::text,false);
SET ROLE authenticated;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(1,1::smallint)) OR
    public.get_overview_dashboard_v2()->'next_tournament' IS DISTINCT FROM 'null'::jsonb THEN
   RAISE EXCEPTION 'Calendar/dashboard leaked another manager schedule';
 END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub',fixture_id(1001)::text,false);

-- Same event in both disciplines; calendar shows each and travel stays merged.
INSERT INTO public.tournament_entries VALUES (fixture_id(30),fixture_id(1),'active','main_draw');
INSERT INTO public.tournament_matches(id,competition_id,draw_type,round_number,round_label,scheduled_season_week,scheduled_day,scheduled_start_minute,player1_id,player2_id,status)
VALUES (fixture_id(70),fixture_id(30),'main_draw',1,'Round of 32',4,4,540,fixture_id(1),fixture_id(3),'scheduled');
DO $$
BEGIN
 IF (SELECT count(*) FROM public.player_commitment_locations_v1(fixture_id(1)) WHERE reference_id=fixture_id(30)::text)<>1 THEN
   RAISE EXCEPTION 'Combined tournament created multiple stays';
 END IF;
 IF NOT public.player_tournament_commitment_unresolved_v1(fixture_id(1),fixture_id(30)::text) THEN
   RAISE EXCEPTION 'Active combined commitment not protected';
 END IF;
END $$;
SET ROLE authenticated;
DO $$
DECLARE d jsonb;
BEGIN
 d:=public.get_overview_dashboard_v2();
 IF d #>> '{next_tournament,discipline}' IS DISTINCT FROM 'both' OR
    d #>> '{next_match,discipline}' IS DISTINCT FROM 'singles' THEN RAISE EXCEPTION 'Combined dashboard incorrect: %',d; END IF;
 IF (SELECT count(*) FROM public.get_player_calendar_activity_v1(1,1::smallint)
     WHERE day=27 AND activity_type='tournament' AND reference_id=fixture_id(30)::text
       AND source IN ('tournament_confirmed','doubles_tournament_confirmed'))<>2 THEN
   RAISE EXCEPTION 'Both matches not visible on same date';
 END IF;
END $$;
RESET ROLE;

-- Live doubles take priority over a scheduled singles match.
UPDATE public.tournament_doubles_matches SET status='in_progress' WHERE id=fixture_id(50);
SET ROLE authenticated;
DO $$
BEGIN
 IF public.get_overview_dashboard_v2() #>> '{next_match,status}' IS DISTINCT FROM 'in_progress' OR
    public.get_overview_dashboard_v2() #>> '{next_match,discipline}' IS DISTINCT FROM 'doubles' OR
    NOT EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(1,1::smallint) WHERE source='doubles_tournament_live') THEN
   RAISE EXCEPTION 'Live doubles missing';
 END IF;
END $$;
RESET ROLE;
UPDATE public.tournament_doubles_matches SET status='scheduled' WHERE id=fixture_id(50);

-- Singles elimination must not end the still-active doubles stay.
UPDATE public.tournament_entries SET entry_status='eliminated' WHERE competition_id=fixture_id(30);
UPDATE public.tournament_matches SET status='completed',winner_id=fixture_id(3) WHERE id=fixture_id(70);
DO $$
BEGIN
 IF NOT public.player_tournament_commitment_unresolved_v1(fixture_id(1),fixture_id(30)::text) OR
    (SELECT count(*) FROM public.player_commitment_locations_v1(fixture_id(1)) WHERE reference_id=fixture_id(30)::text AND end_absolute_day=29)<>1 THEN
   RAISE EXCEPTION 'Singles loss ended doubles stay';
 END IF;
END $$;
SET ROLE authenticated;
DO $$
BEGIN
 IF public.get_overview_dashboard_v2() #>> '{next_tournament,discipline}' IS DISTINCT FROM 'doubles' THEN RAISE EXCEPTION 'Eliminated singles still active'; END IF;
END $$;
RESET ROLE;

-- Inverse case: doubles loss must not end an active singles commitment.
UPDATE public.tournament_entries SET entry_status='active' WHERE competition_id=fixture_id(30);
UPDATE public.tournament_matches SET status='scheduled',winner_id=NULL WHERE id=fixture_id(70);
UPDATE public.tournament_doubles_teams SET status='eliminated' WHERE id=fixture_id(40);
UPDATE public.tournament_doubles_matches SET status='completed',winner_team_id=fixture_id(41) WHERE id=fixture_id(50);
DO $$
BEGIN
 IF NOT public.player_tournament_commitment_unresolved_v1(fixture_id(1),fixture_id(30)::text) THEN RAISE EXCEPTION 'Doubles loss ended singles commitment'; END IF;
END $$;
SET ROLE authenticated;
DO $$
BEGIN
 IF public.get_overview_dashboard_v2() #>> '{next_tournament,discipline}' IS DISTINCT FROM 'singles' OR
    EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(1,1::smallint) WHERE source='doubles_tournament_predicted') OR
    NOT EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(1,1::smallint) WHERE source='doubles_tournament_completed') THEN
   RAISE EXCEPTION 'Doubles elimination/calendar state incorrect';
 END IF;
END $$;
RESET ROLE;

-- Both eliminated: return-home guard releases and next accepted event advances.
UPDATE public.tournament_entries SET entry_status='eliminated' WHERE competition_id=fixture_id(30);
UPDATE public.tournament_matches SET status='completed',winner_id=fixture_id(3) WHERE id=fixture_id(70);
DO $$
BEGIN
 IF public.player_tournament_commitment_unresolved_v1(fixture_id(1),fixture_id(30)::text) THEN RAISE EXCEPTION 'Finished event still blocks departure'; END IF;
END $$;
SET ROLE authenticated;
DO $$
BEGIN
 IF public.get_overview_dashboard_v2() #>> '{next_tournament,competition_id}' IS DISTINCT FROM fixture_id(31)::text THEN RAISE EXCEPTION 'Next tournament did not advance'; END IF;
END $$;
RESET ROLE;

-- Withdrawn, alternate and canceled doubles are not accepted commitments.
UPDATE public.tournament_doubles_teams SET status='alternate' WHERE id=fixture_id(42);
SET ROLE authenticated;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(2,1::smallint) WHERE source LIKE 'doubles_%') THEN RAISE EXCEPTION 'Alternate was scheduled'; END IF;
END $$;
RESET ROLE;
UPDATE public.tournament_doubles_teams SET status='active' WHERE id=fixture_id(42);
UPDATE public.tournament_world_competitions SET status='canceled' WHERE id=fixture_id(32);
SET ROLE authenticated;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.get_player_calendar_activity_v1(2,1::smallint) WHERE source LIKE 'doubles_%') THEN RAISE EXCEPTION 'Canceled doubles still visible'; END IF;
END $$;
RESET ROLE;
SELECT 'PASS: isolated SQL schedule fixtures, combined commitment, both elimination directions, live doubles, future season, travel projection and ownership' AS result;
