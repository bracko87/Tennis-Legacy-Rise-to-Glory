-- Isolated attachment only. Apply after original Ace runtime installed disabled.
-- Pinned source blob 6da3449dca26ae5233e3f61b84380a01f40d8c16; preserve all existing snapshot gates except replacing blanket national exclusion with nomination validation.
CREATE FUNCTION ace_runtime_private.national_singles_admission_guard_v1(p_match_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce((
 SELECT CASE
 WHEN m.schedule_reason IS DISTINCT FROM 'national_team'
   AND NOT EXISTS(SELECT 1 FROM public.national_team_engine_competitions c WHERE c.competition_id=m.competition_id)
   AND NOT EXISTS(SELECT 1 FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)
 THEN true
 ELSE m.status='scheduled' AND m.winner_id IS NULL
 AND m.player1_id IS NOT NULL AND m.player2_id IS NOT NULL AND m.player1_id<>m.player2_id
 AND (SELECT count(*) FROM public.national_team_fixture_match_slots s WHERE s.engine_match_id=m.id)=1
 AND EXISTS(
 SELECT 1 FROM public.national_team_fixture_match_slots s
 JOIN public.national_team_fixtures f ON f.id=s.fixture_id
 JOIN public.national_team_engine_competitions c ON c.fixture_id=f.id AND c.competition_id=m.competition_id
 JOIN public.national_team_lineups hl ON hl.fixture_id=f.id AND hl.association_id=f.home_association_id
 JOIN public.national_team_lineups al ON al.fixture_id=f.id AND al.association_id=f.away_association_id
 JOIN public.national_team_lineup_slots hs ON hs.lineup_id=hl.id AND hs.slot_code=CASE s.slot_order WHEN 1 THEN 'S1' WHEN 2 THEN 'S2' WHEN 4 THEN 'S3' WHEN 5 THEN 'S4' END AND hs.discipline='singles'
 JOIN public.national_team_lineup_slots az ON az.lineup_id=al.id AND az.slot_code=hs.slot_code AND az.discipline='singles'
 WHERE s.engine_match_id=m.id AND s.engine_doubles_match_id IS NULL
 AND s.discipline='singles' AND s.status='scheduled' AND s.winner_association_id IS NULL
 AND f.status IN ('ready','in_progress')
 AND hl.status IN ('locked','auto_locked') AND al.status IN ('locked','auto_locked')
 AND hl.revealed_at_game_second IS NOT NULL AND al.revealed_at_game_second IS NOT NULL
 AND s.home_player2_id IS NULL AND s.away_player2_id IS NULL
 AND s.home_player1_id=m.player1_id AND s.away_player1_id=m.player2_id
 AND hs.player_id=m.player1_id AND az.player_id=m.player2_id
 )
 END FROM public.tournament_matches m WHERE m.id=p_match_id
 ),false)
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.national_singles_admission_guard_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION ace_runtime_private.is_selected(p_match_id uuid) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM ace_runtime_private.live_selection s CROSS JOIN ace_runtime_private.live_control c JOIN public.tournament_matches m ON m.id=s.match_id WHERE s.match_id=p_match_id AND c.admission_enabled AND ace_runtime_private.national_singles_admission_guard_v1(p_match_id) AND m.scheduled_season_week<51
 AND EXISTS(SELECT 1 FROM public.get_game_clock_v1() clk WHERE mod(clk.game_total_seconds,31622400::bigint)<359::bigint*86400)
 AND NOT EXISTS(SELECT 1 FROM public.players p LEFT JOIN auth.users u ON u.id=p.owner_user_id WHERE p.id IN (m.player1_id,m.player2_id) AND p.player_type='human' AND u.is_anonymous IS DISTINCT FROM false))
$$;
CREATE OR REPLACE FUNCTION ace_runtime_private.resolve_snapshot(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,ace_runtime_private,pg_temp AS $$
DECLARE m record; p uuid; day_abs integer; w jsonb; b jsonb; support jsonb; injury jsonb; hand text; ps jsonb:='[]'; snap jsonb;
BEGIN
 SELECT tm.*,wc.world,wc.status AS competition_status,ts.surface,ts.category_code INTO m
 FROM public.tournament_matches tm JOIN public.tournament_world_competitions wc ON wc.id=tm.competition_id
 JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
 WHERE tm.id=p_match_id;
 IF NOT FOUND OR m.status<>'scheduled' OR m.competition_status IN ('completed','canceled') OR m.player1_id IS NULL OR m.player2_id IS NULL OR m.player1_id=m.player2_id OR NOT ace_runtime_private.national_singles_admission_guard_v1(p_match_id) OR NOT public.tournament_match_feeders_ready_v1(p_match_id) THEN RAISE EXCEPTION 'Shadow match not eligible'; END IF;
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
REVOKE ALL ON FUNCTION ace_runtime_private.is_selected(uuid),ace_runtime_private.resolve_snapshot(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- N03-K: preserve selected national routing while nomination guard holds.
CREATE OR REPLACE FUNCTION public.prepare_tournament_match_simulation_core_v1(p_match_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  sim jsonb; existing public.tournament_match_simulations%rowtype; r jsonb; w jsonb; m public.tournament_matches%rowtype;
  v_day integer; p1_block boolean; p2_block boolean; v_winner uuid; v_r1 integer; v_r2 integer;
  v_owner uuid; v_blocked uuid;
begin
  select * into existing from public.tournament_match_simulations where match_id=p_match_id;
  if existing.match_id is not null then return jsonb_build_object('status',existing.simulation_status,'match_id',p_match_id,'already_exists',true); end if;
  select * into m from public.tournament_matches where id=p_match_id for update;
  if m.id is null then raise exception 'Match not found.'; end if;
  if not public.tournament_match_feeders_ready_v1(p_match_id) then
    return jsonb_build_object('status','awaiting_feeders','match_id',p_match_id);
  end if;
  if m.status<>'scheduled' or m.player1_id is null or m.player2_id is null then raise exception 'Scheduled match with two players required.'; end if;
  -- Explicitly selected national matches must not fall through to Legacy merely
  -- because their nominations are incomplete or invalid.
  if exists(select 1 from ace_runtime_private.live_selection s cross join ace_runtime_private.live_control c where s.match_id=p_match_id and c.admission_enabled)
     and not ace_runtime_private.national_singles_admission_guard_v1(p_match_id) then
    return jsonb_build_object('status','ace_national_lineup_wait','match_id',p_match_id);
  end if;
  v_day:=public.tournament_match_absolute_day_v2(p_match_id);
  p1_block:=public.player_tournament_blocked_by_health_v1(m.player1_id,v_day);
  p2_block:=public.player_tournament_blocked_by_health_v1(m.player2_id,v_day);
  if p1_block or p2_block then
    if p1_block and not p2_block then v_winner:=m.player2_id;
    elsif p2_block and not p1_block then v_winner:=m.player1_id;
    else
      select coalesce(min(return_day),v_day+999) into v_r1 from (
        select tournament_return_absolute_day as return_day from public.player_injuries where player_id=m.player1_id and status in('active','recovering') and v_day<tournament_return_absolute_day
        union all select tournament_return_absolute_day from public.player_illnesses where player_id=m.player1_id and status in('active','recovering') and v_day<tournament_return_absolute_day
      ) q;
      select coalesce(min(return_day),v_day+999) into v_r2 from (
        select tournament_return_absolute_day as return_day from public.player_injuries where player_id=m.player2_id and status in('active','recovering') and v_day<tournament_return_absolute_day
        union all select tournament_return_absolute_day from public.player_illnesses where player_id=m.player2_id and status in('active','recovering') and v_day<tournament_return_absolute_day
      ) q;
      v_winner:=case when v_r1<=v_r2 then m.player1_id else m.player2_id end;
    end if;
    update public.tournament_matches set status='completed',winner_id=v_winner,started_at=coalesce(started_at,now()),completed_at=now(),actual_duration_minutes=null,completion_reason='health_walkover',updated_at=now() where id=p_match_id;
    for v_blocked in select x.pid from (values (m.player1_id,p1_block),(m.player2_id,p2_block)) x(pid,blocked) where x.blocked loop
      select owner_user_id into v_owner from public.players where id=v_blocked;
      if v_owner is not null then
        perform public.emit_notification_v1(v_owner,v_blocked,'player.health.medical_walkover','Medical walkover',
          'You were medically unavailable for this match, so the opponent advanced by walkover.',
          '/game/injuries',jsonb_build_object('match_id',p_match_id,'completion_reason','health_walkover','match_absolute_day',v_day),
          'health-walkover:'||p_match_id::text||':'||v_blocked::text);
      end if;
    end loop;
    return jsonb_build_object('status','walkover','reason','health_unavailable','match_id',p_match_id,'winner_id',v_winner,'player1_blocked',p1_block,'player2_blocked',p2_block);
  end if;
  if ace_runtime_private.is_selected(p_match_id) then
    return ace_runtime_private.admit(p_match_id);
  end if;
  w:=public.ensure_tournament_match_weather_v1(p_match_id);sim:=public.simulate_tournament_match_v2(p_match_id,null);
  sim:=jsonb_set(sim,'{metadata}',coalesce(sim->'metadata','{}'::jsonb)||jsonb_build_object('weather',w,'engine_scope',jsonb_build_object('tactics',true,'playing_style',true,'weather',true,'injuries',true,'illness',true,'equipment',false,'staff',false)));
  r:=public.register_tournament_match_simulation_v1(p_match_id,sim->>'engine_version',sim->>'engine_seed',(sim->>'winner_id')::uuid,sim->'final_score',sim->'sets',sim->'player1_stats',sim->'player2_stats',sim->'events',(sim->>'replay_duration_seconds')::integer,(sim->>'total_points')::integer,(sim->>'total_games')::integer,sim->'metadata');
  return r||jsonb_build_object('engine_version',sim->>'engine_version');
end;
$$;
