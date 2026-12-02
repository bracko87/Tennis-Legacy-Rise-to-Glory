-- Read-only draw presentation. Preserve the existing draw RPC and the match engine.
-- The private qualifier-slot table is never exposed directly.
CREATE OR REPLACE FUNCTION public.get_tournament_draw_display_v1(p_competition_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.' USING ERRCODE = '42501';
  END IF;
  RETURN (
    WITH publication AS (
      SELECT p.qualifying_seed_count FROM public.tournament_draw_publications p
      WHERE p.competition_id = p_competition_id
    ), slots AS (
      SELECT q.bracket_slot, q.resolved, q.filled_player_id
      FROM public.tournament_qualifier_slots q
      WHERE q.competition_id = p_competition_id
        AND EXISTS (SELECT 1 FROM publication)
    ), draw AS (
      SELECT * FROM public.get_tournament_draw_v1(p_competition_id)
    ), qualifying_entrants AS (
      SELECT DISTINCT v.player_id
      FROM draw d CROSS JOIN LATERAL (VALUES (d.player1_id), (d.player2_id)) v(player_id)
      WHERE d.draw_type = 'qualification' AND d.round_number = 1 AND v.player_id IS NOT NULL
    ), historical_seeds AS (
      -- Promotion clears the current seed, but the original publication ranking
      -- and first-round qualifying participants reconstruct the original order.
      SELECT q.player_id,
        row_number() OVER (ORDER BY e.ranking_position_snapshot NULLS LAST, q.player_id) AS seed
      FROM qualifying_entrants q
      LEFT JOIN public.tournament_entries e
        ON e.competition_id = p_competition_id AND e.player_id = q.player_id
    ), enriched AS (
      SELECT d.draw_type, d.round_number, d.match_number,
        to_jsonb(d) || jsonb_build_object(
          'player1_pending_qualifier', d.draw_type = 'main_draw' AND d.round_number = 1
            AND d.player1_id IS NULL AND EXISTS (SELECT 1 FROM slots s WHERE s.bracket_slot = d.match_number * 2 - 1 AND NOT s.resolved),
          'player2_pending_qualifier', d.draw_type = 'main_draw' AND d.round_number = 1
            AND d.player2_id IS NULL AND EXISTS (SELECT 1 FROM slots s WHERE s.bracket_slot = d.match_number * 2 AND NOT s.resolved),
          'player1_qualifier', d.draw_type = 'main_draw' AND EXISTS (SELECT 1 FROM slots s WHERE s.resolved AND s.filled_player_id = d.player1_id),
          'player2_qualifier', d.draw_type = 'main_draw' AND EXISTS (SELECT 1 FROM slots s WHERE s.resolved AND s.filled_player_id = d.player2_id),
          'player1_seed', CASE WHEN d.draw_type = 'qualification' AND d.player1_seed IS NULL
            AND EXISTS (SELECT 1 FROM slots s WHERE s.resolved AND s.filled_player_id = d.player1_id)
            THEN (SELECT h.seed FROM historical_seeds h CROSS JOIN publication p WHERE h.player_id = d.player1_id AND h.seed <= p.qualifying_seed_count)
            ELSE d.player1_seed END,
          'player2_seed', CASE WHEN d.draw_type = 'qualification' AND d.player2_seed IS NULL
            AND EXISTS (SELECT 1 FROM slots s WHERE s.resolved AND s.filled_player_id = d.player2_id)
            THEN (SELECT h.seed FROM historical_seeds h CROSS JOIN publication p WHERE h.player_id = d.player2_id AND h.seed <= p.qualifying_seed_count)
            ELSE d.player2_seed END
        ) AS row_data
      FROM draw d
    )
    SELECT coalesce(jsonb_agg(row_data ORDER BY draw_type, round_number, match_number), '[]'::jsonb) FROM enriched
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_tournament_draw_display_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_tournament_draw_display_v1(uuid) TO authenticated;
