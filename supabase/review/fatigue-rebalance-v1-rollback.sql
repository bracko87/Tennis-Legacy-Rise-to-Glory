-- Restore exact pre-rebalance definitions.
CREATE OR REPLACE FUNCTION public.calculate_match_fatigue_v2(p_match_minutes integer, p_sets_played smallint, p_games_played integer, p_fitness smallint, p_stamina smallint, p_recovery smallint, p_surface text DEFAULT 'hard'::text)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
declare v_base numeric;v_surface numeric;v_resilience numeric;v_recovery numeric;begin
  if p_match_minutes not between 20 and 480 then raise exception 'Match minutes must be between 20 and 480.';end if;
  if p_sets_played not between 2 and 5 then raise exception 'Sets played must be between 2 and 5.';end if;
  if p_games_played not between 6 and 99 then raise exception 'Games played must be between 6 and 99.';end if;
  if p_fitness not between 1 and 100 or p_stamina not between 1 and 100 or p_recovery not between 1 and 100 then raise exception 'Physical values must be between 1 and 100.';end if;
  v_base:=case when p_match_minutes<=70 and p_sets_played=2 then 6 when p_match_minutes<=105 and p_sets_played=2 then 8 when p_match_minutes<=145 then 11 when p_match_minutes<=205 then 15 when p_match_minutes<=285 then 19 else 23 end;
  if p_games_played>=45 then v_base:=v_base+3;elsif p_games_played>=36 then v_base:=v_base+2;elsif p_games_played>=30 then v_base:=v_base+1;end if;
  if p_sets_played>=4 then v_base:=v_base+2*(p_sets_played-3);end if;
  v_surface:=case lower(coalesce(p_surface,'hard')) when 'clay' then 1.08 when 'grass' then 0.95 else 1.00 end;
  v_resilience:=(p_fitness+p_stamina)::numeric/200.0;
  v_recovery:=1.10-0.20*(p_recovery::numeric/100.0);
  return greatest(4,least(28,round(v_base*v_surface*(1.12-0.24*v_resilience)*v_recovery)));
end;$function$;

CREATE OR REPLACE FUNCTION public.process_regular_training_for_player_v2(p_player_id uuid, p_season integer, p_month smallint, p_day smallint, p_processed_by text DEFAULT 'daily_engine'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s public.player_skills%rowtype;
  base_plan public.player_training_plans%rowtype;
  day_plan public.player_weekly_training_plan_days%rowtype;
  v_activity text;
  v_readiness numeric;
  v_eff numeric;
  v_budget numeric;
  v_incidental numeric;
  v_target_gain numeric;
  v_other_gain numeric;
  v_raw_gains jsonb := '{}'::jsonb;
  v_gains jsonb := '{}'::jsonb;
  v_levels jsonb := '{}'::jsonb;
  v_base_fatigue integer;
  v_resilience numeric;
  v_fatigue_cost integer;
  v_fatigue_before smallint;
  v_sharpness_before smallint;
  v_morale_before smallint;
  v_focus_before smallint;
  v_fatigue_after smallint;
  v_sharpness_after smallint;
  v_morale_after smallint;
  v_focus_after smallint;
  v_rest_reduction integer;
  v_session_id uuid;
  k text;
  v_dev_result jsonb;
  v_abs integer;
  v_day_info record;
  v_week_start integer;
  v_weekday smallint := 0;
  v_session_role text := 'planned_training';
  v_stored_training_type text;
  v_stored_focus text;
  v_weekly_dev_scale numeric := 1.0;
  v_raw_gain numeric;
  v_effective_gain numeric;
  v_attr_value smallint;
  v_training_type text;
  v_focus_attribute text;
  v_intensity text;
  v_focus_share numeric:=0.85;
  v_plan_source text:='default_plan';
begin
  if p_processed_by not in ('manual','daily_engine') then raise exception 'Invalid processor.'; end if;
  v_abs:=public.game_day_absolute_v1(p_season,p_month,p_day);
  select * into v_day_info from public.get_current_game_day_internal_v1();
  if v_abs > public.game_day_absolute_v1(v_day_info.season,v_day_info.month,v_day_info.day) then
    return jsonb_build_object('status','blocked','reason','Future training days cannot be processed before the game clock reaches them.');
  end if;
  if exists(select 1 from public.player_training_sessions where player_id=p_player_id and season=p_season and month=p_month and day=p_day) then
    return (select jsonb_build_object('status','already_processed','session_id',id) from public.player_training_sessions where player_id=p_player_id and season=p_season and month=p_month and day=p_day);
  end if;

  select coalesce((select activity_type from public.player_daily_activity where player_id=p_player_id and season=p_season and month=p_month and day=p_day),'home') into v_activity;
  if v_activity <> 'home' then
    return jsonb_build_object('status','blocked','activity_type',v_activity,'reason',case v_activity
      when 'travel' then 'Regular training is unavailable on travel days.'
      when 'tournament' then 'Regular training is unavailable during tournament participation.'
      when 'training_camp' then 'Regular training is replaced by training-camp work.'
      when 'injured' then 'Regular training is unavailable while the player is injured.'
      else 'Regular training is unavailable today.' end);
  end if;

  select * into s from public.player_skills where player_id=p_player_id for update;
  if not found then raise exception 'Player skills are unavailable.'; end if;

  v_abs:=public.game_day_absolute_v1(p_season,p_month,p_day);
  select * into day_plan from public.player_weekly_training_plan_days where player_id=p_player_id and absolute_day=v_abs;
  if day_plan.player_id is not null then
    v_training_type:=day_plan.training_type;
    v_focus_attribute:=day_plan.focus_attribute;
    v_intensity:=day_plan.intensity;
    v_plan_source:='weekly_plan';
  else
    select * into base_plan from public.player_training_plans where player_id=p_player_id;
    if not found then
      insert into public.player_training_plans(player_id,training_type,focus_attribute,intensity)
      values(p_player_id,'day_off',null,'standard') returning * into base_plan;
    end if;
    v_training_type:=base_plan.training_type;
    v_focus_attribute:=base_plan.focus_attribute;
    v_intensity:=base_plan.intensity;
    v_focus_share:=coalesce(base_plan.focus_share,0.85);
  end if;

  select * into v_day_info from public.absolute_game_day_v1(v_abs);
  if v_day_info.season_week between 1 and 52 then
    v_week_start:=public.training_camp_week_start_absolute_v1(p_season,v_day_info.season_week);
    v_weekday:=(v_abs-v_week_start+1)::smallint;
  end if;

  if v_training_type='day_off' then
    v_session_role:='user_day_off';
  else
    v_session_role:='planned_training';
  end if;

  if v_day_info.season_week between 1 and 52 and v_session_role='planned_training' then v_weekly_dev_scale:=1.40; end if;

  v_fatigue_before:=s.fatigue; v_sharpness_before:=s.sharpness; v_morale_before:=s.morale; v_focus_before:=s.focus;
  v_readiness:=(s.morale+s.confidence+s.sharpness+s.focus+(100-s.fatigue))::numeric/500;
  v_eff:=round(greatest(0.70,least(1.05,0.78+0.37*v_readiness)),4);
  v_stored_training_type:=v_training_type; v_stored_focus:=v_focus_attribute;

  if v_session_role='user_day_off' then
    v_rest_reduction:=round(14+s.recovery*0.10+s.fitness*0.05+s.fatigue*0.04);
    v_fatigue_after:=greatest(0,s.fatigue-v_rest_reduction)::smallint;
    v_sharpness_after:=greatest(1,s.sharpness-1)::smallint;
    v_morale_after:=least(100,s.morale+1)::smallint;
    v_focus_after:=least(100,s.focus+1)::smallint;
    v_stored_training_type:='day_off'; v_stored_focus:=null;
  else
    if v_intensity='hard' and s.fatigue>=80 then return jsonb_build_object('status','blocked','activity_type','home','reason','Fatigue is too high for hard training. Choose Standard, Light or a Day Off.'); end if;
    if v_intensity='standard' and s.fatigue>=92 then return jsonb_build_object('status','blocked','activity_type','home','reason','Fatigue is too high for standard training. Choose Light training or a Day Off.'); end if;

    if v_training_type='technical' then
      v_budget:=(case v_intensity when 'light' then 0.100 when 'standard' then 0.160 else 0.220 end)*v_eff*v_weekly_dev_scale;
      v_incidental:=(case v_intensity when 'light' then 0.020 when 'standard' then 0.035 else 0.050 end)*v_eff*v_weekly_dev_scale;
      v_target_gain:=v_budget*v_focus_share; v_other_gain:=v_budget*(1-v_focus_share)/8;
      foreach k in array array['serve','forehand','backhand','return_skill','volley','slice','drop_shot','lob','smash'] loop
        v_raw_gain:=case when k=v_focus_attribute then v_target_gain else v_other_gain end;
        v_attr_value:=(to_jsonb(s)->>k)::smallint;
        v_effective_gain:=public.player_attribute_effective_gain_v1(v_attr_value,v_raw_gain);
        v_raw_gains:=v_raw_gains||jsonb_build_object(k,round(v_raw_gain,4));
        v_gains:=v_gains||jsonb_build_object(k,v_effective_gain);
      end loop;
      foreach k in array array['fitness','stamina','recovery','movement'] loop
        v_raw_gain:=v_incidental*case k when 'fitness' then 0.20 when 'stamina' then 0.30 when 'recovery' then 0.15 else 0.35 end;
        v_attr_value:=(to_jsonb(s)->>k)::smallint;
        v_effective_gain:=public.player_attribute_effective_gain_v1(v_attr_value,v_raw_gain);
        v_raw_gains:=v_raw_gains||jsonb_build_object(k,round(v_raw_gain,4));
        v_gains:=v_gains||jsonb_build_object(k,v_effective_gain);
      end loop;
      v_base_fatigue:=case v_intensity when 'light' then 2 when 'standard' then 4 else 7 end;
    else
      v_budget:=(case v_intensity when 'light' then 0.100 when 'standard' then 0.160 else 0.220 end)*v_eff*v_weekly_dev_scale;
      v_incidental:=(case v_intensity when 'light' then 0.018 when 'standard' then 0.025 else 0.035 end)*v_eff*v_weekly_dev_scale;
      v_target_gain:=v_budget*v_focus_share; v_other_gain:=v_budget*(1-v_focus_share)/3;
      foreach k in array array['fitness','stamina','recovery','movement'] loop
        v_raw_gain:=case when k=v_focus_attribute then v_target_gain else v_other_gain end;
        v_attr_value:=(to_jsonb(s)->>k)::smallint;
        v_effective_gain:=public.player_attribute_effective_gain_v1(v_attr_value,v_raw_gain);
        v_raw_gains:=v_raw_gains||jsonb_build_object(k,round(v_raw_gain,4));
        v_gains:=v_gains||jsonb_build_object(k,v_effective_gain);
      end loop;
      foreach k in array array['serve','forehand','backhand','return_skill','volley','slice','drop_shot','lob','smash'] loop
        v_raw_gain:=v_incidental/9;
        v_attr_value:=(to_jsonb(s)->>k)::smallint;
        v_effective_gain:=public.player_attribute_effective_gain_v1(v_attr_value,v_raw_gain);
        v_raw_gains:=v_raw_gains||jsonb_build_object(k,round(v_raw_gain,4));
        v_gains:=v_gains||jsonb_build_object(k,v_effective_gain);
      end loop;
      v_base_fatigue:=case v_intensity when 'light' then 3 when 'standard' then 5 else 8 end;
    end if;

    v_resilience:=(s.fitness+s.stamina+s.recovery)::numeric/300;
    v_fatigue_cost:=greatest(1,round(v_base_fatigue*(1.15-0.30*v_resilience)));
    v_fatigue_after:=least(100,s.fatigue+v_fatigue_cost)::smallint;
    v_sharpness_after:=least(100,s.sharpness+case v_intensity when 'light' then 1 when 'standard' then 2 else 3 end)::smallint;
    v_morale_after:=greatest(1,least(100,s.morale+case when v_intensity='hard' and s.fatigue>=70 then -1 else 0 end))::smallint;
    v_focus_after:=greatest(1,least(100,s.focus+case when v_training_type='technical' and v_intensity<>'hard' then 1 else 0 end))::smallint;
    v_dev_result:=public.apply_player_development_progress_v1(p_player_id,'regular_training',v_raw_gains);
    v_levels:=coalesce(v_dev_result->'level_ups','{}'::jsonb);
  end if;

  update public.player_skills set fatigue=v_fatigue_after,sharpness=v_sharpness_after,morale=v_morale_after,focus=v_focus_after,updated_at=now() where player_id=p_player_id;
  insert into public.player_training_sessions(
    player_id,season,month,day,training_type,focus_attribute,intensity,efficiency,development_gains,level_ups,
    fatigue_before,fatigue_after,sharpness_before,sharpness_after,morale_before,morale_after,focus_before,focus_after,processed_by,session_role
  ) values(
    p_player_id,p_season,p_month,p_day,v_stored_training_type,v_stored_focus,v_intensity,v_eff,v_gains,v_levels,
    v_fatigue_before,v_fatigue_after,v_sharpness_before,v_sharpness_after,v_morale_before,v_morale_after,v_focus_before,v_focus_after,p_processed_by,v_session_role
  ) returning id into v_session_id;

  return jsonb_build_object(
    'status','completed','session_id',v_session_id,'training_type',v_stored_training_type,'focus_attribute',v_stored_focus,
    'intensity',v_intensity,'efficiency',v_eff,'session_role',v_session_role,'weekday_in_training_week',v_weekday,'plan_source',v_plan_source,
    'development_gains',v_gains,'raw_development_gains',v_raw_gains,'level_ups',v_levels,
    'condition',jsonb_build_object('fatigue_before',v_fatigue_before,'fatigue_after',v_fatigue_after,'sharpness_before',v_sharpness_before,'sharpness_after',v_sharpness_after,'morale_before',v_morale_before,'morale_after',v_morale_after,'focus_before',v_focus_before,'focus_after',v_focus_after)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_training_camp_day_v1(p_player_id uuid, p_season integer, p_month smallint, p_day smallint, p_processed_by text DEFAULT 'daily_engine'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_abs integer := public.game_day_absolute_v1(p_season,p_month,p_day);
  v_booking public.player_training_camp_bookings%rowtype;
  v_program public.training_camp_programs%rowtype;
  v_location public.training_camp_locations%rowtype;
  v_tier public.training_camp_accommodation_tiers%rowtype;
  s public.player_skills%rowtype;
  pr public.player_training_progress%rowtype;
  v_week smallint;
  v_day_no smallint;
  v_duration_factor numeric;
  v_readiness numeric;
  v_eff numeric;
  v_base_budget numeric;
  v_gains jsonb := '{}'::jsonb;
  v_raw_gains jsonb := '{}'::jsonb;
  v_levelups jsonb := '{}'::jsonb;
  v_condition jsonb := '{}'::jsonb;
  v_fatigue_before smallint;
  v_sharpness_before smallint;
  v_morale_before smallint;
  v_confidence_before smallint;
  v_focus_before smallint;
  v_new_fatigue smallint;
  v_new_sharpness smallint;
  v_new_morale smallint;
  v_new_confidence smallint;
  v_new_focus smallint;
  r record;
  g numeric;
  v_effective_g numeric;
  v_day_role text := 'development';
  v_rest_reduction integer;
begin
  if v_abs > (select public.game_day_absolute_v1(season,month,day) from public.get_current_game_day_internal_v1()) then
    return jsonb_build_object('status','blocked','reason','Future training-camp days cannot be processed before the game clock reaches them.');
  end if;
  select b.* into v_booking
  from public.player_training_camp_bookings b
  where b.player_id=p_player_id
    and b.status in ('booked','active')
    and v_abs between b.start_absolute_day and b.end_absolute_day
  order by b.start_absolute_day
  limit 1
  for update;

  if v_booking.id is null then return jsonb_build_object('status','blocked','reason','No active training camp owns this day.'); end if;
  if exists(select 1 from public.player_training_camp_days where booking_id=v_booking.id and absolute_day=v_abs) then
    return jsonb_build_object('status','already_processed','booking_id',v_booking.id);
  end if;

  select * into v_program from public.training_camp_programs where id=v_booking.program_id;
  select * into v_location from public.training_camp_locations where id=v_program.location_id;
  select * into v_tier from public.training_camp_accommodation_tiers where id=v_booking.accommodation_tier_id;
  select * into s from public.player_skills where player_id=p_player_id for update;
  if s.player_id is null then raise exception 'Player skills are unavailable.'; end if;

  insert into public.player_training_progress(player_id) values(p_player_id) on conflict(player_id) do nothing;
  select * into pr from public.player_training_progress where player_id=p_player_id for update;

  v_day_no := (v_abs-v_booking.start_absolute_day+1)::smallint;
  v_week := (floor((v_day_no-1)::numeric/7)::integer+1)::smallint;
  v_duration_factor := case v_week when 1 then 1.00 when 2 then 0.95 when 3 then 0.85 else 0.75 end;
  v_readiness := (s.morale+s.confidence+s.sharpness+s.focus+(100-s.fatigue))::numeric/500;
  v_eff := least(1.35,greatest(0.70,(0.82+0.23*v_readiness)*v_program.quality_multiplier*v_duration_factor));

  v_fatigue_before:=s.fatigue;
  v_sharpness_before:=s.sharpness;
  v_morale_before:=s.morale;
  v_confidence_before:=s.confidence;
  v_focus_before:=s.focus;

  if mod(v_day_no,7)=0 and v_program.category in ('tennis_skills','physical') then
    v_day_role := 'recovery';
    v_eff := 0;
    v_rest_reduction := round((9+s.recovery*0.06+s.fitness*0.03)*coalesce(v_tier.rest_quality,1.0));
    v_new_fatigue := greatest(0,s.fatigue-v_rest_reduction)::smallint;
    v_new_sharpness := greatest(1,s.sharpness-1)::smallint;
    v_new_morale := least(100,s.morale+1)::smallint;
    v_new_confidence := s.confidence;
    v_new_focus := least(100,s.focus+1)::smallint;
  elsif v_program.category='tennis_skills' then
    v_base_budget := 0.34 * (7.0/6.0) * v_eff;

    g:=v_base_budget*coalesce((v_program.development_profile->>'serve')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.serve,g); select * into r from public.training_apply_progress_v1(s.serve,pr.serve,g); s.serve:=r.value_out; pr.serve:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('serve',round(g,4)); v_gains:=v_gains||jsonb_build_object('serve',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('serve',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'forehand')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.forehand,g); select * into r from public.training_apply_progress_v1(s.forehand,pr.forehand,g); s.forehand:=r.value_out; pr.forehand:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('forehand',round(g,4)); v_gains:=v_gains||jsonb_build_object('forehand',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('forehand',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'backhand')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.backhand,g); select * into r from public.training_apply_progress_v1(s.backhand,pr.backhand,g); s.backhand:=r.value_out; pr.backhand:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('backhand',round(g,4)); v_gains:=v_gains||jsonb_build_object('backhand',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('backhand',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'return_skill')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.return_skill,g); select * into r from public.training_apply_progress_v1(s.return_skill,pr.return_skill,g); s.return_skill:=r.value_out; pr.return_skill:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('return_skill',round(g,4)); v_gains:=v_gains||jsonb_build_object('return_skill',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('return_skill',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'volley')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.volley,g); select * into r from public.training_apply_progress_v1(s.volley,pr.volley,g); s.volley:=r.value_out; pr.volley:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('volley',round(g,4)); v_gains:=v_gains||jsonb_build_object('volley',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('volley',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'slice')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.slice,g); select * into r from public.training_apply_progress_v1(s.slice,pr.slice,g); s.slice:=r.value_out; pr.slice:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('slice',round(g,4)); v_gains:=v_gains||jsonb_build_object('slice',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('slice',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'drop_shot')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.drop_shot,g); select * into r from public.training_apply_progress_v1(s.drop_shot,pr.drop_shot,g); s.drop_shot:=r.value_out; pr.drop_shot:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('drop_shot',round(g,4)); v_gains:=v_gains||jsonb_build_object('drop_shot',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('drop_shot',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'lob')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.lob,g); select * into r from public.training_apply_progress_v1(s.lob,pr.lob,g); s.lob:=r.value_out; pr.lob:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('lob',round(g,4)); v_gains:=v_gains||jsonb_build_object('lob',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('lob',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'smash')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.smash,g); select * into r from public.training_apply_progress_v1(s.smash,pr.smash,g); s.smash:=r.value_out; pr.smash:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('smash',round(g,4)); v_gains:=v_gains||jsonb_build_object('smash',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('smash',r.levels_gained); end if; end if;

    v_new_fatigue:=least(100,s.fatigue+greatest(1,greatest(2,round(4*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0)))::smallint;
    v_new_sharpness:=least(100,s.sharpness+1)::smallint;
    v_new_morale:=s.morale;
    v_new_confidence:=s.confidence;
    v_new_focus:=least(100,s.focus+1)::smallint;
  elsif v_program.category='physical' then
    v_base_budget := 0.30 * (7.0/6.0) * v_eff;

    g:=v_base_budget*coalesce((v_program.development_profile->>'fitness')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.fitness,g); select * into r from public.training_apply_progress_v1(s.fitness,pr.fitness,g); s.fitness:=r.value_out; pr.fitness:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('fitness',round(g,4)); v_gains:=v_gains||jsonb_build_object('fitness',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('fitness',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'stamina')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.stamina,g); select * into r from public.training_apply_progress_v1(s.stamina,pr.stamina,g); s.stamina:=r.value_out; pr.stamina:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('stamina',round(g,4)); v_gains:=v_gains||jsonb_build_object('stamina',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('stamina',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'recovery')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.recovery,g); select * into r from public.training_apply_progress_v1(s.recovery,pr.recovery,g); s.recovery:=r.value_out; pr.recovery:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('recovery',round(g,4)); v_gains:=v_gains||jsonb_build_object('recovery',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('recovery',r.levels_gained); end if; end if;
    g:=v_base_budget*coalesce((v_program.development_profile->>'movement')::numeric,0);
    if g>0 then v_effective_g:=public.player_attribute_effective_gain_v1(s.movement,g); select * into r from public.training_apply_progress_v1(s.movement,pr.movement,g); s.movement:=r.value_out; pr.movement:=r.progress_out; v_raw_gains:=v_raw_gains||jsonb_build_object('movement',round(g,4)); v_gains:=v_gains||jsonb_build_object('movement',v_effective_g); if r.levels_gained>0 then v_levelups:=v_levelups||jsonb_build_object('movement',r.levels_gained); end if; end if;

    v_new_fatigue:=least(100,s.fatigue+greatest(1,greatest(3,round(6*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0)))::smallint;
    v_new_sharpness:=least(100,s.sharpness+1)::smallint;
    v_new_morale:=s.morale;
    v_new_confidence:=s.confidence;
    v_new_focus:=s.focus;
  else
    v_day_role := 'recovery';
    v_new_fatigue:=greatest(0,s.fatigue+coalesce((v_program.condition_profile->>'fatigue')::integer,-10))::smallint;
    v_new_sharpness:=least(100,greatest(0,s.sharpness+coalesce((v_program.condition_profile->>'sharpness')::integer,1)))::smallint;
    v_new_morale:=least(100,greatest(0,s.morale+coalesce((v_program.condition_profile->>'morale')::integer,2)))::smallint;
    v_new_confidence:=least(100,greatest(0,s.confidence+coalesce((v_program.condition_profile->>'confidence')::integer,1)))::smallint;
    v_new_focus:=least(100,greatest(0,s.focus+coalesce((v_program.condition_profile->>'focus')::integer,2)))::smallint;
    v_eff:=v_program.quality_multiplier*v_duration_factor;
  end if;

  update public.player_skills set
    serve=s.serve,forehand=s.forehand,backhand=s.backhand,return_skill=s.return_skill,volley=s.volley,slice=s.slice,drop_shot=s.drop_shot,lob=s.lob,smash=s.smash,
    fitness=s.fitness,stamina=s.stamina,recovery=s.recovery,movement=s.movement,
    fatigue=v_new_fatigue,sharpness=v_new_sharpness,morale=v_new_morale,confidence=v_new_confidence,focus=v_new_focus,updated_at=now()
  where player_id=p_player_id;

  update public.player_training_progress set
    serve=pr.serve,forehand=pr.forehand,backhand=pr.backhand,return_skill=pr.return_skill,volley=pr.volley,slice=pr.slice,drop_shot=pr.drop_shot,lob=pr.lob,smash=pr.smash,
    fitness=pr.fitness,stamina=pr.stamina,recovery=pr.recovery,movement=pr.movement,updated_at=now()
  where player_id=p_player_id;

  v_condition:=jsonb_build_object(
    'fatigue_before',v_fatigue_before,'fatigue_after',v_new_fatigue,
    'sharpness_before',v_sharpness_before,'sharpness_after',v_new_sharpness,
    'morale_before',v_morale_before,'morale_after',v_new_morale,
    'confidence_before',v_confidence_before,'confidence_after',v_new_confidence,
    'focus_before',v_focus_before,'focus_after',v_new_focus
  );

  insert into public.player_training_camp_days(
    booking_id,player_id,season,month,day,absolute_day,camp_day_number,camp_week,efficiency,development_gains,level_ups,condition_changes,day_role
  ) values(
    v_booking.id,p_player_id,p_season,p_month,p_day,v_abs,v_day_no,v_week,round(v_eff,4),v_gains,v_levelups,v_condition,v_day_role
  );

  update public.player_daily_activity
  set effects_applied_at=now(),effect_summary=jsonb_build_object('camp_booking_id',v_booking.id,'program_id',v_program.id,'day_role',v_day_role,'development_gains',v_gains,'raw_development_gains',v_raw_gains,'level_ups',v_levelups,'condition_changes',v_condition),updated_at=now()
  where player_id=p_player_id and season=p_season and month=p_month and day=p_day;

  if v_booking.status='booked' then
    update public.player_training_camp_bookings set status='active',started_at=coalesce(started_at,now()),updated_at=now() where id=v_booking.id;
  end if;

  if v_abs=v_booking.end_absolute_day then
    update public.player_training_camp_bookings set status='completed',completed_at=now(),updated_at=now() where id=v_booking.id;
    perform public.emit_notification_v1((select owner_user_id from public.players where id=p_player_id),p_player_id,'training.camp.completed','Training camp completed',format('%s in %s is complete. Your camp development has been applied.',v_program.name,v_location.city),'/game/training',jsonb_build_object('booking_id',v_booking.id,'program_id',v_program.id,'camp_name',v_program.name,'city',v_location.city),'training-camp-completed:'||v_booking.id::text);
  end if;

  return jsonb_build_object(
    'status','completed','activity_type','training_camp','booking_id',v_booking.id,'program_id',v_program.id,'camp_name',v_program.name,
    'camp_day_number',v_day_no,'camp_week',v_week,'day_role',v_day_role,'efficiency',round(v_eff,4),
    'development_gains',v_gains,'raw_development_gains',v_raw_gains,'level_ups',v_levelups,'condition_changes',v_condition
  );
end;
$function$;