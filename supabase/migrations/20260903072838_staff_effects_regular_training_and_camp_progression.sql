create or replace function public.apply_player_development_progress_v1(p_player_id uuid,p_source text,p_gains jsonb)
returns jsonb language plpgsql security definer set search_path=public as $$
declare
  s public.player_skills%rowtype; pr public.player_training_progress%rowtype; r record;
  v_level_ups jsonb:='{}'::jsonb; v_gain numeric; v_staff jsonb; v_tech numeric:=1; v_phys numeric:=1;
begin
  select * into s from public.player_skills where player_id=p_player_id for update;
  if not found then raise exception 'Player skills are unavailable.'; end if;
  insert into public.player_training_progress(player_id) values(p_player_id) on conflict(player_id) do nothing;
  select * into pr from public.player_training_progress where player_id=p_player_id for update;
  if p_source='regular_training' then
    v_staff:=public.get_player_staff_effects_v1(p_player_id);
    v_tech:=coalesce((v_staff->>'technical_training_multiplier')::numeric,1);
    v_phys:=coalesce((v_staff->>'physical_training_multiplier')::numeric,1);
  end if;

  v_gain:=coalesce((p_gains->>'serve')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.serve,pr.serve,v_gain); pr.serve:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('serve',r.levels_gained); end if; s.serve:=r.value_out;
  v_gain:=coalesce((p_gains->>'forehand')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.forehand,pr.forehand,v_gain); pr.forehand:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('forehand',r.levels_gained); end if; s.forehand:=r.value_out;
  v_gain:=coalesce((p_gains->>'backhand')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.backhand,pr.backhand,v_gain); pr.backhand:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('backhand',r.levels_gained); end if; s.backhand:=r.value_out;
  v_gain:=coalesce((p_gains->>'return_skill')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.return_skill,pr.return_skill,v_gain); pr.return_skill:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('return_skill',r.levels_gained); end if; s.return_skill:=r.value_out;
  v_gain:=coalesce((p_gains->>'volley')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.volley,pr.volley,v_gain); pr.volley:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('volley',r.levels_gained); end if; s.volley:=r.value_out;
  v_gain:=coalesce((p_gains->>'slice')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.slice,pr.slice,v_gain); pr.slice:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('slice',r.levels_gained); end if; s.slice:=r.value_out;
  v_gain:=coalesce((p_gains->>'drop_shot')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.drop_shot,pr.drop_shot,v_gain); pr.drop_shot:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('drop_shot',r.levels_gained); end if; s.drop_shot:=r.value_out;
  v_gain:=coalesce((p_gains->>'lob')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.lob,pr.lob,v_gain); pr.lob:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('lob',r.levels_gained); end if; s.lob:=r.value_out;
  v_gain:=coalesce((p_gains->>'smash')::numeric,0)*v_tech; select * into r from public.training_apply_progress_v1(s.smash,pr.smash,v_gain); pr.smash:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('smash',r.levels_gained); end if; s.smash:=r.value_out;
  v_gain:=coalesce((p_gains->>'fitness')::numeric,0)*v_phys; select * into r from public.training_apply_progress_v1(s.fitness,pr.fitness,v_gain); pr.fitness:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('fitness',r.levels_gained); end if; s.fitness:=r.value_out;
  v_gain:=coalesce((p_gains->>'stamina')::numeric,0)*v_phys; select * into r from public.training_apply_progress_v1(s.stamina,pr.stamina,v_gain); pr.stamina:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('stamina',r.levels_gained); end if; s.stamina:=r.value_out;
  v_gain:=coalesce((p_gains->>'recovery')::numeric,0)*v_phys; select * into r from public.training_apply_progress_v1(s.recovery,pr.recovery,v_gain); pr.recovery:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('recovery',r.levels_gained); end if; s.recovery:=r.value_out;
  v_gain:=coalesce((p_gains->>'movement')::numeric,0)*v_phys; select * into r from public.training_apply_progress_v1(s.movement,pr.movement,v_gain); pr.movement:=r.progress_out; if r.levels_gained>0 then v_level_ups:=v_level_ups||jsonb_build_object('movement',r.levels_gained); end if; s.movement:=r.value_out;

  update public.player_training_progress set serve=pr.serve,forehand=pr.forehand,backhand=pr.backhand,return_skill=pr.return_skill,volley=pr.volley,slice=pr.slice,drop_shot=pr.drop_shot,lob=pr.lob,smash=pr.smash,fitness=pr.fitness,stamina=pr.stamina,recovery=pr.recovery,movement=pr.movement,updated_at=now() where player_id=p_player_id;
  update public.player_skills set serve=s.serve,forehand=s.forehand,backhand=s.backhand,return_skill=s.return_skill,volley=s.volley,slice=s.slice,drop_shot=s.drop_shot,lob=s.lob,smash=s.smash,fitness=s.fitness,stamina=s.stamina,recovery=s.recovery,movement=s.movement,updated_at=now() where player_id=p_player_id;
  return jsonb_build_object('source',p_source,'level_ups',v_level_ups,'technical_multiplier',v_tech,'physical_multiplier',v_phys);
end;
$$;

create or replace function public.apply_regular_training_staff_session_v1()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_effects jsonb; v_tech numeric; v_phys numeric; v_red numeric; v_rec numeric; v_morale numeric; v_focus numeric; k text; val numeric; scaled jsonb:='{}'::jsonb; delta integer; extra integer;
begin
  v_effects:=public.get_player_staff_effects_v1(new.player_id);
  v_tech:=coalesce((v_effects->>'technical_training_multiplier')::numeric,1);
  v_phys:=coalesce((v_effects->>'physical_training_multiplier')::numeric,1);
  if new.session_role='planned_training' then
    for k,val in select key,value::numeric from jsonb_each_text(coalesce(new.development_gains,'{}'::jsonb)) loop
      if k in ('serve','forehand','backhand','return_skill','volley','slice','drop_shot','lob','smash') then scaled:=scaled||jsonb_build_object(k,round(val*v_tech,4));
      elsif k in ('fitness','stamina','recovery','movement') then scaled:=scaled||jsonb_build_object(k,round(val*v_phys,4));
      else scaled:=scaled||jsonb_build_object(k,val); end if;
    end loop;
    new.development_gains:=scaled;
    v_red:=coalesce((v_effects->>'training_fatigue_reduction')::numeric,0);
    delta:=greatest(0,new.fatigue_after-new.fatigue_before); extra:=round(delta*v_red);
    if extra>0 then new.fatigue_after:=greatest(new.fatigue_before,new.fatigue_after-extra); update public.player_skills set fatigue=new.fatigue_after where player_id=new.player_id; end if;
  else
    v_rec:=coalesce((v_effects->>'recovery_multiplier')::numeric,1);
    delta:=greatest(0,new.fatigue_before-new.fatigue_after); extra:=round(delta*(v_rec-1));
    if extra>0 then new.fatigue_after:=greatest(0,new.fatigue_after-extra); update public.player_skills set fatigue=new.fatigue_after where player_id=new.player_id; end if;
    v_morale:=coalesce((v_effects->>'morale_recovery_multiplier')::numeric,1); v_focus:=coalesce((v_effects->>'focus_recovery_multiplier')::numeric,1);
    if v_morale>=1.08 then new.morale_after:=least(100,new.morale_after+1); update public.player_skills set morale=new.morale_after where player_id=new.player_id; end if;
    if v_focus>=1.08 then new.focus_after:=least(100,new.focus_after+1); update public.player_skills set focus=new.focus_after where player_id=new.player_id; end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_regular_training_staff_effects on public.player_training_sessions;
create trigger trg_regular_training_staff_effects before insert on public.player_training_sessions for each row execute function public.apply_regular_training_staff_session_v1();

create or replace function public.training_apply_effective_progress_v1(p_value smallint,p_progress numeric,p_effective_gain numeric)
returns table(value_out smallint,progress_out numeric,levels_gained integer) language plpgsql immutable set search_path=public as $$
declare v_total numeric; v_possible integer;
begin
  v_total:=greatest(0,coalesce(p_progress,0)+greatest(0,coalesce(p_effective_gain,0)));
  if p_value>=100 then value_out:=100;progress_out:=0;levels_gained:=0;return next;return; end if;
  v_possible:=least(floor(v_total)::integer,100-p_value); value_out:=(p_value+v_possible)::smallint; levels_gained:=v_possible;
  if value_out>=100 then progress_out:=0; else progress_out:=round(v_total-v_possible,4); end if;
  return next;
end;
$$;

create or replace function public.apply_player_effective_bonus_progress_v1(p_player_id uuid,p_gains jsonb)
returns jsonb language plpgsql security definer set search_path=public as $$
declare s public.player_skills%rowtype; pr public.player_training_progress%rowtype; r record; k text; g numeric; levels jsonb:='{}'::jsonb;
begin
  select * into s from public.player_skills where player_id=p_player_id for update;
  insert into public.player_training_progress(player_id) values(p_player_id) on conflict(player_id) do nothing;
  select * into pr from public.player_training_progress where player_id=p_player_id for update;
  foreach k in array array['serve','forehand','backhand','return_skill','volley','slice','drop_shot','lob','smash','fitness','stamina','recovery','movement'] loop
    g:=coalesce((p_gains->>k)::numeric,0); if g<=0 then continue; end if;
    if k='serve' then select * into r from public.training_apply_effective_progress_v1(s.serve,pr.serve,g);s.serve:=r.value_out;pr.serve:=r.progress_out;
    elsif k='forehand' then select * into r from public.training_apply_effective_progress_v1(s.forehand,pr.forehand,g);s.forehand:=r.value_out;pr.forehand:=r.progress_out;
    elsif k='backhand' then select * into r from public.training_apply_effective_progress_v1(s.backhand,pr.backhand,g);s.backhand:=r.value_out;pr.backhand:=r.progress_out;
    elsif k='return_skill' then select * into r from public.training_apply_effective_progress_v1(s.return_skill,pr.return_skill,g);s.return_skill:=r.value_out;pr.return_skill:=r.progress_out;
    elsif k='volley' then select * into r from public.training_apply_effective_progress_v1(s.volley,pr.volley,g);s.volley:=r.value_out;pr.volley:=r.progress_out;
    elsif k='slice' then select * into r from public.training_apply_effective_progress_v1(s.slice,pr.slice,g);s.slice:=r.value_out;pr.slice:=r.progress_out;
    elsif k='drop_shot' then select * into r from public.training_apply_effective_progress_v1(s.drop_shot,pr.drop_shot,g);s.drop_shot:=r.value_out;pr.drop_shot:=r.progress_out;
    elsif k='lob' then select * into r from public.training_apply_effective_progress_v1(s.lob,pr.lob,g);s.lob:=r.value_out;pr.lob:=r.progress_out;
    elsif k='smash' then select * into r from public.training_apply_effective_progress_v1(s.smash,pr.smash,g);s.smash:=r.value_out;pr.smash:=r.progress_out;
    elsif k='fitness' then select * into r from public.training_apply_effective_progress_v1(s.fitness,pr.fitness,g);s.fitness:=r.value_out;pr.fitness:=r.progress_out;
    elsif k='stamina' then select * into r from public.training_apply_effective_progress_v1(s.stamina,pr.stamina,g);s.stamina:=r.value_out;pr.stamina:=r.progress_out;
    elsif k='recovery' then select * into r from public.training_apply_effective_progress_v1(s.recovery,pr.recovery,g);s.recovery:=r.value_out;pr.recovery:=r.progress_out;
    elsif k='movement' then select * into r from public.training_apply_effective_progress_v1(s.movement,pr.movement,g);s.movement:=r.value_out;pr.movement:=r.progress_out; end if;
    if r.levels_gained>0 then levels:=levels||jsonb_build_object(k,r.levels_gained); end if;
  end loop;
  update public.player_training_progress set serve=pr.serve,forehand=pr.forehand,backhand=pr.backhand,return_skill=pr.return_skill,volley=pr.volley,slice=pr.slice,drop_shot=pr.drop_shot,lob=pr.lob,smash=pr.smash,fitness=pr.fitness,stamina=pr.stamina,recovery=pr.recovery,movement=pr.movement,updated_at=now() where player_id=p_player_id;
  update public.player_skills set serve=s.serve,forehand=s.forehand,backhand=s.backhand,return_skill=s.return_skill,volley=s.volley,slice=s.slice,drop_shot=s.drop_shot,lob=s.lob,smash=s.smash,fitness=s.fitness,stamina=s.stamina,recovery=s.recovery,movement=s.movement,updated_at=now() where player_id=p_player_id;
  return jsonb_build_object('level_ups',levels);
end;
$$;

create or replace function public.apply_training_camp_staff_effects_v1()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_effects jsonb; v_category text; v_mult numeric:=1; v_red numeric; v_rec numeric; v_bonus jsonb:='{}'::jsonb; v_result jsonb; k text; val numeric; extra numeric; merged jsonb:=coalesce(new.development_gains,'{}'::jsonb); delta integer; add_recovery integer; cond jsonb:=coalesce(new.condition_changes,'{}'::jsonb); fb integer; fa integer; ma integer; fo integer;
begin
  select p.category into v_category from public.player_training_camp_bookings b join public.training_camp_programs p on p.id=b.program_id where b.id=new.booking_id;
  v_effects:=public.get_player_staff_effects_v1(new.player_id);
  if new.day_role='development' then
    if v_category='tennis_skills' then v_mult:=coalesce((v_effects->>'technical_camp_multiplier')::numeric,1);
    elsif v_category='physical' then v_mult:=coalesce((v_effects->>'physical_camp_multiplier')::numeric,1); end if;
    if v_mult>1 then
      for k,val in select key,value::numeric from jsonb_each_text(coalesce(new.development_gains,'{}'::jsonb)) loop
        extra:=round(val*(v_mult-1),4); if extra>0 then v_bonus:=v_bonus||jsonb_build_object(k,extra); merged:=merged||jsonb_build_object(k,round(val+extra,4)); end if;
      end loop;
      v_result:=public.apply_player_effective_bonus_progress_v1(new.player_id,v_bonus);
      new.level_ups:=coalesce(new.level_ups,'{}'::jsonb)||coalesce(v_result->'level_ups','{}'::jsonb); new.development_gains:=merged;
    end if;
    fb:=coalesce((cond->>'fatigue_before')::integer,0); fa:=coalesce((cond->>'fatigue_after')::integer,fb); delta:=greatest(0,fa-fb);
    v_red:=coalesce((v_effects->>'training_fatigue_reduction')::numeric,0);
    if delta>0 and v_red>0 then fa:=greatest(fb,fa-round(delta*v_red)); cond:=jsonb_set(cond,'{fatigue_after}',to_jsonb(fa)); update public.player_skills set fatigue=fa where player_id=new.player_id; end if;
  else
    fb:=coalesce((cond->>'fatigue_before')::integer,0); fa:=coalesce((cond->>'fatigue_after')::integer,fb); delta:=greatest(0,fb-fa);
    v_rec:=coalesce((v_effects->>'recovery_multiplier')::numeric,1); add_recovery:=round(delta*(v_rec-1));
    if add_recovery>0 then fa:=greatest(0,fa-add_recovery); cond:=jsonb_set(cond,'{fatigue_after}',to_jsonb(fa)); update public.player_skills set fatigue=fa where player_id=new.player_id; end if;
    ma:=coalesce((cond->>'morale_after')::integer,50); if coalesce((v_effects->>'morale_recovery_multiplier')::numeric,1)>=1.08 then ma:=least(100,ma+1); cond:=jsonb_set(cond,'{morale_after}',to_jsonb(ma)); update public.player_skills set morale=ma where player_id=new.player_id; end if;
    fo:=coalesce((cond->>'focus_after')::integer,50); if coalesce((v_effects->>'focus_recovery_multiplier')::numeric,1)>=1.08 then fo:=least(100,fo+1); cond:=jsonb_set(cond,'{focus_after}',to_jsonb(fo)); update public.player_skills set focus=fo where player_id=new.player_id; end if;
  end if;
  new.condition_changes:=cond;
  return new;
end;
$$;

drop trigger if exists trg_training_camp_staff_effects on public.player_training_camp_days;
create trigger trg_training_camp_staff_effects before insert on public.player_training_camp_days for each row execute function public.apply_training_camp_staff_effects_v1();