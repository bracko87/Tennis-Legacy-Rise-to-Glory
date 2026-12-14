-- Additive overview RPC: preserve the entire existing dashboard and replace only latest_result.
-- Install as a new Supabase migration before deploying the matching frontend.
CREATE OR REPLACE FUNCTION public.get_overview_dashboard_v3()
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
  v_base jsonb;
  v_player uuid;
  v_candidate record;
  v_latest jsonb;
  v_scores jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  v_base := public.get_overview_dashboard_v2();
  SELECT p.id INTO v_player FROM public.players p
    WHERE p.owner_user_id=auth.uid() AND p.player_type='human'
    ORDER BY p.created_at DESC LIMIT 1;
  IF v_player IS NULL THEN RAISE EXCEPTION 'Player not found.'; END IF;

  -- Include historical/eliminated doubles teams, not just active entries.
  -- Actual completion time is comparable across disciplines; scheduled time breaks ties.
  SELECT c.* INTO v_candidate FROM (
    SELECT 'singles'::text AS discipline,m.id,m.competition_id,m.completed_at,
      public.tournament_match_game_second_v1(m.id) AS game_second
    FROM public.tournament_matches m
    WHERE v_player IN (m.player1_id,m.player2_id) AND m.status='completed'
      AND m.winner_id IN (m.player1_id,m.player2_id)
      AND m.player1_id IS NOT NULL AND m.player2_id IS NOT NULL
      AND coalesce(m.completion_reason,'') NOT ILIKE '%walkover%'
    UNION ALL
    SELECT 'doubles'::text,m.id,m.competition_id,m.completed_at,
      public.doubles_match_game_second_v1(m.id)
    FROM public.tournament_doubles_matches m
    JOIN public.tournament_doubles_teams my ON my.competition_id=m.competition_id
      AND my.id IN (m.team1_id,m.team2_id)
    WHERE v_player IN (my.player1_id,my.player2_id) AND m.status='completed'
      AND m.winner_team_id IN (m.team1_id,m.team2_id)
      AND m.team1_id IS NOT NULL AND m.team2_id IS NOT NULL
      AND coalesce(m.completion_reason,'') NOT ILIKE '%walkover%'
  ) c
  ORDER BY c.completed_at DESC NULLS LAST,c.game_second DESC NULLS LAST,c.id DESC LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_set(v_base,'{latest_result}','null'::jsonb,true);
  END IF;

  IF v_candidate.discipline='singles' THEN
    SELECT jsonb_build_object(
      'discipline','singles','match_id',m.id,'competition_id',m.competition_id,
      'tournament_name',s.name,'city',s.city,'country_code',s.country_code,'round_label',m.round_label,
      'won',m.winner_id=v_player,'player_side',CASE WHEN m.player1_id=v_player THEN 1 ELSE 2 END,
      'opponent_id',op.id,'opponent_first_name',op.first_name,'opponent_last_name',op.last_name,
      'opponent_country_code',op.country_code,
      'sets',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'set_number',ms.set_number,'player1_games',ms.player1_games,'player2_games',ms.player2_games,
        'player1_tiebreak_points',ms.player1_tiebreak_points,'player2_tiebreak_points',ms.player2_tiebreak_points
      ) ORDER BY ms.set_number) FROM public.tournament_match_sets ms
        WHERE ms.match_id=m.id AND ms.status='completed'),'[]'::jsonb))
    INTO v_latest
    FROM public.tournament_matches m
    JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
    JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
    JOIN public.tournament_series s ON s.id=ed.tournament_series_id
    LEFT JOIN public.players op ON op.id=CASE WHEN m.player1_id=v_player THEN m.player2_id ELSE m.player1_id END
    WHERE m.id=v_candidate.id;
  ELSE
    -- Reuse the authorized, verified doubles archive score source. Never invent legacy scores.
    v_scores := public.get_completed_doubles_scores_v1(v_candidate.competition_id)->(v_candidate.id::text);
    SELECT jsonb_build_object(
      'discipline','doubles','match_id',m.id,'competition_id',m.competition_id,
      'tournament_name',s.name,'city',s.city,'country_code',s.country_code,'round_label',m.round_label,
      'won',m.winner_team_id=my.id,'player_side',CASE WHEN m.team1_id=my.id THEN 1 ELSE 2 END,
      -- Legacy simulations saved total sets played and the winner, but not individual set scores.
      'match_score',CASE WHEN m.sets_played IN(2,3) THEN
        CASE WHEN m.winner_team_id=my.id THEN '2:'||(m.sets_played-2)::text ELSE (m.sets_played-2)::text||':2' END
      END,
      'partner_name',concat_ws(' ',partner.first_name,partner.last_name),
      'opponent_players',jsonb_build_array(
        jsonb_build_object('id',p1.id,'name',concat_ws(' ',p1.first_name,p1.last_name),'country_code',p1.country_code),
        jsonb_build_object('id',p2.id,'name',concat_ws(' ',p2.first_name,p2.last_name),'country_code',p2.country_code)),
      'sets',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'set_number',ord,'player1_games',item->'score'->0,'player2_games',item->'score'->1,
        'player1_tiebreak_points',item->'tiebreak'->0,'player2_tiebreak_points',item->'tiebreak'->1,
        'match_tiebreak',item->>'type'='matchTiebreak'
      ) ORDER BY ord) FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v_scores)='array'
        THEN v_scores ELSE '[]'::jsonb END) WITH ORDINALITY AS x(item,ord)),'[]'::jsonb))
    INTO v_latest
    FROM public.tournament_doubles_matches m
    JOIN public.tournament_doubles_teams my ON my.competition_id=m.competition_id AND my.id IN(m.team1_id,m.team2_id)
      AND v_player IN(my.player1_id,my.player2_id)
    JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
    JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
    JOIN public.tournament_series s ON s.id=ed.tournament_series_id
    LEFT JOIN public.players partner ON partner.id=CASE WHEN my.player1_id=v_player THEN my.player2_id ELSE my.player1_id END
    JOIN public.tournament_doubles_teams op ON op.id=CASE WHEN my.id=m.team1_id THEN m.team2_id ELSE m.team1_id END
    LEFT JOIN public.players p1 ON p1.id=op.player1_id
    LEFT JOIN public.players p2 ON p2.id=op.player2_id
    WHERE m.id=v_candidate.id;
  END IF;
  RETURN jsonb_set(v_base,'{latest_result}',coalesce(v_latest,'null'::jsonb),true);
END;
$function$;
REVOKE ALL ON FUNCTION public.get_overview_dashboard_v3() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_overview_dashboard_v3() TO authenticated;
