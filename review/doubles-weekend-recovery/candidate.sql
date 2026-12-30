-- Match-scoped extension guard. No changes to singles or global calendar.
CREATE OR REPLACE FUNCTION ace_doubles_review_private.monday_final_slot_safe_v1(
 p_match_id uuid,p_day integer,p_slot integer,p_duration integer,p_recovery integer
) RETURNS boolean LANGUAGE plpgsql SET search_path TO 'pg_catalog','pg_temp' AS $$
DECLARE m public.tournament_doubles_matches%rowtype; a public.tournament_doubles_teams%rowtype; b public.tournament_doubles_teams%rowtype;
 w record; c record; pid uuid; kind text; q jsonb; deadline integer; finish_minute bigint;
BEGIN
 SELECT * INTO m FROM public.tournament_doubles_matches WHERE id=p_match_id;
 IF NOT FOUND OR lower(trim(m.round_label))<>'final' OR m.round_number IN (101,102) OR m.status<>'scheduled' THEN RETURN false; END IF;
 SELECT * INTO w FROM public.get_competition_window_v1(m.competition_id);
 SELECT (e.season_number-1)*366+2+(max(ss.season_week)-1)*7+6 INTO deadline
 FROM public.tournament_world_competitions wc JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_schedule_slots ss ON ss.tournament_edition_id=e.id AND ss.phase='main_draw' WHERE wc.id=m.competition_id GROUP BY e.season_number;
 deadline:=coalesce(deadline,w.end_absolute_day);
 IF deadline IS NULL OR mod(deadline-((w.season_number-1)*366+2),7)<>6 OR p_day<>deadline+1 OR p_day>=w.season_number*366 OR p_slot IS NULL OR p_duration IS NULL OR p_recovery IS NULL OR p_slot+p_duration>1440 THEN RETURN false; END IF;
 SELECT * INTO a FROM public.tournament_doubles_teams WHERE id=m.team1_id AND competition_id=m.competition_id;
 SELECT * INTO b FROM public.tournament_doubles_teams WHERE id=m.team2_id AND competition_id=m.competition_id;
 IF a.status IS DISTINCT FROM 'active' OR b.status IS DISTINCT FROM 'active' THEN RETURN false; END IF;
 IF (SELECT count(DISTINCT x) FROM unnest(ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id]) x)<>4 THEN RETURN false; END IF;
 finish_minute:=p_day::bigint*1440+p_slot+p_duration+p_recovery;
 FOREACH pid IN ARRAY ARRAY[a.player1_id,a.player2_id,b.player1_id,b.player2_id] LOOP
  SELECT player_type INTO kind FROM public.players WHERE id=pid;
  IF kind IS NULL OR public.player_tournament_blocked_by_health_v1(pid,p_day) THEN RETURN false; END IF;
  -- Human location is authoritative; never recall a departed human.
  IF kind<>'ai' AND NOT EXISTS(SELECT 1 FROM public.player_location_state l WHERE l.player_id=pid AND l.location_type='tournament' AND l.source_reference_id::text=m.competition_id::text) THEN RETURN false; END IF;
  -- AI travel is abstracted by commitments; no planned or actual movement may be overwritten.
  IF EXISTS(SELECT 1 FROM public.player_travel_legs t WHERE t.player_id=pid AND t.arrival_absolute_day>=p_day AND t.departure_absolute_day<=p_day AND t.status NOT IN ('cancelled','canceled')) THEN RETURN false; END IF;
  FOR c IN SELECT pc.* FROM public.player_commitment_locations_v1(pid) pc WHERE pc.reference_id IS DISTINCT FROM m.competition_id::text AND pc.end_absolute_day>=p_day AND pc.start_absolute_day<=p_day+4 LOOP
   IF c.start_absolute_day<=p_day THEN RETURN false; END IF;
   q:=public.travel_leg_quote_v1(w.city,w.country_code,NULL,NULL,c.city,c.country_code,c.latitude,c.longitude);
   IF q->>'estimated_hours_one_way' IS NULL OR finish_minute+ceil((q->>'estimated_hours_one_way')::numeric*60)+180>c.start_absolute_day::bigint*1440 THEN RETURN false; END IF;
  END LOOP;
 END LOOP;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.monday_final_slot_safe_v1(uuid,integer,integer,integer,integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.schedule_doubles_match_v1(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  m public.tournament_doubles_matches%rowtype;
  v_season integer;v_category text;v_start_abs integer;v_end_abs integer;v_preferred_abs integer;v_abs integer;
  v_week integer;v_day integer;v_base integer;v_duration integer;v_recovery integer;v_courts integer;
  v_slots smallint[];v_slot integer;v_court integer;v_player uuid;v_players uuid[];v_conflict boolean;v_surface text;
  v_original_end integer; v_weekend_final boolean:=false;
  v_game_minute bigint:=public.current_game_second_v1()/60;
  t1 public.tournament_doubles_teams%rowtype;t2 public.tournament_doubles_teams%rowtype;
begin
  select * into m from public.tournament_doubles_matches where id=p_match_id for update;
  if m.id is null then return jsonb_build_object('status','missing'); end if;
  if m.status<>'scheduled' or m.team1_id is null or m.team2_id is null then return jsonb_build_object('status','not_ready'); end if;
  select * into t1 from public.tournament_doubles_teams where id=m.team1_id;
  select * into t2 from public.tournament_doubles_teams where id=m.team2_id;
  v_players:=array[t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id];
  select e.season_number,ts.category_code,ts.surface,
   coalesce(ace_doubles_review_private.singles_main_start_day_v1(wc.id),main_phase.main_start,w.start_absolute_day),
   coalesce(main_phase.main_end,w.end_absolute_day),
         ds.estimated_match_duration_minutes,ds.minimum_recovery_minutes,sr.court_count,
         sr.regular_slot_minutes||sr.late_slot_minutes
  into v_season,v_category,v_surface,v_start_abs,v_end_abs,v_duration,v_recovery,v_courts,v_slots
  from public.tournament_world_competitions wc
  join public.tournament_editions e on e.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=e.tournament_series_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ts.id
  join public.tournament_match_scheduling_rules sr on sr.category_code=ts.category_code
  cross join lateral public.get_competition_window_v1(wc.id) w
  left join lateral (
    select (e.season_number-1)*366+2+(min(ss.season_week)-1)*7 as main_start,
           (e.season_number-1)*366+2+(max(ss.season_week)-1)*7+6 as main_end
    from public.tournament_schedule_slots ss
    where ss.tournament_edition_id=e.id and ss.phase='main_draw'
  ) main_phase on true
  where wc.id=m.competition_id;
  if m.round_number in (101,102) then
    select start_day,end_day into v_start_abs,v_end_abs from ace_doubles_review_private.qualification_window_v1(m.competition_id);
    if v_start_abs is null or v_end_abs<v_start_abs then return jsonb_build_object('status','no_qualification_window');end if;
    v_preferred_abs:=least(v_end_abs,v_start_abs+m.round_number-101);
  else
    v_preferred_abs:=least(v_end_abs,v_start_abs+greatest(m.round_number-1,0));
  end if;
  v_base:=(v_season-1)*366+2;

    -- SATURDAY_FIRST_GLOBAL_V2
    v_original_end:=v_end_abs;
    IF lower(trim(m.round_label))='final'
    AND m.round_number NOT IN (101,102)
    AND mod(v_end_abs-v_base,7)=6
    THEN

        v_weekend_final:=true;
        v_preferred_abs := greatest(v_start_abs,v_end_abs-1);

        IF (
            SELECT count(*)
            FROM public.tournament_doubles_matches sf
            WHERE sf.competition_id=m.competition_id
              AND sf.round_number=m.round_number-1
              AND lower(trim(sf.round_label))='semifinal'
        )<>2
        OR EXISTS (
            SELECT 1
            FROM public.tournament_doubles_matches sf
            WHERE sf.competition_id=m.competition_id
              AND sf.round_number=m.round_number-1
              AND lower(trim(sf.round_label))='semifinal'
              AND (
                  sf.status IS NULL
                  OR sf.status NOT IN (
                      'completed','walkover','bye','cancelled'
                  )
                  OR (
                      sf.status='completed'
                      AND (
                          sf.scheduled_season_week IS NULL
                          OR sf.scheduled_day IS NULL
                      )
                  )
              )
        )
        THEN
            UPDATE public.tournament_doubles_matches
            SET scheduled_start_minute=NULL,
                court_number=NULL,
                schedule_reason='conflict_pending',
                updated_at=now()
            WHERE id=m.id AND status='scheduled';

            RETURN jsonb_build_object(
                'status','waiting_for_semifinals'
            );
        END IF;

        SELECT greatest(
            v_preferred_abs,
            coalesce(
                max(
                    v_base
                    +(sf.scheduled_season_week-1)*7
                    +sf.scheduled_day-1
                )+1,
                v_preferred_abs
            )
        )
        INTO v_preferred_abs
        FROM public.tournament_doubles_matches sf
        WHERE sf.competition_id=m.competition_id
          AND sf.round_number=m.round_number-1
          AND lower(trim(sf.round_label))='semifinal'
          AND sf.status='completed';

        v_end_abs:=v_original_end+1;

    END IF;


  for v_abs in v_preferred_abs..v_end_abs loop
    v_week:=floor((v_abs-v_base)::numeric/7)::integer+1;v_day:=mod(v_abs-v_base,7)+1;
    if v_week<1 or v_day not between 1 and 7 then continue; end if;
    foreach v_slot in array v_slots loop
      -- A newly booked/rescheduled match cannot be set in the past.
      if v_abs::bigint*1440+v_slot<=v_game_minute+10 then continue; end if;
      if v_weekend_final and v_abs>v_original_end and not ace_doubles_review_private.monday_final_slot_safe_v1(m.id,v_abs,v_slot,v_duration,v_recovery) then continue; end if;
      for v_court in 1..v_courts loop
        if exists(
          select 1 from public.tournament_matches sm
          left join public.tournament_match_simulations sim on sim.match_id=sm.id
          where sm.competition_id=m.competition_id and sm.scheduled_season_week=v_week and sm.scheduled_day=v_day
            and sm.court_number=v_court and sm.scheduled_start_minute is not null and sm.status not in ('cancelled','bye')
            and v_slot < sm.scheduled_start_minute+coalesce(sm.actual_duration_minutes,
             case when sim.match_id is not null then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
             sm.estimated_duration_minutes,150)
            and sm.scheduled_start_minute < v_slot+v_duration
        ) or exists(
          select 1 from public.tournament_doubles_matches dm
          where dm.competition_id=m.competition_id and dm.id<>m.id and dm.scheduled_season_week=v_week and dm.scheduled_day=v_day
            and dm.court_number=v_court and dm.scheduled_start_minute is not null and dm.status not in ('cancelled','bye')
            and v_slot < dm.scheduled_start_minute+coalesce(dm.actual_duration_minutes,dm.estimated_duration_minutes,v_duration)
            and dm.scheduled_start_minute < v_slot+v_duration
        ) then continue; end if;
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
              estimated_duration_minutes=v_duration,schedule_reason=case when v_weekend_final and v_abs>v_original_end then 'exceptional_monday' when v_abs=v_preferred_abs then 'standard' else 'conflict_rescheduled' end,updated_at=now()
          where id=m.id;
          return jsonb_build_object('status','scheduled','season_week',v_week,'day',v_day,'start_minute',v_slot,'court_number',v_court);
        end if;
      end loop;
    end loop;
  end loop;
  update public.tournament_doubles_matches set scheduled_start_minute=null,court_number=null,schedule_reason=case when v_weekend_final and v_game_minute >= (v_original_end+1)::bigint*1440 + coalesce((select max(s) from unnest(v_slots) s),0)-10 then 'weekend_manual_review' else 'conflict_pending' end,updated_at=now() where id=m.id;
  return jsonb_build_object('status','no_valid_slot','reason',case when v_weekend_final then 'weekend_no_safe_slot' else 'conflict_pending' end);
end;$function$;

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
 v_main_first_week integer;
 v_main_last_week integer;
 v_main_start_day integer;
 v_q_start integer;v_q_end integer;v_booked_day integer;
BEGIN
 -- Serialize singles and doubles starts in the same database transaction.
 PERFORM pg_advisory_xact_lock(171106,20261117);
 v_now:=public.current_game_second_v1();
 FOR m IN SELECT id FROM public.tournament_doubles_matches
     WHERE status='scheduled' AND scheduled_start_minute IS NULL AND schedule_reason IS DISTINCT FROM 'weekend_manual_review'
       AND team1_id IS NOT NULL AND team2_id IS NOT NULL
     ORDER BY created_at LIMIT 50
 LOOP
   PERFORM public.schedule_doubles_match_v1(m.id);
 END LOOP;

 FOR m IN
   SELECT dm.id,dm.competition_id,dm.round_number,dm.scheduled_season_week,dm.scheduled_day,
          dm.scheduled_start_minute,dm.court_number,dm.round_label,dm.schedule_reason,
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
   v_players:=array[m.p1,m.p2,m.p3,m.p4];
   -- Preserve the deployed main-draw week correction before the routing decision.
   SELECT min(sl.season_week),max(sl.season_week) INTO v_main_first_week,v_main_last_week
   FROM public.tournament_world_competitions wc
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
   WHERE wc.id=m.competition_id AND sl.phase='main_draw';
   v_main_start_day:=ace_doubles_review_private.singles_main_start_day_v1(m.competition_id);
   v_booked_day:=(m.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1;
   v_q_start:=NULL;v_q_end:=NULL;
   IF m.round_number IN (101,102) THEN SELECT start_day,end_day INTO v_q_start,v_q_end FROM ace_doubles_review_private.qualification_window_v1(m.competition_id); END IF;
   IF (m.schedule_reason='exceptional_monday' AND NOT ace_doubles_review_private.monday_final_slot_safe_v1(m.id,v_booked_day,m.scheduled_start_minute,m.duration_minutes,m.recovery_minutes))
      OR (m.round_number IN (101,102) AND (v_q_start IS NULL OR v_booked_day NOT BETWEEN v_q_start AND v_q_end))
      OR (m.round_number NOT IN (101,102) AND ((v_main_first_week IS NOT NULL AND (m.scheduled_season_week NOT BETWEEN v_main_first_week AND v_main_last_week
        AND NOT (m.schedule_reason='exceptional_monday' AND lower(trim(m.round_label))='final' AND m.scheduled_season_week=v_main_last_week+1 AND m.scheduled_day=1 AND ace_doubles_review_private.monday_final_slot_safe_v1(m.id,v_booked_day,m.scheduled_start_minute,m.duration_minutes,m.recovery_minutes))
        AND NOT (
            m.id = 'b2957cfc-5efa-4e5a-8346-0423bb78a69b'::uuid
            AND m.scheduled_season_week = 6
            AND m.scheduled_day = 1
        )))
      OR (v_main_start_day IS NOT NULL AND v_booked_day<v_main_start_day))) THEN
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

   v_conflict:=false;
   FOREACH v_player IN ARRAY v_players LOOP
     IF v_player IS NULL THEN CONTINUE; END IF;
     IF public.player_match_slot_conflict_v1(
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
$function$;

CREATE OR REPLACE FUNCTION public.sync_completed_tournament_status_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_edition uuid;
begin
  if new.draw_type='main_draw'
     and lower(coalesce(new.round_label,''))='final'
     and new.status in ('completed','walkover','bye')
     and new.winner_id is not null
     and not exists(select 1 from public.tournament_doubles_matches d where d.competition_id=new.competition_id and d.status in ('scheduled','in_progress'))
  then
    update public.tournament_world_competitions
    set status='completed'
    where id=new.competition_id
      and status<>'canceled';

    select tournament_edition_id
    into v_edition
    from public.tournament_world_competitions
    where id=new.competition_id;

    if v_edition is not null
       and not exists(
         select 1
         from public.tournament_world_competitions wc
         where wc.tournament_edition_id=v_edition
           and wc.status not in ('completed','canceled')
       )
    then
      update public.tournament_editions
      set status='completed'
      where id=v_edition
        and status<>'canceled';
    end if;
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_completed_doubles_match_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_loser uuid; v_edition uuid; begin
  if new.status in ('completed','walkover') and new.winner_team_id is not null and (tg_op='INSERT' or old.status is distinct from new.status or old.winner_team_id is distinct from new.winner_team_id) then
    v_loser:=case when new.team1_id=new.winner_team_id then new.team2_id else new.team1_id end;
    if v_loser is not null then perform public.finalize_doubles_team_result_v1(new.id,v_loser); end if;
    if lower(new.round_label)='final' then
      perform public.finalize_doubles_team_result_v1(new.id,new.winner_team_id);
      if not exists(select 1 from public.tournament_doubles_matches d where d.competition_id=new.competition_id and d.status in ('scheduled','in_progress'))
         and exists(select 1 from public.tournament_matches s where s.competition_id=new.competition_id and s.draw_type='main_draw' and lower(s.round_label)='final' and s.status in ('completed','walkover','bye') and s.winner_id is not null)
      then
        update public.tournament_world_competitions set status='completed' where id=new.competition_id and status<>'canceled';
        select tournament_edition_id into v_edition from public.tournament_world_competitions where id=new.competition_id;
        if v_edition is not null and not exists(select 1 from public.tournament_world_competitions wc where wc.tournament_edition_id=v_edition and wc.status not in ('completed','canceled')) then
          update public.tournament_editions set status='completed' where id=v_edition and status<>'canceled';
        end if;
      end if;
    end if;
  end if;return new;
end;$function$;

