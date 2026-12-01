CREATE FUNCTION ace_runtime_private.resolve_snapshot(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,ace_runtime_private,pg_temp AS $$
DECLARE m record; p uuid; day_abs integer; w jsonb; b jsonb; support jsonb; injury jsonb; hand text; ps jsonb:='[]'; snap jsonb;
BEGIN
 SELECT tm.*,wc.world,wc.status AS competition_status,ts.surface,ts.category_code INTO m
 FROM public.tournament_matches tm JOIN public.tournament_world_competitions wc ON wc.id=tm.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE tm.id=p_match_id;
 IF NOT FOUND OR m.status<>'scheduled' OR m.competition_status IN ('completed','canceled') OR m.player1_id IS NULL OR m.player2_id IS NULL OR m.player1_id=m.player2_id OR public.is_national_team_engine_competition_v1(m.competition_id) OR NOT public.tournament_match_feeders_ready_v1(p_match_id) THEN RAISE EXCEPTION 'Shadow match not eligible'; END IF;
 day_abs:=public.tournament_match_absolute_day_v2(p_match_id);
 IF day_abs IS NULL THEN RAISE EXCEPTION 'Match calendar unavailable'; END IF;
 w:=public.calculate_tournament_match_weather_v1(p_match_id);
 FOREACH p IN ARRAY ARRAY[m.player1_id,m.player2_id] LOOP
  IF public.player_tournament_blocked_by_health_v1(p,day_abs) THEN RAISE EXCEPTION 'Medical walkover: excluded from shadow scoring'; END IF;
  SELECT playing_hand INTO STRICT hand FROM public.players WHERE id=p;
  b:=public.get_match_engine_profile_v1(p,m.surface);
  support:=public.get_match_engine_profile_for_match_v2(p,m.surface,p_match_id);
  injury:=public.get_player_active_injury_effects_v1(p,day_abs);
  IF injury->>'can_compete' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Medical clearance unavailable'; END IF;
  -- Deliberately discard the already-adjusted Legacy ratings and all user IDs.
  ps:=ps||jsonb_build_array(jsonb_build_object('player_id',p,'base',b,'support',jsonb_build_object('player_id',support->'player_id','equipment_support',support->'equipment_support','equipment_missing',support->'equipment_missing','staff_support',support->'staff_support'),'injury',injury,'hand',hand,'tactics',public.get_effective_match_tactic_internal_v2(p,p_match_id)));
 END LOOP;
 snap:=jsonb_build_object('schema','ace-production-input-v1','match_id',p_match_id,'world',m.world,'surface',m.surface,'category',m.category_code,'seed',('x'||substr(md5(p_match_id::text||':ace-live-v1'),1,8))::bit(32)::bigint,'weather',w,'players',ps);
 RETURN snap;
END;$$;
REVOKE ALL ON FUNCTION ace_runtime_private.resolve_snapshot(uuid) FROM PUBLIC,anon,authenticated,service_role;
