-- Unified tour schedule for the authenticated player's overview; preserves v2 news and scores.
CREATE OR REPLACE FUNCTION public.get_overview_dashboard_v2()
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  v_base jsonb;
  v_news jsonb;
  v_game_news jsonb;
  v_player uuid;
  v_today integer;
  v_tournament jsonb;
  v_match jsonb;
  v_doubles_match jsonb;
  v_doubles_second bigint;
BEGIN
  v_base := public.get_overview_dashboard_v1();
  -- v1's original tournament selection considers singles entries only.
  -- Resolve the current user's accepted tour commitments across both disciplines.
  SELECT p.id INTO v_player FROM public.players p
    WHERE p.owner_user_id=auth.uid() AND p.player_type='human'
    ORDER BY p.created_at DESC LIMIT 1;
  IF v_player IS NULL THEN RAISE EXCEPTION 'Player not found.'; END IF;
  v_today := floor(public.current_game_second_v1()/86400::numeric)::integer;

  WITH entries AS (
    SELECT e.competition_id,true AS singles,false AS doubles,e.entry_status,e.draw_type
    FROM public.tournament_entries e
    WHERE e.player_id=v_player AND e.entry_status IN ('active','accepted')
    UNION ALL
    SELECT t.competition_id,false,true,'active'::text,'doubles'::text
    FROM public.tournament_doubles_teams t
    WHERE v_player IN (t.player1_id,t.player2_id) AND t.status='active'
  ), grouped AS (
    SELECT e.competition_id,bool_or(e.singles) singles,bool_or(e.doubles) doubles,
      coalesce(max(e.entry_status) filter(where e.singles),'active') entry_status,
      coalesce(max(e.draw_type) filter(where e.singles),'doubles') draw_type
    FROM entries e GROUP BY e.competition_id
  ), candidates AS (
    SELECT g.*,ts.name,ts.city,ts.country_code,ts.category_code,ts.surface,ed.season_number,
      greatest(v_today,coalesce(stay.start_absolute_day,cw.start_absolute_day)) AS next_day,
      coalesce(stay.end_absolute_day,cw.end_absolute_day) AS end_day
    FROM grouped g
    JOIN public.tournament_world_competitions wc ON wc.id=g.competition_id
    JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
    JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
    CROSS JOIN LATERAL public.get_competition_window_v1(wc.id) cw
    LEFT JOIN public.player_commitment_locations_v1(v_player) stay
      ON stay.commitment_type='tournament' AND stay.reference_id=wc.id::text
    WHERE wc.status<>'canceled' AND ed.status<>'canceled'
      AND NOT public.is_national_team_engine_competition_v1(wc.id)
  )
  SELECT jsonb_build_object('competition_id',c.competition_id,'tournament_name',c.name,
    'city',c.city,'country_code',c.country_code,'category_code',c.category_code,'surface',c.surface,
    'season_week',gd.season_week,'entry_status',c.entry_status,'draw_type',c.draw_type,
    'discipline',CASE WHEN c.singles AND c.doubles THEN 'both' WHEN c.doubles THEN 'doubles' ELSE 'singles' END)
  INTO v_tournament
  FROM candidates c
  CROSS JOIN LATERAL public.absolute_game_day_v1(c.next_day) gd
  WHERE c.end_day>=v_today
  ORDER BY c.next_day,c.competition_id LIMIT 1;

  -- Include the current doubles fixture even while in progress. The old
  -- next-match RPC already knows about scheduled doubles, but not live doubles.
  SELECT jsonb_build_object('discipline','doubles','match_id',m.id,'competition_id',m.competition_id,
    'tournament_name',s.name,'city',s.city,'country_code',s.country_code,'round_label',m.round_label,
    'season_week',m.scheduled_season_week,'day',m.scheduled_day,'scheduled_start_minute',m.scheduled_start_minute,
    'court_number',m.court_number,'status',m.status,
    'partner_id',p.id,'partner_name',concat_ws(' ',p.first_name,p.last_name),
    'opponent_team_id',op.id,
    'opponent_team_name',CASE WHEN op.id IS NOT NULL THEN concat_ws(' / ',
       concat_ws(' ',p1.first_name,p1.last_name),concat_ws(' ',p2.first_name,p2.last_name)) END),
    public.doubles_match_game_second_v1(m.id)
    INTO v_doubles_match,v_doubles_second
  FROM public.tournament_doubles_teams my
  JOIN public.tournament_doubles_matches m ON m.competition_id=my.competition_id AND my.id IN(m.team1_id,m.team2_id)
  JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
  JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
  JOIN public.tournament_series s ON s.id=ed.tournament_series_id
  JOIN public.players p ON p.id=CASE WHEN my.player1_id=v_player THEN my.player2_id ELSE my.player1_id END
  LEFT JOIN public.tournament_doubles_teams op ON op.id=CASE WHEN my.id=m.team1_id THEN m.team2_id ELSE m.team1_id END
  LEFT JOIN public.players p1 ON p1.id=op.player1_id
  LEFT JOIN public.players p2 ON p2.id=op.player2_id
  WHERE v_player IN(my.player1_id,my.player2_id) AND my.status='active'
    AND m.status IN ('scheduled','in_progress') AND m.scheduled_start_minute IS NOT NULL
    AND wc.status<>'canceled' AND ed.status<>'canceled'
    AND NOT public.is_national_team_engine_competition_v1(m.competition_id)
  ORDER BY CASE WHEN m.status='in_progress' THEN 0 ELSE 1 END,
    public.doubles_match_game_second_v1(m.id),m.id LIMIT 1;

  v_match:=v_base->'next_match';
  IF v_match->>'discipline'='doubles' THEN
    v_match:=v_doubles_match;
  ELSIF v_doubles_match IS NOT NULL AND (
    v_match->>'match_id' IS NULL OR (
      v_match->>'status'<>'in_progress' AND (
        v_doubles_match->>'status'='in_progress'
        OR v_doubles_second<public.tournament_match_game_second_v1((v_match->>'match_id')::uuid)
      )
    )
  ) THEN v_match:=v_doubles_match;
  END IF;
  v_base:=jsonb_set(v_base,'{next_tournament}',coalesce(v_tournament,'null'::jsonb),true);
  v_base:=jsonb_set(v_base,'{next_match}',coalesce(v_match,'null'::jsonb),true);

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
