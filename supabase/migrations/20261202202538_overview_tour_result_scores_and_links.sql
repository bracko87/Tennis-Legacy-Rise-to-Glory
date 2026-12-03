CREATE OR REPLACE FUNCTION public.get_overview_dashboard_v2()
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  v_base jsonb;
  v_news jsonb;
  v_game_news jsonb;
BEGIN
  v_base := public.get_overview_dashboard_v1();
  SELECT coalesce(jsonb_agg(item || jsonb_build_object('payload', coalesce(n.payload, '{}'::jsonb)) ORDER BY ord), '[]'::jsonb)
    INTO v_news
  FROM jsonb_array_elements(coalesce(v_base->'career_news','[]'::jsonb)) WITH ORDINALITY AS x(item,ord)
  LEFT JOIN public.user_notifications n ON n.id = (item->>'id')::uuid AND n.user_id = auth.uid();

  SELECT coalesce(jsonb_agg(item || jsonb_build_object(
    'competition_id', m.competition_id,
    'sets', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'set_number', ms.set_number,
      'winner_games', CASE WHEN m.winner_id = m.player1_id THEN ms.player1_games ELSE ms.player2_games END,
      'loser_games', CASE WHEN m.winner_id = m.player1_id THEN ms.player2_games ELSE ms.player1_games END
    ) ORDER BY ms.set_number)
    FROM public.tournament_match_sets ms WHERE ms.match_id = m.id AND ms.status = 'completed'), '[]'::jsonb)
  ) ORDER BY ord), '[]'::jsonb)
    INTO v_game_news
  FROM jsonb_array_elements(coalesce(v_base->'game_news','[]'::jsonb)) WITH ORDINALITY AS x(item,ord)
  LEFT JOIN public.tournament_matches m ON m.id = (item->>'match_id')::uuid
    AND m.status = 'completed' AND m.winner_id = (item->>'winner_id')::uuid
  WHERE ord <= 5;

  v_base := jsonb_set(v_base, '{career_news}', v_news, true);
  RETURN jsonb_set(v_base, '{game_news}', v_game_news, true);
END;
$function$;
