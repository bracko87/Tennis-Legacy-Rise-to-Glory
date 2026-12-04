-- Release review overlay only, after N03-O attachments; no historical archive backfill.
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM ace_doubles_review_private.archives) THEN
  RAISE EXCEPTION 'Replay authorization upgrade requires empty archives';
 END IF;
END $$;
ALTER TABLE ace_doubles_review_private.archives ADD COLUMN national_fixture_id uuid;
-- A national marker anywhere is sufficient to require national authorization.
CREATE FUNCTION ace_doubles_review_private.is_national_archive_context_v1(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.tournament_doubles_matches m
 JOIN public.tournament_doubles_teams a ON a.id=m.team1_id
 JOIN public.tournament_doubles_teams b ON b.id=m.team2_id
 LEFT JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 LEFT JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 LEFT JOIN public.tournament_series ts ON ts.id=e.tournament_series_id
 WHERE m.id=p_match_id AND (
 m.schedule_reason='national_team' OR lower(m.round_label)='national doubles'
 OR a.entry_source='national_team' OR b.entry_source='national_team' OR ts.category_code='national_team'
 OR EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
 OR EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s WHERE s.engine_doubles_match_id=m.id)
 ))
$$;
CREATE FUNCTION ace_doubles_review_private.pin_archive_fixture_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.national_fixture_id IS DISTINCT FROM OLD.national_fixture_id THEN
   RAISE EXCEPTION 'Archived fixture identity is immutable';
  END IF;
  RETURN NEW;
 END IF;
 IF ace_doubles_review_private.is_national_archive_context_v1(NEW.match_id) THEN
  SELECT c.fixture_id INTO STRICT NEW.national_fixture_id
  FROM public.national_team_engine_competitions c
  JOIN public.national_team_fixtures f ON f.id=c.fixture_id
  JOIN public.national_team_fixture_match_slots s ON s.fixture_id=f.id
  WHERE c.competition_id=NEW.competition_id AND s.engine_doubles_match_id=NEW.match_id
  AND s.status='scheduled' AND f.status IN ('ready','in_progress')
  AND s.winner_association_id IS NULL
  AND ARRAY[s.home_player1_id,s.home_player2_id,s.away_player1_id,s.away_player2_id]=NEW.player_ids;
 ELSE
  NEW.national_fixture_id:=NULL;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER pin_doubles_archive_fixture BEFORE INSERT OR UPDATE OF national_fixture_id
 ON ace_doubles_review_private.archives FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.pin_archive_fixture_v1();
CREATE OR REPLACE FUNCTION ace_doubles_review_private.can_view(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
 SELECT 1 FROM ace_doubles_review_private.archives ar
 JOIN public.tournament_doubles_matches m ON m.id=ar.match_id
  AND m.competition_id=ar.competition_id AND m.team1_id=ar.team1_id AND m.team2_id=ar.team2_id
  AND m.winner_team_id=ar.winner_team_id
 JOIN public.tournament_doubles_teams t ON t.id=m.team1_id AND t.competition_id=m.competition_id
 JOIN public.tournament_doubles_teams u ON u.id=m.team2_id AND u.competition_id=m.competition_id AND u.world=t.world
 JOIN public.players p ON p.owner_user_id=auth.uid() AND p.player_type='human' AND p.world=t.world
 WHERE ar.match_id=p_match_id AND ar.settled AND m.status='completed'
 AND ARRAY[t.player1_id,t.player2_id,u.player1_id,u.player2_id]=ar.player_ids
 AND (
 (ar.national_fixture_id IS NULL AND NOT ace_doubles_review_private.is_national_archive_context_v1(m.id))
 OR (ar.national_fixture_id IS NOT NULL AND EXISTS(
 SELECT 1 FROM public.national_team_engine_competitions c
 JOIN public.national_team_fixtures f ON f.id=c.fixture_id
 JOIN public.national_associations a ON a.id IN (f.home_association_id,f.away_association_id) AND a.world=p.world AND a.country_code=p.country_code
 JOIN public.national_association_memberships am ON am.association_id=a.id AND am.player_id=p.id AND am.status='active'
 JOIN public.national_team_fixture_match_slots s ON s.fixture_id=f.id AND s.engine_doubles_match_id=m.id AND s.status='completed'
 WHERE c.competition_id=m.competition_id AND c.fixture_id=ar.national_fixture_id
 AND ARRAY[s.home_player1_id,s.home_player2_id,s.away_player1_id,s.away_player2_id]=ar.player_ids
 AND s.winner_association_id=CASE WHEN ar.winner_team_id=ar.team1_id THEN f.home_association_id ELSE f.away_association_id END
 AND (SELECT count(*) FROM public.national_team_engine_competitions x WHERE x.competition_id=m.competition_id)=1
 AND (SELECT count(*) FROM public.national_team_fixture_match_slots x WHERE x.engine_doubles_match_id=m.id)=1
 ))
 ))
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.is_national_archive_context_v1(uuid),ace_doubles_review_private.pin_archive_fixture_v1(),ace_doubles_review_private.can_view(uuid) FROM PUBLIC,anon,authenticated,service_role;
