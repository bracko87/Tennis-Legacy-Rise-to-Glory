-- Read-only preflight; run immediately before any separately approved recovery.
WITH finalists AS (
 SELECT m.id,m.competition_id,m.status,m.schedule_reason,m.scheduled_start_minute,
 wc.status AS competition_status,e.season_number,ds.minimum_recovery_minutes recovery,
 ds.estimated_match_duration_minutes duration,sr.court_count,
 sr.regular_slot_minutes||sr.late_slot_minutes slots,
 a.status AS team_a,b.status AS team_b,
 ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id] players
 FROM public.tournament_doubles_matches m
 JOIN public.tournament_doubles_teams a ON a.id=m.team1_id
 JOIN public.tournament_doubles_teams b ON b.id=m.team2_id
 JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
 JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=e.tournament_series_id
 JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id
 JOIN public.tournament_match_scheduling_rules sr ON sr.category_code=ts.category_code
 WHERE m.id IN ('96d9fc23-0c29-4f1b-9203-c40af78a56c6','c64b4cc6-7c4c-4494-9a30-d02fab95a253')
)
SELECT f.id,f.status,f.schedule_reason,f.competition_status,f.team_a,f.team_b,f.duration,f.recovery,slot,
 58*1440+slot>public.current_game_second_v1()/60+10 AS future,
 (SELECT count(*) FROM unnest(players) p JOIN public.players pl ON pl.id=p WHERE pl.player_type='ai') AS ai_players,
 (SELECT count(*) FROM unnest(players) p WHERE public.player_tournament_blocked_by_health_v1(p,58)) AS health_blocked,
 (SELECT count(*) FROM unnest(players) p WHERE public.player_match_count_on_game_day_v1(p,season_number,9,1,f.id)>=2 OR public.player_match_slot_conflict_v1(p,competition_id,season_number,9,1,slot,duration,recovery,f.id)) AS player_conflicts,
 (SELECT count(*) FROM public.tournament_matches s WHERE s.competition_id=f.competition_id AND s.scheduled_season_week=9 AND s.scheduled_day=1 AND s.status NOT IN ('cancelled','bye')) AS singles_court_entries,
 (SELECT count(*) FROM public.tournament_doubles_matches d WHERE d.competition_id=f.competition_id AND d.scheduled_season_week=9 AND d.scheduled_day=1 AND d.status NOT IN ('cancelled','bye')) AS doubles_court_entries,
 EXISTS(SELECT 1 FROM ace_doubles_review_private.jobs j WHERE j.match_id=f.id) AS job_exists,
 (SELECT count(*) FROM public.player_travel_legs t WHERE t.player_id=ANY(players) AND t.arrival_absolute_day>=58) AS tracked_travel
FROM finalists f CROSS JOIN LATERAL unnest(slots) slot ORDER BY f.id,slot;
