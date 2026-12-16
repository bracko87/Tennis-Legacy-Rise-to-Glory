-- Candidate: direct-entry doubles; earlier round scheduling; bounded travel-safe extension.
-- Existing published draws and actual qualification fixtures are preserved.
-- Weekly doubles scheduling. All dates use the existing absolute-game-day calendar.
-- Pure policy helper: a single-week draw starts on day one; a two-week draw targets
-- week two, permitting the preceding weekend only as a first-round contingency.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.weekly_doubles_window_v2(p_start integer,p_end integer)
RETURNS TABLE(preferred_start integer,earliest_start integer,normal_end integer)
LANGUAGE sql IMMUTABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT CASE WHEN p_end-p_start>=13 THEN p_end-6 ELSE p_start END,
        CASE WHEN p_end-p_start>=13 THEN p_end-8 ELSE p_start END,
        p_end
 WHERE p_start IS NOT NULL AND p_end>=p_start;
$$;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.doubles_round_offset_v2(p_bracket integer,p_round integer)
RETURNS integer LANGUAGE sql IMMUTABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT CASE WHEN p_round<=1 THEN 0
 ELSE floor(5.0*(p_round-1)/greatest(1,ceil(log(2::numeric,greatest(p_bracket,2)::numeric))::integer-1))::integer END;
$$;
-- Use the scheduled day or actual engine settlement day, whichever is later.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.doubles_feeder_day_v2(p_match_id uuid)
RETURNS integer LANGUAGE sql STABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT max(greatest((e.season_number-1)*366+2+(f.scheduled_season_week-1)*7+f.scheduled_day-1,
                      coalesce((a.settled_game_second/86400)::integer,0)))
 FROM public.tournament_doubles_matches m
 JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_doubles_matches f ON f.competition_id=m.competition_id
   AND f.round_number=m.round_number-1 AND f.match_number IN (m.match_number*2-1,m.match_number*2)
 LEFT JOIN ace_doubles_review_private.archives a ON a.match_id=f.id AND a.settled
 WHERE m.id=p_match_id AND m.round_number BETWEEN 2 AND 6
   AND f.status IN ('completed','walkover');
$$;
-- Conservative extension: reserve the adjacent travel days, and never overlap an
-- accepted event/training/national commitment. Leave unresolved collisions visible.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.doubles_extension_safe_v2(p_player uuid,p_competition uuid,p_day integer)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO pg_catalog,pg_temp AS $$
 SELECT NOT EXISTS(SELECT 1 FROM public.player_commitment_locations_v1(p_player) l
      WHERE l.reference_id<>p_competition::text AND l.start_absolute_day<=p_day+1 AND l.end_absolute_day>=p_day-1)
   AND NOT EXISTS(SELECT 1 FROM public.player_calendar_commitments c WHERE c.player_id=p_player
      AND c.status='committed' AND c.competition_id IS DISTINCT FROM p_competition
      AND c.starts_absolute_day<=p_day+1 AND c.ends_absolute_day>=p_day-1);
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.weekly_doubles_window_v2(integer,integer),
 ace_doubles_review_private.doubles_round_offset_v2(integer,integer),
 ace_doubles_review_private.doubles_feeder_day_v2(uuid),
 ace_doubles_review_private.doubles_extension_safe_v2(uuid,uuid,integer) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION ace_doubles_review_private.qualifier_places_v1(p_competition_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM public.tournament_doubles_matches m WHERE m.competition_id=wc.id AND m.round_number IN (101,102)) AND EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id AND s.phase='qualification')
 AND EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id AND s.phase='main_draw')
 THEN CASE WHEN ts.category_code='grand_slam_2000' AND ds.draw_size=64 THEN 8
 WHEN ts.category_code='masters_1000' AND ds.draw_size=32 THEN 4 ELSE 0 END ELSE 0 END
 FROM public.tournament_world_competitions wc JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=e.tournament_series_id JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id AND ds.is_enabled
 WHERE wc.id=p_competition_id;
$function$
;
-- Final priority candidate. Private, transaction-scoped, bounded to one calendar day
-- for the following tournament. Uses existing walkover/advancement triggers.
CREATE VIEW ace_doubles_review_private.priority_fixtures_v1 AS
SELECT m.id,m.competition_id,false AS doubles,m.draw_type AS phase,m.round_number,m.match_number,m.bracket_size,
 e.season_number,m.scheduled_season_week,m.scheduled_day,m.scheduled_start_minute,m.court_number,m.status,m.completion_reason,
 (e.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1 AS abs_day,
 coalesce(m.actual_duration_minutes,m.estimated_duration_minutes,150)::int AS duration,
 array_remove(array[m.player1_id,m.player2_id],null) AS players,
 m.player1_id AS side1,m.player2_id AS side2
FROM public.tournament_matches m JOIN public.tournament_world_competitions c ON c.id=m.competition_id
JOIN public.tournament_editions e ON e.id=c.tournament_edition_id
UNION ALL
SELECT m.id,m.competition_id,true,case when m.round_number IN (101,102) then 'qualification' else 'main_draw' end,
 m.round_number,m.match_number,m.bracket_size,e.season_number,m.scheduled_season_week,m.scheduled_day,m.scheduled_start_minute,m.court_number,m.status,m.completion_reason,
 (e.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1,
 coalesce(m.actual_duration_minutes,m.estimated_duration_minutes,105)::int,
 array_remove(array[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id],null),m.team1_id,m.team2_id
FROM public.tournament_doubles_matches m JOIN public.tournament_world_competitions c ON c.id=m.competition_id
JOIN public.tournament_editions e ON e.id=c.tournament_edition_id
LEFT JOIN public.tournament_doubles_teams t1 ON t1.id=m.team1_id
LEFT JOIN public.tournament_doubles_teams t2 ON t2.id=m.team2_id;
CREATE TABLE ace_doubles_review_private.priority_original_days_v1 (
 match_id uuid PRIMARY KEY, original_day integer NOT NULL
);
REVOKE ALL ON ace_doubles_review_private.priority_fixtures_v1,ace_doubles_review_private.priority_original_days_v1 FROM PUBLIC,anon,authenticated;

-- Successor, including the qualifier-to-main-draw boundary.
CREATE FUNCTION ace_doubles_review_private.priority_successor_v1(p_id uuid)
RETURNS uuid LANGUAGE sql STABLE SET search_path TO public,pg_temp AS $$
 SELECT coalesce(
 (SELECT n.id FROM ace_doubles_review_private.priority_fixtures_v1 m
 JOIN ace_doubles_review_private.priority_fixtures_v1 n ON n.competition_id=m.competition_id AND n.doubles=m.doubles
 AND n.phase=m.phase AND n.round_number=m.round_number+1 AND n.match_number=(m.match_number+1)/2 WHERE m.id=p_id LIMIT 1),
 (SELECT n.id FROM ace_doubles_review_private.priority_fixtures_v1 m
 JOIN public.tournament_qualifier_slots q ON q.competition_id=m.competition_id AND q.section_number=m.match_number
 JOIN ace_doubles_review_private.priority_fixtures_v1 n ON n.competition_id=m.competition_id AND NOT n.doubles
 AND n.phase='main_draw' AND n.round_number=1 AND n.match_number=(q.bracket_slot+1)/2
 JOIN public.tournament_world_competitions c ON c.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=c.tournament_edition_id
 JOIN public.tournament_series s ON s.id=e.tournament_series_id
 JOIN public.tournament_categories tc ON tc.code=s.category_code
 WHERE m.id=p_id AND NOT m.doubles AND m.phase='qualification' AND m.round_number=tc.qualification_rounds_max LIMIT 1)
 );
$$;

CREATE FUNCTION ace_doubles_review_private.priority_move_v1(p_id uuid,p_ready bigint,p_final uuid,p_depth integer DEFAULT 0)
RETURNS boolean LANGUAGE plpgsql SET search_path TO public,pg_temp AS $$
DECLARE m record; w record; r record; v_orig int; v_end int; d int; s int; c int; v_start bigint;
 v_next uuid; v_next_row record; v_people uuid[]; v_p uuid; v_base int; v_player_ready bigint;
BEGIN
 IF p_depth>7 THEN RETURN false; END IF;
 SELECT * INTO m FROM ace_doubles_review_private.priority_fixtures_v1 WHERE id=p_id;
 IF m.id IS NULL OR m.status<>'scheduled' OR m.scheduled_start_minute IS NULL THEN RETURN false; END IF;
 IF public.is_national_team_engine_competition_v1(m.competition_id) THEN RETURN false; END IF;
 IF m.doubles THEN
   PERFORM 1 FROM public.tournament_doubles_matches WHERE id=p_id AND status='scheduled' FOR UPDATE;
 ELSE
   PERFORM 1 FROM public.tournament_matches WHERE id=p_id AND status='scheduled' FOR UPDATE;
 END IF;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO w FROM public.get_competition_window_v1(m.competition_id);
 SELECT sr.* INTO r FROM public.tournament_match_scheduling_rules sr JOIN public.tournament_series ts ON ts.category_code=sr.category_code
 JOIN public.tournament_editions e ON e.tournament_series_id=ts.id JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=e.id
 WHERE wc.id=m.competition_id;
 IF w.end_absolute_day IS NULL OR r.court_count IS NULL THEN RETURN false; END IF;
 INSERT INTO ace_doubles_review_private.priority_original_days_v1 VALUES(p_id,m.abs_day) ON CONFLICT DO NOTHING;
 SELECT original_day INTO v_orig FROM ace_doubles_review_private.priority_original_days_v1 WHERE match_id=p_id;
 v_base:=(m.season_number-1)*366+2;
 v_end:=least(w.end_absolute_day,v_orig+1,v_base+52*7-1);
 -- Full-week qualifications must finish before the first main round.
 IF m.phase='qualification' THEN
   IF m.doubles THEN RETURN false; END IF; -- legacy doubles qualification feeder mapping requires manual reconciliation
   SELECT least(v_end,coalesce(min(abs_day),v_end)) INTO v_end
   FROM ace_doubles_review_private.priority_fixtures_v1 f WHERE f.competition_id=m.competition_id AND NOT f.doubles AND f.phase='main_draw';
 END IF;
 -- Include every still possible feeder participant, not only already populated slots.
 WITH RECURSIVE feeders AS (
 SELECT m.id AS id UNION
 SELECT f.id FROM feeders a JOIN ace_doubles_review_private.priority_fixtures_v1 f
 ON f.competition_id=m.competition_id AND f.doubles=m.doubles AND f.status IN ('scheduled','in_progress')
 WHERE ace_doubles_review_private.priority_successor_v1(f.id)=a.id
 )
 SELECT array_agg(DISTINCT p) INTO v_people FROM feeders a JOIN ace_doubles_review_private.priority_fixtures_v1 f ON f.id=a.id CROSS JOIN LATERAL unnest(f.players) p;
 v_people:=coalesce(v_people,m.players);
 v_next:=ace_doubles_review_private.priority_successor_v1(p_id);
 FOR d IN m.abs_day..v_end LOOP
 FOR s IN SELECT DISTINCT x FROM unnest(r.regular_slot_minutes||r.late_slot_minutes) x ORDER BY x LOOP
   v_start:=d::bigint*1440+s;
   IF v_start<greatest(p_ready,m.abs_day::bigint*1440+m.scheduled_start_minute,public.current_game_second_v1()/60+10) THEN CONTINUE; END IF;
   IF s+m.duration>1440 THEN CONTINUE; END IF;
   IF NOT EXISTS(SELECT 1 FROM public.tournament_schedule_slots sl JOIN public.tournament_world_competitions wc ON wc.tournament_edition_id=sl.tournament_edition_id WHERE wc.id=m.competition_id AND sl.season_week=(d-v_base)/7+1 AND sl.phase IN (m.phase,'full')) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 f WHERE f.id<>p_id AND f.id<>p_final AND f.status='in_progress' AND f.players&&v_people) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM public.player_calendar_commitments k WHERE k.player_id=ANY(v_people) AND k.status='committed'
       AND k.competition_id IS DISTINCT FROM m.competition_id AND k.source_type IN ('training_camp','national_team') AND d BETWEEN k.starts_absolute_day AND k.ends_absolute_day) THEN CONTINUE; END IF;
   -- No overlapping match, more than two matches/day, or geographically separate
   -- commitment for anyone who could feed this match. The direct predecessor and
   -- successor are checked separately (the latter may be moved atomically).
   IF EXISTS(SELECT 1 FROM unnest(v_people) p WHERE
       (SELECT count(*) FROM ace_doubles_review_private.priority_fixtures_v1 f WHERE f.id<>p_id AND f.id<>p_final AND f.status IN ('scheduled','in_progress','completed') AND f.abs_day=d AND p=ANY(f.players))>=2
       OR EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 f WHERE f.id<>p_id AND f.id<>p_final AND f.id IS DISTINCT FROM v_next
         AND f.status IN ('scheduled','in_progress','completed') AND p=ANY(f.players)
         AND f.scheduled_start_minute IS NOT NULL AND (
           (f.competition_id<>m.competition_id AND abs(f.abs_day-d)<=1)
           OR (v_start<f.abs_day::bigint*1440+f.scheduled_start_minute+f.duration+180
              AND f.abs_day::bigint*1440+f.scheduled_start_minute<v_start+m.duration+180)))) THEN CONTINUE; END IF;
   -- Predecessors must finish and recover; for doubles, on an earlier day.
   IF EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 f
      WHERE f.competition_id=m.competition_id AND f.doubles=m.doubles AND f.status IN ('scheduled','in_progress','completed') AND ace_doubles_review_private.priority_successor_v1(f.id)=p_id
      AND (f.scheduled_start_minute IS NULL OR (m.doubles AND f.abs_day>=d)
        OR f.abs_day::bigint*1440+f.scheduled_start_minute+f.duration+180>v_start)) THEN CONTINUE; END IF;
   FOR c IN 1..r.court_count LOOP
     IF EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 f WHERE f.id<>p_id AND f.id<>p_final AND f.competition_id=m.competition_id
       AND f.status IN ('scheduled','in_progress','completed') AND f.abs_day=d AND f.court_number=c AND f.scheduled_start_minute IS NOT NULL
       AND s<f.scheduled_start_minute+f.duration+15 AND f.scheduled_start_minute<s+m.duration+15) THEN CONTINUE; END IF;
     BEGIN
       IF m.doubles THEN
         UPDATE public.tournament_doubles_matches SET scheduled_season_week=(d-v_base)/7+1,scheduled_day=(d-v_base)%7+1,
           scheduled_start_minute=s,court_number=c,schedule_reason='conflict_rescheduled',updated_at=now() WHERE id=p_id AND status='scheduled';
       ELSE
         UPDATE public.tournament_matches SET scheduled_season_week=(d-v_base)/7+1,scheduled_day=(d-v_base)%7+1,
           scheduled_start_minute=s,court_number=c,schedule_reason='travel_accommodation',updated_at=now() WHERE id=p_id AND status='scheduled';
       END IF;
       IF NOT FOUND THEN RAISE SQLSTATE 'PZ001'; END IF;
       IF v_next IS NOT NULL THEN
         SELECT * INTO v_next_row FROM ace_doubles_review_private.priority_fixtures_v1 WHERE id=v_next;
         v_player_ready:=greatest(v_start+m.duration+180,case when m.doubles then (d+1)::bigint*1440 else 0 end);
         IF v_next_row.scheduled_start_minute IS NULL OR v_next_row.abs_day::bigint*1440+v_next_row.scheduled_start_minute<v_player_ready THEN
           IF NOT ace_doubles_review_private.priority_move_v1(v_next,v_player_ready,p_final,p_depth+1) THEN RAISE SQLSTATE 'PZ001'; END IF;
         END IF;
       END IF;
       RETURN true;
     EXCEPTION WHEN SQLSTATE 'PZ001' THEN NULL;
     END;
   END LOOP;
 END LOOP; END LOOP;
 RETURN false;
END;
$$;
CREATE TABLE ace_doubles_review_private.priority_inflight_v1(match_id uuid PRIMARY KEY);
REVOKE ALL ON ace_doubles_review_private.priority_inflight_v1 FROM PUBLIC,anon,authenticated;

-- Exactly one blocked side may be withdrawn; never invent a winner if both
-- sides are unable to attend, never touch a started match or a simulation.
CREATE FUNCTION ace_doubles_review_private.priority_withdraw_v1(p_id uuid,p_blocked uuid[])
RETURNS boolean LANGUAGE plpgsql SET search_path TO public,pg_temp AS $$
DECLARE m record; t record; v_side uuid; v_other uuid; v_p record;
BEGIN
 SELECT * INTO m FROM ace_doubles_review_private.priority_fixtures_v1 WHERE id=p_id;
 IF m.id IS NULL OR m.status<>'scheduled' OR m.side1 IS NULL OR m.side2 IS NULL THEN RETURN false; END IF;
 IF m.doubles THEN
   IF EXISTS(SELECT 1 FROM public.tournament_doubles_matches WHERE id=m.id AND started_at IS NOT NULL) THEN RETURN false; END IF;
   SELECT * INTO t FROM public.tournament_doubles_teams WHERE id=m.side1;
   IF array[t.player1_id,t.player2_id]&&p_blocked THEN v_side:=m.side1;v_other:=m.side2; END IF;
   SELECT * INTO t FROM public.tournament_doubles_teams WHERE id=m.side2;
   IF array[t.player1_id,t.player2_id]&&p_blocked THEN
      IF v_side IS NOT NULL THEN RETURN false; END IF; v_side:=m.side2;v_other:=m.side1;
   END IF;
   IF v_side IS NULL THEN RETURN false; END IF;
   SELECT * INTO t FROM public.tournament_doubles_teams WHERE id=v_side AND status='active' FOR UPDATE;
   IF NOT FOUND THEN RETURN false; END IF;
   UPDATE public.tournament_doubles_teams SET status='withdrawn',withdrawn_at=now(),updated_at=now() WHERE id=v_side;
   UPDATE public.tournament_doubles_partner_invitations SET status='cancelled',responded_at=now(),updated_at=now()
    WHERE competition_id=m.competition_id AND status='pending' AND (inviter_player_id IN(t.player1_id,t.player2_id) OR invitee_player_id IN(t.player1_id,t.player2_id));
   UPDATE public.tournament_doubles_matches SET status='walkover',winner_team_id=v_other,completion_reason='team_withdrawal',completed_at=now(),updated_at=now()
    WHERE id=m.id AND status='scheduled';
   IF NOT FOUND THEN RAISE SQLSTATE 'PZ001'; END IF;
   p_blocked:=array[t.player1_id,t.player2_id];
 ELSE
   IF m.side1=ANY(p_blocked) AND m.side2=ANY(p_blocked) THEN RETURN false; END IF;
   IF m.side1=ANY(p_blocked) THEN v_side:=m.side1;v_other:=m.side2; ELSIF m.side2=ANY(p_blocked) THEN v_side:=m.side2;v_other:=m.side1; ELSE RETURN false; END IF;
   IF EXISTS(SELECT 1 FROM public.tournament_match_simulations WHERE match_id=m.id) THEN RETURN false; END IF;
   UPDATE public.tournament_matches SET status='completed',winner_id=v_other,completion_reason='travel_no_show',
    started_at=coalesce(started_at,now()),completed_at=now(),actual_duration_minutes=null,updated_at=now()
    WHERE id=m.id AND status='scheduled' AND started_at IS NULL;
   IF NOT FOUND THEN RETURN false; END IF;
   p_blocked:=array[v_side];
 END IF;
 FOR v_p IN SELECT id,owner_user_id FROM public.players WHERE id=ANY(p_blocked) AND owner_user_id IS NOT NULL LOOP
   PERFORM public.emit_notification_v1(v_p.owner_user_id,v_p.id,'tournament.match.travel_no_show',
    'Tournament withdrawal — unfinished final','Your previous tournament final takes priority. The next match could not be postponed safely.',
    '/game/calendar?tab=tournament-calendar',jsonb_build_object('match_id',m.id,'competition_id',m.competition_id),
    'final-priority-withdraw:'||m.id::text||':'||v_p.id::text);
 END LOOP;
 RETURN true;
END;
$$;

-- Evaluate every finalist's first published match in the following event.
-- Hard non-tournament commitments and ambiguous/unpublished entries fail closed.
CREATE FUNCTION ace_doubles_review_private.final_priority_v1(p_final uuid,p_start bigint,p_end bigint)
RETURNS boolean LANGUAGE plpgsql SET search_path TO public,pg_temp AS $$
DECLARE f record; src record; dst record; l record; m record; p uuid; v_ready bigint; v_quote jsonb;
 v_original_end int; v_blocked uuid[]; v_affected uuid[]; v_moved boolean; v_p record;
BEGIN
 PERFORM pg_advisory_xact_lock(171106,20261117);
 SELECT * INTO f FROM ace_doubles_review_private.priority_fixtures_v1 WHERE id=p_final AND doubles;
 IF f.id IS NULL OR f.round_number<>ceil(log(2::numeric,f.bracket_size::numeric))::int OR cardinality(f.players)<>4 THEN RETURN false; END IF;
 SELECT s.*,w.end_absolute_day INTO src FROM public.tournament_world_competitions c JOIN public.tournament_editions e ON e.id=c.tournament_edition_id
 JOIN public.tournament_series s ON s.id=e.tournament_series_id CROSS JOIN LATERAL public.get_competition_window_v1(c.id) w WHERE c.id=f.competition_id;
 IF src.end_absolute_day IS NULL THEN RETURN false; END IF;
 INSERT INTO ace_doubles_review_private.priority_inflight_v1 VALUES(p_final) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN false; END IF;
 BEGIN
 FOREACH p IN ARRAY f.players LOOP
   IF EXISTS(SELECT 1 FROM public.player_calendar_commitments k WHERE k.player_id=p AND k.status='committed'
      AND k.competition_id IS DISTINCT FROM f.competition_id AND k.source_type IN ('training_camp','national_team')
      AND k.starts_absolute_day<=p_end/1440+1 AND k.ends_absolute_day>=p_start/1440-1) THEN RAISE SQLSTATE 'PZ001'; END IF;
   FOR l IN SELECT * FROM public.player_commitment_locations_v1(p) x
      WHERE x.reference_id<>f.competition_id::text AND x.start_absolute_day<=p_end/1440+3 AND x.end_absolute_day>=p_start/1440-1
   LOOP
     IF l.commitment_type<>'tournament' THEN RAISE SQLSTATE 'PZ001'; END IF;
     SELECT s.*,w.start_absolute_day INTO dst FROM public.tournament_world_competitions c JOIN public.tournament_editions e ON e.id=c.tournament_edition_id
     JOIN public.tournament_series s ON s.id=e.tournament_series_id CROSS JOIN LATERAL public.get_competition_window_v1(c.id) w WHERE c.id=l.reference_id::uuid;
     IF dst.start_absolute_day IS NULL OR dst.start_absolute_day<=src.end_absolute_day THEN RAISE SQLSTATE 'PZ001'; END IF;
     v_quote:=public.travel_leg_quote_v1(src.city,src.country_code,src.latitude,src.longitude,dst.city,dst.country_code,dst.latitude,dst.longitude);
     IF v_quote->>'estimated_hours_one_way' IS NULL THEN RAISE SQLSTATE 'PZ001'; END IF;
     v_ready:=p_end+180+ceil((v_quote->>'estimated_hours_one_way')::numeric*60)::bigint;
     IF EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 x WHERE x.competition_id=l.reference_id::uuid AND p=ANY(x.players)
      AND x.status IN ('in_progress','completed') AND x.completion_reason IS DISTINCT FROM 'travel_no_show' AND x.abs_day>=src.end_absolute_day AND x.abs_day::bigint*1440+coalesce(x.scheduled_start_minute,600)<v_ready)
      THEN RAISE SQLSTATE 'PZ001'; END IF;
     IF NOT EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 x WHERE x.competition_id=l.reference_id::uuid AND p=ANY(x.players)
      AND x.status IN ('scheduled','in_progress','completed')) THEN
       -- No concrete fixture to move; if the tournament's first day is safely
       -- later, leave it alone, otherwise require an operator.
       IF l.start_absolute_day::bigint*1440<v_ready THEN RAISE SQLSTATE 'PZ001'; END IF;
       CONTINUE;
     END IF;
     FOR m IN SELECT * FROM ace_doubles_review_private.priority_fixtures_v1 x
       WHERE x.competition_id=l.reference_id::uuid AND p=ANY(x.players) AND x.status='scheduled'
       AND (x.scheduled_start_minute IS NULL OR x.abs_day::bigint*1440+x.scheduled_start_minute<v_ready)
       ORDER BY x.abs_day,x.scheduled_start_minute,x.id
     LOOP
       -- Re-read after earlier finalists' changes, then plan for all finalists in this fixture.
       SELECT * INTO m FROM ace_doubles_review_private.priority_fixtures_v1 WHERE id=m.id;
       IF m.status<>'scheduled' OR m.abs_day::bigint*1440+m.scheduled_start_minute>=v_ready THEN CONTINUE; END IF;
       v_blocked:=array(SELECT unnest(f.players) INTERSECT SELECT unnest(m.players));
       IF m.scheduled_start_minute IS NULL THEN RAISE SQLSTATE 'PZ001'; END IF;
       BEGIN
         IF NOT ace_doubles_review_private.priority_move_v1(m.id,v_ready,p_final) THEN RAISE SQLSTATE 'PZ001'; END IF;
         v_moved:=true;
       EXCEPTION WHEN SQLSTATE 'PZ001' THEN v_moved:=false;
       END;
       IF NOT v_moved THEN
         -- Only a first playable match is eligible for automatic withdrawal.
         IF EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 x WHERE x.competition_id=m.competition_id
          AND x.doubles=m.doubles AND x.status IN ('completed','in_progress') AND x.completion_reason IS DISTINCT FROM 'travel_no_show' AND x.players&&v_blocked) THEN RAISE SQLSTATE 'PZ001'; END IF;
         IF NOT ace_doubles_review_private.priority_withdraw_v1(m.id,v_blocked) THEN RAISE SQLSTATE 'PZ001'; END IF;
       ELSE
         FOR v_p IN SELECT id,owner_user_id FROM public.players WHERE id=ANY(m.players) AND owner_user_id IS NOT NULL LOOP
           PERFORM public.emit_notification_v1(v_p.owner_user_id,v_p.id,'tournament.match.rescheduled',
           'Match rescheduled — previous tournament final','The match was moved to allow completion of the previous tournament final and travel.',
           '/game/calendar?tab=tournament-calendar',jsonb_build_object('match_id',m.id,'competition_id',m.competition_id),
           'final-priority-move:'||m.id::text||':'||v_p.id::text);
         END LOOP;
       END IF;
     END LOOP;
   END LOOP;
 END LOOP;
 EXCEPTION WHEN SQLSTATE 'PZ001' THEN
   DELETE FROM ace_doubles_review_private.priority_inflight_v1 WHERE match_id=p_final; RETURN false;
 END;
 DELETE FROM ace_doubles_review_private.priority_inflight_v1 WHERE match_id=p_final;
 RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.priority_successor_v1(uuid),
 ace_doubles_review_private.priority_move_v1(uuid,bigint,uuid,integer),
 ace_doubles_review_private.priority_withdraw_v1(uuid,uuid[]),
 ace_doubles_review_private.final_priority_v1(uuid,bigint,bigint) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION ace_doubles_review_private.priority_pending_final_v1(p_match uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO public,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_doubles_review_private.priority_fixtures_v1 m
 JOIN ace_doubles_review_private.priority_fixtures_v1 f ON f.competition_id<>m.competition_id AND f.doubles
   AND f.players&&m.players AND f.status IN ('scheduled','in_progress')
   AND f.round_number=ceil(log(2::numeric,f.bracket_size::numeric))::int
 CROSS JOIN LATERAL public.get_competition_window_v1(f.competition_id) fw
 CROSS JOIN LATERAL public.get_competition_window_v1(m.competition_id) mw
 WHERE m.id=p_match AND cardinality(f.players)=4 AND fw.end_absolute_day<mw.start_absolute_day);
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.priority_pending_final_v1(uuid) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.schedule_doubles_match_v1(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  m public.tournament_doubles_matches%rowtype;
  v_season integer;v_category text;v_start_abs integer;v_end_abs integer;v_preferred_abs integer;v_abs integer;
  v_earliest_abs integer;v_search_end integer;v_floor integer;v_feeder_day integer;v_event_start integer;v_event_end integer;
  v_week integer;v_day integer;v_base integer;v_duration integer;v_recovery integer;v_courts integer;
  v_slots smallint[];v_slot integer;v_court integer;v_player uuid;v_players uuid[];v_conflict boolean;v_surface text;
  v_game_minute bigint:=public.current_game_second_v1()/60; v_final boolean;
  t1 public.tournament_doubles_teams%rowtype;t2 public.tournament_doubles_teams%rowtype;
begin
  PERFORM pg_advisory_xact_lock(171106,20261117);
  select * into m from public.tournament_doubles_matches where id=p_match_id for update;
  if m.id is null then return jsonb_build_object('status','missing'); end if;
  if exists(select 1 from ace_doubles_review_private.priority_inflight_v1 where match_id=m.id) then return jsonb_build_object('status','priority_inflight'); end if;
  v_final:=m.round_number=ceil(log(2::numeric,m.bracket_size::numeric))::int;
  if m.status<>'scheduled' or m.team1_id is null or m.team2_id is null then return jsonb_build_object('status','not_ready'); end if;
  select * into t1 from public.tournament_doubles_teams where id=m.team1_id;
  select * into t2 from public.tournament_doubles_teams where id=m.team2_id;
  v_players:=array[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id];
  select e.season_number,ts.category_code,ts.surface,
   w.start_absolute_day,w.end_absolute_day,
         ds.estimated_match_duration_minutes,ds.minimum_recovery_minutes,sr.court_count,
         sr.regular_slot_minutes||sr.late_slot_minutes
  into v_season,v_category,v_surface,v_event_start,v_event_end,v_duration,v_recovery,v_courts,v_slots
  from public.tournament_world_competitions wc
  join public.tournament_editions e on e.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=e.tournament_series_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ts.id
  join public.tournament_match_scheduling_rules sr on sr.category_code=ts.category_code
  cross join lateral public.get_competition_window_v1(wc.id) w
  where wc.id=m.competition_id;
  if v_event_start is null or v_event_end is null or v_courts is null then return jsonb_build_object('status','no_window'); end if;
  v_base:=(v_season-1)*366+2;
  if m.round_number in (101,102) then
    select start_day,end_day into v_start_abs,v_end_abs from ace_doubles_review_private.qualification_window_v1(m.competition_id);
    if v_start_abs is null or v_end_abs<v_start_abs then return jsonb_build_object('status','no_qualification_window');end if;
    v_preferred_abs:=least(v_end_abs,v_start_abs+m.round_number-101);
    v_floor:=v_preferred_abs;v_search_end:=v_end_abs;
  else
    select preferred_start,earliest_start,normal_end into v_start_abs,v_earliest_abs,v_end_abs
      from ace_doubles_review_private.weekly_doubles_window_v2(v_event_start,v_event_end);
    v_preferred_abs:=least(v_end_abs,v_start_abs+ace_doubles_review_private.doubles_round_offset_v2(m.bracket_size,m.round_number));
    v_feeder_day:=ace_doubles_review_private.doubles_feeder_day_v2(m.id);
    v_preferred_abs:=greatest(v_preferred_abs,coalesce(v_feeder_day+1,v_preferred_abs));
    v_floor:=case when m.round_number=1 then v_earliest_abs else v_preferred_abs end;
    v_search_end:=least(v_end_abs+2,v_base+52*7-1);
  end if;
  for v_abs in
    select d from generate_series(greatest(v_floor,(v_game_minute/1440)::integer),v_search_end) d
    order by case when d=v_preferred_abs then 0 when d<v_preferred_abs then 1 else 2 end,
             case when d<v_preferred_abs then -d else d end
  loop
    if v_abs>v_end_abs and not v_final and exists(select 1 from unnest(v_players) p
       where not ace_doubles_review_private.doubles_extension_safe_v2(p,m.competition_id,v_abs)) then continue; end if;
    v_week:=floor((v_abs-v_base)::numeric/7)::integer+1;v_day:=mod(v_abs-v_base,7)+1;
    if v_week<1 or v_day not between 1 and 7 then continue; end if;
    foreach v_slot in array v_slots loop
      -- A newly booked/rescheduled match cannot be set in the past.
      if v_abs::bigint*1440+v_slot<=v_game_minute+10 then continue; end if;
      for v_court in 1..v_courts loop
        if exists(
          select 1 from public.tournament_matches sm
          left join public.tournament_match_simulations sim on sim.match_id=sm.id
          where sm.competition_id=m.competition_id and sm.scheduled_season_week=v_week and sm.scheduled_day=v_day
            and sm.court_number=v_court and sm.scheduled_start_minute is not null and sm.status not in ('cancelled','bye')
            and v_slot < sm.scheduled_start_minute+15+coalesce(sm.actual_duration_minutes,
             case when sim.match_id is not null then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
             sm.estimated_duration_minutes,150)
            and sm.scheduled_start_minute < v_slot+v_duration+15
        ) or exists(
          select 1 from public.tournament_doubles_matches dm
          where dm.competition_id=m.competition_id and dm.id<>m.id and dm.scheduled_season_week=v_week and dm.scheduled_day=v_day
            and dm.court_number=v_court and dm.scheduled_start_minute is not null and dm.status not in ('cancelled','bye')
            and v_slot < dm.scheduled_start_minute+15+coalesce(dm.actual_duration_minutes,dm.estimated_duration_minutes,v_duration)
            and dm.scheduled_start_minute < v_slot+v_duration+15
        ) then continue; end if;
        BEGIN
        if v_final and v_abs>=v_end_abs-1 then
          if not ace_doubles_review_private.final_priority_v1(m.id,v_abs::bigint*1440+v_slot,v_abs::bigint*1440+v_slot+v_duration) then raise SQLSTATE 'PZ001'; end if;
        end if;
        v_conflict:=false;
        foreach v_player in array v_players loop
          if public.player_match_count_on_game_day_v1(v_player,v_season,v_week,v_day,m.id)>=2
             or public.player_match_slot_conflict_v1(v_player,m.competition_id,v_season,v_week,v_day,v_slot,v_duration,v_recovery,m.id) then
            v_conflict:=true;exit;
          end if;
        end loop;
        if not v_conflict then
          update public.tournament_doubles_matches
          set scheduled_season_week=v_week,scheduled_day=v_day,scheduled_start_minute=v_slot,court_number=v_court,
              estimated_duration_minutes=v_duration,schedule_reason=case when v_abs=v_preferred_abs then 'standard' else 'conflict_rescheduled' end,updated_at=now()
          where id=m.id;
          return jsonb_build_object('status','scheduled','season_week',v_week,'day',v_day,'start_minute',v_slot,'court_number',v_court);
        end if;
        raise SQLSTATE 'PZ001';
        EXCEPTION WHEN SQLSTATE 'PZ001' THEN NULL;
        END;
      end loop;
    end loop;
  end loop;
  update public.tournament_doubles_matches set scheduled_start_minute=null,court_number=null,schedule_reason='conflict_pending',updated_at=now() where id=m.id;
  return jsonb_build_object('status','no_valid_slot');
end;$function$
;
CREATE OR REPLACE FUNCTION public.process_due_doubles_matches_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 m record;
 v_now bigint;
 v_started integer:=0;
 v_held integer:=0;
 v_rebooked integer:=0;
 v_failed integer:=0;
 v_players uuid[];
 v_player uuid;
 v_conflict boolean;
 v_result jsonb;
 v_recovery integer;
 v_window record; v_feeder_day integer;
 v_q_start integer;v_q_end integer;v_booked_day integer;
BEGIN
 -- Serialize singles and doubles starts in the same database transaction.
 PERFORM pg_advisory_xact_lock(171106,20261117);
 v_now:=public.current_game_second_v1();
 FOR m IN SELECT id FROM public.tournament_doubles_matches
     WHERE status='scheduled' AND scheduled_start_minute IS NULL
       AND team1_id IS NOT NULL AND team2_id IS NOT NULL
     ORDER BY created_at LIMIT 50
 LOOP
   PERFORM public.schedule_doubles_match_v1(m.id);
 END LOOP;

 FOR m IN
   SELECT dm.id,dm.competition_id,dm.round_number,dm.bracket_size,dm.scheduled_season_week,dm.scheduled_day,
          dm.scheduled_start_minute,dm.court_number,
          coalesce(dm.estimated_duration_minutes,105) duration_minutes,
          ed.season_number,
          coalesce(ds.minimum_recovery_minutes,60) recovery_minutes,
          t1.player1_id p1,t1.player2_id p2,t2.player1_id p3,t2.player2_id p4
   FROM public.tournament_doubles_matches dm
   JOIN public.tournament_world_competitions wc ON wc.id=dm.competition_id
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
   JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id
   JOIN public.tournament_doubles_teams t1 ON t1.id=dm.team1_id
   JOIN public.tournament_doubles_teams t2 ON t2.id=dm.team2_id
   WHERE dm.status='scheduled' AND dm.team1_id IS NOT NULL AND dm.team2_id IS NOT NULL
      AND dm.scheduled_start_minute IS NOT NULL
      AND public.doubles_match_game_second_v1(dm.id)<=v_now
   ORDER BY public.doubles_match_game_second_v1(dm.id),dm.id LIMIT 25
 LOOP
   IF ace_doubles_review_private.priority_pending_final_v1(m.id) THEN v_held:=v_held+1;CONTINUE; END IF;
   v_players:=array[m.p1,m.p2,m.p3,m.p4];
   v_booked_day:=(m.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1;
   v_q_start:=NULL;v_q_end:=NULL;
   SELECT pol.* INTO v_window FROM public.get_competition_window_v1(m.competition_id) w
     CROSS JOIN LATERAL ace_doubles_review_private.weekly_doubles_window_v2(w.start_absolute_day,w.end_absolute_day) pol;
   v_feeder_day:=ace_doubles_review_private.doubles_feeder_day_v2(m.id);
   IF m.round_number IN (101,102) THEN SELECT start_day,end_day INTO v_q_start,v_q_end FROM ace_doubles_review_private.qualification_window_v1(m.competition_id); END IF;
   IF v_booked_day<>(v_now/86400)::integer
      OR (m.round_number IN (101,102) AND (v_q_start IS NULL OR v_booked_day NOT BETWEEN v_q_start AND v_q_end))
      OR (m.round_number NOT IN (101,102) AND (v_window.earliest_start IS NULL
           OR v_booked_day NOT BETWEEN v_window.earliest_start AND least(v_window.normal_end+2,(m.season_number-1)*366+2+52*7-1)
           OR (v_feeder_day IS NOT NULL AND v_booked_day<=v_feeder_day)
           OR (v_booked_day>v_window.normal_end AND m.round_number<>ceil(log(2::numeric,m.bracket_size::numeric))::int AND EXISTS(SELECT 1 FROM unnest(v_players) pid
              WHERE NOT ace_doubles_review_private.doubles_extension_safe_v2(pid,m.competition_id,v_booked_day))))) THEN
     UPDATE public.tournament_doubles_matches SET scheduled_start_minute=NULL,court_number=NULL,schedule_reason='conflict_pending',updated_at=now() WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1; ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;
   -- A live singles replay is still a real occupied match, regardless of
   -- how far the game clock advanced while the replay was playing.
   IF EXISTS (
     SELECT 1 FROM public.tournament_matches sm
     WHERE sm.status='in_progress'
       AND (
         sm.player1_id=ANY(v_players) OR sm.player2_id=ANY(v_players)
         OR (sm.competition_id=m.competition_id AND sm.court_number=m.court_number)
       )
   ) THEN
     v_held:=v_held+1;
     CONTINUE;
   END IF;

   BEGIN
   v_conflict:=false;
   IF m.round_number=ceil(log(2::numeric,m.bracket_size::numeric))::int AND v_booked_day>=v_window.normal_end-1 THEN
     IF NOT ace_doubles_review_private.final_priority_v1(m.id,v_now/60,v_now/60+m.duration_minutes) THEN
       RAISE SQLSTATE 'PZ002';
     END IF;
   END IF;
   FOREACH v_player IN ARRAY v_players LOOP
     IF v_player IS NULL THEN CONTINUE; END IF;
     IF public.player_match_count_on_game_day_v1(v_player,m.season_number,m.scheduled_season_week,m.scheduled_day,m.id)>=2 OR public.player_match_slot_conflict_v1(
       v_player,m.competition_id,m.season_number,m.scheduled_season_week,
       m.scheduled_day,m.scheduled_start_minute,m.duration_minutes,
       m.recovery_minutes,m.id
     ) THEN
       v_conflict:=true; EXIT;
     END IF;
   END LOOP;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_matches sm
       LEFT JOIN public.tournament_match_simulations sim ON sim.match_id=sm.id
       WHERE sm.competition_id=m.competition_id
         AND sm.court_number=m.court_number
         AND sm.scheduled_season_week=m.scheduled_season_week
         AND sm.scheduled_day=m.scheduled_day
         AND sm.status IN ('scheduled','in_progress','completed')
         AND sm.player1_id IS NOT NULL AND sm.player2_id IS NOT NULL
         AND sm.scheduled_start_minute IS NOT NULL
         AND sm.scheduled_start_minute<=m.scheduled_start_minute
         AND m.scheduled_start_minute <
             sm.scheduled_start_minute+
             coalesce(sm.actual_duration_minutes,
               case when sim.match_id is not null
                 then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
               sm.estimated_duration_minutes,150)+15
      ) INTO v_conflict;
   END IF;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_doubles_matches dm2
       WHERE dm2.competition_id=m.competition_id AND dm2.id<>m.id
         AND dm2.court_number=m.court_number
         AND dm2.scheduled_season_week=m.scheduled_season_week
         AND dm2.scheduled_day=m.scheduled_day
         AND dm2.status IN ('scheduled','completed')
         AND dm2.scheduled_start_minute IS NOT NULL
         AND (dm2.scheduled_start_minute<m.scheduled_start_minute
              OR (dm2.scheduled_start_minute=m.scheduled_start_minute AND dm2.id<m.id))
         AND m.scheduled_start_minute <
              dm2.scheduled_start_minute+
              coalesce(dm2.actual_duration_minutes,dm2.estimated_duration_minutes,105)+15
      ) INTO v_conflict;
   END IF;

   IF v_conflict THEN RAISE SQLSTATE 'PZ001'; END IF;
   EXCEPTION WHEN SQLSTATE 'PZ001' THEN v_conflict:=true;
   WHEN SQLSTATE 'PZ002' THEN v_held:=v_held+1; CONTINUE;
   END;
   IF v_conflict THEN
     UPDATE public.tournament_doubles_matches
       SET scheduled_start_minute=NULL,court_number=NULL,
           schedule_reason='conflict_pending',updated_at=now()
       WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1;
     ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;

   v_result:=ace_doubles_review_private.route_due_v1(m.id);
   IF v_result->>'status' IN ('reserved','completed') THEN v_started:=v_started+1;
   ELSE v_held:=v_held+1; END IF;
 END LOOP;
 RETURN jsonb_build_object('processed',v_started,'held_live',v_held,
                           'rescheduled',v_rebooked,'no_safe_slot',v_failed);
END;
$function$
;
CREATE OR REPLACE FUNCTION public.player_commitment_locations_v1(p_player_id uuid)
 RETURNS TABLE(commitment_type text, reference_id text, start_absolute_day integer, end_absolute_day integer, city text, country_code text, continent text, latitude double precision, longitude double precision)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
with camps as (
  select
    'training_camp'::text,
    b.id::text,
    b.start_absolute_day,
    b.end_absolute_day,
    l.city,
    l.country_code,
    l.continent,
    l.latitude,
    l.longitude
  from public.player_training_camp_bookings b
  join public.training_camp_programs p on p.id=b.program_id
  join public.training_camp_locations l on l.id=p.location_id
  where b.player_id=p_player_id
    and b.status in ('booked','active','completed')
), event_ids as (
  select competition_id from public.tournament_entries where player_id=p_player_id and entry_status in ('active','eliminated','champion')
  union
  select competition_id from public.tournament_doubles_teams where p_player_id in (player1_id,player2_id) and status in ('active','eliminated','champion','withdrawn')
), event_calendar as (
  select wc.id competition_id,ed.season_number,ts.category_code,
    coalesce(
      (select min((ed.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1) from public.tournament_matches m where m.competition_id=wc.id and m.draw_type='main_draw'),
      (select (ed.season_number-1)*366+2+(s.season_week-1)*7+case when s.phase='full' then tc.qualification_rounds_max when tc.main_draw_rest_day_first then 1 else 0 end
       from public.tournament_schedule_slots s where s.tournament_edition_id=ed.id and s.phase in ('main_draw','full') order by case when s.phase='main_draw' then 0 else 1 end,s.slot_order limit 1)
    )::integer main_start,
    (select (ed.season_number-1)*366+2+(min(s.season_week)-1)*7+case when tc.qualification_rest_day_first then 1 else 0 end
     from public.tournament_schedule_slots s where s.tournament_edition_id=ed.id and s.phase='qualification')::integer qual_start,
    w.start_absolute_day event_start,w.end_absolute_day event_end,
    ts.city,ts.country_code,public.country_continent_v1(ts.country_code) continent,ts.latitude,ts.longitude
  from event_ids i join public.tournament_world_competitions wc on wc.id=i.competition_id
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=ed.tournament_series_id
  join public.tournament_categories tc on tc.code=ts.category_code
  cross join lateral public.get_competition_window_v1(wc.id) w
  where wc.status<>'canceled' and ed.status<>'canceled' and not public.is_national_team_engine_competition_v1(wc.id)
), tournament_base as (
  select
    e.competition_id,
    e.draw_type,
    e.entry_status,
    te.season_number,
    ts.city,
    ts.country_code,
    public.country_continent_v1(ts.country_code) continent,
    ts.latitude,
    ts.longitude
  from public.tournament_entries e
  join public.tournament_world_competitions wc on wc.id=e.competition_id
  join public.tournament_editions te on te.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=te.tournament_series_id
  where e.player_id=p_player_id
    and e.entry_status in ('active','eliminated','champion')
    and wc.status<>'canceled'
    and te.status<>'canceled'
    and not public.is_national_team_engine_competition_v1(e.competition_id)
), tournaments as (
  select
    'tournament'::text commitment_type,
    tb.competition_id::text reference_id,
    coalesce(first_player.first_day,case when tb.draw_type='main_draw' then ec.main_start end,window_dates.start_absolute_day)::integer start_absolute_day,
    case
      when tb.entry_status='eliminated'
        then coalesce(elimination.elimination_absolute_day,completion.last_completed_absolute_day,first_player.first_day)::integer
      when tb.entry_status='champion'
        then coalesce(completion.last_completed_absolute_day,schedule_end.last_possible_day,first_player.first_day)::integer
      else coalesce(schedule_end.last_possible_day,first_player.first_day,window_dates.end_absolute_day)::integer
    end end_absolute_day,
    tb.city,
    tb.country_code,
    tb.continent,
    tb.latitude,
    tb.longitude
  from tournament_base tb
  join event_calendar ec on ec.competition_id=tb.competition_id
  left join lateral (
    select min(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer first_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and m.status not in ('bye','cancelled')
  ) first_player on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer last_possible_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.draw_type=tb.draw_type
      and m.status<>'cancelled'
  ) schedule_end on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer elimination_absolute_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.status='completed'
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
      and m.winner_id is not null
      and m.winner_id<>p_player_id
  ) elimination on true
  left join lateral (
    select max(
      ((tb.season_number-1)*366)+2+((m.scheduled_season_week-1)*7)+(m.scheduled_day-1)
    )::integer last_completed_absolute_day
    from public.tournament_matches m
    where m.competition_id=tb.competition_id
      and m.status='completed'
      and (m.player1_id=p_player_id or m.player2_id=p_player_id)
  ) completion on true
  left join lateral public.get_competition_window_v1(tb.competition_id) window_dates on true
  where first_player.first_day is not null
    or (tb.entry_status='active'
      and window_dates.start_absolute_day is not null
      and tb.season_number=(select season from public.get_current_game_day_internal_v1()))
), doubles_base as (
  select t.id,t.status,ec.*,
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active') active_count,
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active'
       and (a.entry_strength_snapshot,a.combined_ranking_points_snapshot,-extract(epoch from a.created_at))
        >(t.entry_strength_snapshot,t.combined_ranking_points_snapshot,-extract(epoch from t.created_at)))+
    (select count(*) from public.tournament_doubles_teams a where a.competition_id=t.competition_id and a.status='active' and a.entry_strength_snapshot=t.entry_strength_snapshot and a.combined_ranking_points_snapshot=t.combined_ranking_points_snapshot and a.created_at=t.created_at and a.id<t.id)+1 entry_rank,
    exists(select 1 from public.tournament_doubles_draw_publications p where p.competition_id=t.competition_id) published
  from public.tournament_doubles_teams t join event_calendar ec on ec.competition_id=t.competition_id
  where p_player_id in(t.player1_id,t.player2_id) and t.status in ('active','eliminated','champion','withdrawn')
), doubles_stays as (
  select 'tournament'::text commitment_type,d.id_competition::text reference_id,
    coalesce(m.first_day,
      case when not d.published and d.qual_start is not null and
         ((d.category_code='grand_slam_2000' and d.active_count>64 and d.entry_rank>56)
          or (d.category_code='masters_1000' and d.active_count>32 and d.entry_rank>28))
       then d.qual_start else d.main_start end,d.event_start)::integer start_absolute_day,
    case when d.status='active' then greatest(d.event_end,m.last_day) else m.last_day end::integer end_absolute_day,
    d.city,d.country_code,d.continent,d.latitude,d.longitude
  from (select b.id,b.status,b.competition_id as id_competition,b.season_number,b.category_code,b.main_start,b.qual_start,b.event_start,b.event_end,b.city,b.country_code,b.continent,b.latitude,b.longitude,b.active_count,b.entry_rank,b.published from doubles_base b) d
  left join lateral (
    select min((d.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer first_day,
           max((d.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1)::integer last_day
    from public.tournament_doubles_matches m
    where m.competition_id=d.id_competition and d.id in(m.team1_id,m.team2_id)
      and (m.status in ('completed','in_progress') or (d.status='active' and m.status='scheduled'))
  ) m on true
  where d.status='active' or m.first_day is not null
), combined_tournaments as (
  select u.commitment_type,u.reference_id,min(u.start_absolute_day)::integer start_absolute_day,max(u.end_absolute_day)::integer end_absolute_day,
         u.city,u.country_code,u.continent,u.latitude,u.longitude
  from (select * from tournaments union all select * from doubles_stays) u
  where u.start_absolute_day is not null and u.end_absolute_day is not null
  group by u.commitment_type,u.reference_id,u.city,u.country_code,u.continent,u.latitude,u.longitude
), national as (
  select distinct on(c.source_id)
    'national_team'::text,
    c.source_id::text,
    c.starts_absolute_day,
    c.ends_absolute_day,
    f.host_city,
    f.host_country_code,
    public.country_continent_v1(f.host_country_code),
    f.host_latitude,
    f.host_longitude
  from public.player_calendar_commitments c
  join public.national_team_fixtures f
    on f.window_id=c.source_id
   and exists(
     select 1
     from public.national_team_callups nc
     where nc.fixture_id=f.id
       and nc.player_id=p_player_id
       and nc.status='accepted'
   )
  where c.player_id=p_player_id
    and c.source_type='national_team'
    and c.status in ('committed','completed')
  order by c.source_id,f.tie_start_absolute_day
)
select * from camps
union all
select * from combined_tournaments
union all
select * from national;
$function$
;

CREATE FUNCTION ace_doubles_review_private.priority_after_settlement_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO public,pg_temp AS $$
DECLARE f record; v_ok boolean:=false;
BEGIN
 IF NOT NEW.settled OR NEW.settled_game_second IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND OLD.settled THEN RETURN NEW; END IF;
 SELECT * INTO f FROM ace_doubles_review_private.priority_fixtures_v1 WHERE id=NEW.match_id AND doubles;
 IF f.id IS NULL OR f.round_number<>ceil(log(2::numeric,f.bracket_size::numeric))::int THEN RETURN NEW; END IF;
 IF EXISTS(SELECT 1 FROM public.get_competition_window_v1(f.competition_id) w WHERE NEW.settled_game_second/86400<w.end_absolute_day-1) THEN RETURN NEW; END IF;
 BEGIN
 v_ok:=ace_doubles_review_private.final_priority_v1(f.id,f.abs_day::bigint*1440+coalesce(f.scheduled_start_minute,600),NEW.settled_game_second/60);
 EXCEPTION WHEN OTHERS THEN v_ok:=false;
 END;
 IF NOT v_ok THEN
   PERFORM public.raise_system_incident_v1('process:tennis-match-scheduling','high','Final priority travel unresolved',
   'A settled doubles final requires review of the next tournament itinerary.',
   'business:final-priority:'||f.id::text,jsonb_build_object('match_id',f.id,'competition_id',f.competition_id));
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.priority_after_settlement_v1() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER priority_after_settlement_v1 AFTER INSERT OR UPDATE OF settled ON ace_doubles_review_private.archives
FOR EACH ROW EXECUTE FUNCTION ace_doubles_review_private.priority_after_settlement_v1();

CREATE OR REPLACE FUNCTION public.ensure_safe_singles_start_v1(p_match_id uuid, p_game_second bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 target record;
 rule public.tournament_match_scheduling_rules%rowtype;
 v_phase_first_week integer;
 v_phase_last_week integer;
 v_phase_first_day integer;
 v_phase_last_day integer;
 v_original_day integer;
 v_original_abs bigint;
 v_day integer;
 v_first_candidate integer;
 v_start integer;
 v_abs bigint;
 v_game_abs_min bigint:=greatest(0,p_game_second/60);
 v_clock_speed numeric:=1;
 v_court integer;
 v_court_offset integer;
 v_max_courts integer;
 v_pref_court integer;
 v_duration integer;
 v_blocked boolean;
 v_conflict_count integer:=0;
 v_moved_count integer:=0;
BEGIN
 SELECT m.*,ed.season_number,ts.category_code
 INTO target
 FROM public.tournament_matches m
 JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE m.id=p_match_id
 FOR UPDATE OF m;

 IF target.id IS NULL OR target.status<>'scheduled'
    OR target.player1_id IS NULL OR target.player2_id IS NULL THEN
   RETURN jsonb_build_object('status','not_eligible');
 END IF;

 IF ace_doubles_review_private.priority_pending_final_v1(p_match_id) THEN
   RETURN jsonb_build_object('status','blocked','reason','unfinished_prior_final');
 END IF;
 IF ace_doubles_review_private.singles_conflict_v1(p_match_id,p_game_second) THEN
   RETURN jsonb_build_object('status','blocked','reason','active_or_recovering_doubles');
 END IF;

 IF ace_runtime_private.conflict(p_match_id) THEN
   RETURN jsonb_build_object('status','blocked','reason','active_ace_conflict');
 END IF;

 SELECT r.* INTO rule FROM public.tournament_match_scheduling_rules r
 WHERE r.category_code=target.category_code;
 SELECT coalesce(speed_multiplier,1) INTO v_clock_speed FROM public.game_clock WHERE id=1;
 v_clock_speed:=greatest(0.001,coalesce(v_clock_speed,1));
 v_max_courts:=greatest(1,coalesce(rule.court_count,1));
 v_pref_court:=greatest(1,least(v_max_courts,coalesce(target.court_number,1)));

 SELECT min(sl.season_week),max(sl.season_week)
 INTO v_phase_first_week,v_phase_last_week
 FROM public.tournament_world_competitions wc
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
 JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
 WHERE wc.id=target.competition_id AND sl.phase=target.draw_type;

 v_phase_first_week:=coalesce(v_phase_first_week,target.scheduled_season_week);
 v_phase_last_week:=coalesce(v_phase_last_week,target.scheduled_season_week);
 v_phase_first_day:=(target.season_number-1)*366+2+(v_phase_first_week-1)*7;
 v_phase_last_day:=(target.season_number-1)*366+2+(v_phase_last_week-1)*7+6;
 v_original_day:=(target.season_number-1)*366+2+(target.scheduled_season_week-1)*7+(target.scheduled_day-1);
 v_original_abs:=v_original_day::bigint*1440+coalesce(target.scheduled_start_minute,600);

 SELECT coalesce(public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points),
                 target.estimated_duration_minutes,150) INTO v_duration
 FROM public.tournament_match_simulations sim WHERE sim.match_id=target.id;
 v_duration:=coalesce(v_duration,target.estimated_duration_minutes,150);

 -- Keep the scheduled match in its qualification/main phase; existing historic
 -- results and live matches are never touched.
 FOR v_day IN greatest(v_original_day,v_phase_first_day)..v_phase_last_day LOOP
   v_first_candidate:=case when v_day=v_original_day then
                          greatest(600,coalesce(target.scheduled_start_minute,600))
                          else 600 end;

   FOR v_start IN SELECT generate_series(v_first_candidate,1290,30) LOOP
      v_abs:=v_day::bigint*1440+v_start;
      IF v_abs<>v_original_abs AND v_abs<=v_game_abs_min+10 THEN CONTINUE; END IF;

      FOR v_court_offset IN 0..v_max_courts-1 LOOP
        v_court:=((v_pref_court-1+v_court_offset)%v_max_courts)+1;
        SELECT EXISTS (
          SELECT 1
          FROM public.tournament_matches x
          JOIN public.tournament_world_competitions wc2 ON wc2.id=x.competition_id
          JOIN public.tournament_editions ed2 ON ed2.id=wc2.tournament_edition_id
          LEFT JOIN public.tournament_match_simulations sx ON sx.match_id=x.id
          CROSS JOIN LATERAL (
             SELECT ((ed2.season_number-1)*366+2+(x.scheduled_season_week-1)*7+(x.scheduled_day-1))::bigint AS day_abs
          ) day_pos
          CROSS JOIN LATERAL (
             SELECT day_pos.day_abs*1440+coalesce(x.scheduled_start_minute,600) AS start_abs,
               coalesce(x.actual_duration_minutes,
                        CASE WHEN sx.match_id IS NOT NULL
                          THEN public.simulated_tennis_duration_minutes_v1(sx.total_games,sx.total_points) END,
                        x.estimated_duration_minutes,150)::integer AS minutes_long
          ) occupancy
          CROSS JOIN LATERAL (
             SELECT greatest(occupancy.start_abs+occupancy.minutes_long,
               CASE WHEN x.status='in_progress' AND sx.live_ends_at>now()
                 THEN v_game_abs_min+ceil(extract(epoch from(sx.live_ends_at-now()))*v_clock_speed/60)::bigint
                 ELSE occupancy.start_abs END) AS projected_end_abs
          ) occupied_until
          WHERE x.id<>target.id AND x.status IN ('scheduled','in_progress','completed')
            AND x.scheduled_start_minute IS NOT NULL
            AND x.player1_id IS NOT NULL AND x.player2_id IS NOT NULL
            AND occupancy.start_abs<=v_abs
            AND (occupancy.start_abs<v_abs OR x.status IN ('in_progress','completed') OR x.id<target.id)
            AND (
              (x.competition_id=target.competition_id
               AND x.court_number=v_court
               AND v_abs<occupied_until.projected_end_abs+15)
              OR
              (
               ((x.player1_id IS NOT NULL AND x.player1_id IN (target.player1_id,target.player2_id))
                 OR (x.player2_id IS NOT NULL AND x.player2_id IN (target.player1_id,target.player2_id)))
               AND
               ( (x.competition_id<>target.competition_id AND day_pos.day_abs=v_day)
                 OR v_abs<occupied_until.projected_end_abs+60
               )
              )
            )
        ) INTO v_blocked;

        IF NOT v_blocked THEN
          IF v_abs=v_original_abs AND v_court=v_pref_court THEN
            RETURN jsonb_build_object('status','ready','duration_minutes',v_duration);
          END IF;
          UPDATE public.tournament_matches
          SET scheduled_season_week=(1+((v_day-((target.season_number-1)*366+2))/7))::integer,
              scheduled_day=(((v_day-((target.season_number-1)*366+2))%7)+1)::smallint,
              scheduled_start_minute=v_start::smallint,
              court_number=v_court::smallint,
              updated_at=now()
          WHERE id=target.id AND status='scheduled';
          RETURN jsonb_build_object('status','rescheduled','old_day',v_original_day,
                 'new_day',v_day,'old_minute',target.scheduled_start_minute,
                 'new_minute',v_start,'court',v_court,'duration_minutes',v_duration);
        END IF;
        v_conflict_count:=v_conflict_count+1;
      END LOOP;
   END LOOP;
 END LOOP;

 -- Fail closed. Do not start an impossible or overlapping match.
 PERFORM public.raise_system_incident_v1(
   'process:tennis-match-scheduling','high',
   'No safe match slot before tournament phase ends',
   format('Match %s cannot be fitted in the configured phase without player/court conflict.',target.id),
   'business:tennis-match-slot:'||target.id::text,
   jsonb_build_object('competition_id',target.competition_id,'match_id',target.id,
      'phase',target.draw_type,'original_week',target.scheduled_season_week,
      'phase_first_week',v_phase_first_week,'phase_last_week',v_phase_last_week,
      'conflicts_examined',v_conflict_count)
 );
 RETURN jsonb_build_object('status','blocked','reason','no_safe_slot_in_phase');
END;
$function$
;
CREATE OR REPLACE FUNCTION public.prepare_tournament_match_simulation_v1(p_match_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO public,pg_temp AS $$
DECLARE v_travel jsonb;
BEGIN
 IF NOT public.tournament_match_feeders_ready_v1(p_match_id) THEN RETURN jsonb_build_object('status','awaiting_feeders','match_id',p_match_id); END IF;
 IF ace_doubles_review_private.priority_pending_final_v1(p_match_id) THEN RETURN jsonb_build_object('status','blocked','reason','unfinished_prior_final'); END IF;
 v_travel:=public.resolve_tournament_travel_no_show_v1(p_match_id);
 IF v_travel->>'status'='walkover' THEN RETURN v_travel; END IF;
 RETURN public.prepare_tournament_match_simulation_core_v1(p_match_id);
END;
$$;
