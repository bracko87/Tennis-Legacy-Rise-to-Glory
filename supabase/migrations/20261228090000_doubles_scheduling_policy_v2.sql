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
   coalesce(main_phase.main_start,w.start_absolute_day),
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
    IF mod(v_end_abs-((v_season-1)*366+2),7)=6 THEN
      v_preferred_abs:=greatest(v_start_abs,v_end_abs-1-CASE
        WHEN lower(trim(m.round_label))='final' THEN 0
        WHEN lower(trim(m.round_label))='semifinal' THEN 1
        WHEN lower(trim(m.round_label))='quarterfinal' THEN CASE WHEN m.bracket_size>=32 THEN 2 ELSE 3 END
        WHEN lower(trim(m.round_label))='round of 16' THEN CASE WHEN m.bracket_size>=64 THEN 3 WHEN m.bracket_size>=32 THEN 4 ELSE 5 END
        ELSE 5 END);
    END IF;
    SELECT greatest(v_preferred_abs,coalesce(max((v_season-1)*366+2+(f.scheduled_season_week-1)*7+f.scheduled_day-1)+1,v_preferred_abs)) INTO v_preferred_abs
    FROM public.tournament_doubles_matches f
    WHERE f.competition_id=m.competition_id AND f.round_number=m.round_number-1 AND f.match_number IN (m.match_number*2-1,m.match_number*2) AND f.status='completed';
  end if;
  v_base:=(v_season-1)*366+2;

    -- SATURDAY_FIRST_PILOT_SIMPLE_V1

    IF lower(trim(m.round_label))='final'
    AND m.round_number NOT IN (101,102)
    AND mod(v_end_abs-v_base,7)=6
    THEN

        v_preferred_abs :=
            greatest(v_preferred_abs,v_start_abs,v_end_abs-1);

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

        IF v_preferred_abs>v_end_abs THEN

            UPDATE public.tournament_doubles_matches
            SET scheduled_start_minute=NULL,
                court_number=NULL,
                schedule_reason='conflict_pending',
                updated_at=now()
            WHERE id=m.id AND status='scheduled';

            RETURN jsonb_build_object(
                'status','no_valid_slot',
                'reason','weekend_deadline_exceeded'
            );

        END IF;

    END IF;


  for v_abs in v_preferred_abs..v_end_abs loop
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
              estimated_duration_minutes=v_duration,schedule_reason=case when v_abs=v_preferred_abs then 'standard' else 'conflict_rescheduled' end,updated_at=now()
          where id=m.id;
          return jsonb_build_object('status','scheduled','season_week',v_week,'day',v_day,'start_minute',v_slot,'court_number',v_court);
        end if;
      end loop;
    end loop;
  end loop;
  update public.tournament_doubles_matches set scheduled_start_minute=null,court_number=null,schedule_reason='conflict_pending',updated_at=now() where id=m.id;
  return jsonb_build_object('status','no_valid_slot');
end;$function$
;
CREATE OR REPLACE FUNCTION ace_doubles_review_private.qualifier_places_v1(p_competition_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT CASE
        WHEN EXISTS (
            SELECT 1
            FROM public.tournament_doubles_matches m
            WHERE m.competition_id=wc.id
            AND m.round_number IN (101,102)
        )
        THEN CASE
            WHEN ts.category_code='grand_slam_2000'
                 AND ds.draw_size=64 THEN 8
            WHEN ts.category_code='masters_1000'
                 AND ds.draw_size=32 THEN 4
            ELSE 0
        END
        ELSE 0
    END
    FROM public.tournament_world_competitions wc
    JOIN public.tournament_editions e
        ON e.id=wc.tournament_edition_id
    JOIN public.tournament_series ts
        ON ts.id=e.tournament_series_id
    JOIN public.tournament_doubles_settings ds
        ON ds.tournament_series_id=ts.id
        AND ds.is_enabled
    WHERE wc.id=p_competition_id;
$function$
;