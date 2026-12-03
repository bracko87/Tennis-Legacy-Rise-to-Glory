create table if not exists public.player_training_camp_staff (
  booking_id uuid not null references public.player_training_camp_bookings(id) on delete cascade,
  contract_id uuid not null references public.player_staff_contracts(id) on delete restrict,
  staff_id uuid not null references public.staff_members(id) on delete restrict,
  role text not null,
  travel_cost integer not null default 0,
  accommodation_cost integer not null default 0,
  total_cost integer not null default 0,
  created_at timestamptz not null default now(),
  primary key(booking_id,contract_id),
  check (travel_cost>=0 and accommodation_cost>=0 and total_cost=travel_cost+accommodation_cost)
);
alter table public.player_training_camp_staff enable row level security;
revoke all on public.player_training_camp_staff from anon,authenticated;

create or replace function public.quote_training_camp_v3(p_program_id uuid,p_start_season integer,p_start_week smallint,p_duration_weeks smallint,p_accommodation_slug text default 'standard-3-star',p_staff_contract_ids uuid[] default '{}'::uuid[])
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_base jsonb; v_player uuid; v_count integer; v_travel_each integer; v_hotel_total integer; v_staff_travel integer; v_staff_hotel integer; v_staff_total integer; v_staff jsonb; v_invalid integer;
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  select id into v_player from public.players where owner_user_id=auth.uid() and player_type='human';
  if v_player is null then raise exception 'Player not found.'; end if;
  v_base:=public.quote_training_camp_v2(p_program_id,p_start_season,p_start_week,p_duration_weeks,p_accommodation_slug);
  select count(*) into v_count from unnest(coalesce(p_staff_contract_ids,'{}'::uuid[])) x;
  select count(*) into v_invalid from unnest(coalesce(p_staff_contract_ids,'{}'::uuid[])) x
    left join public.player_staff_contracts c on c.id=x and c.player_id=v_player and c.status='active'
    where c.id is null;
  if v_invalid>0 then raise exception 'One or more selected staff contracts are unavailable.'; end if;
  if v_count>6 then raise exception 'A maximum of six staff members can travel.'; end if;
  v_travel_each:=(v_base->>'travel_cost')::integer;
  v_hotel_total:=(v_base->'accommodation'->>'total')::integer;
  v_staff_travel:=v_travel_each*v_count;
  v_staff_hotel:=v_hotel_total*v_count;
  v_staff_total:=v_staff_travel+v_staff_hotel;
  select coalesce(jsonb_agg(jsonb_build_object('contract_id',c.id,'staff_id',s.id,'role',c.role,'role_label',public.staff_role_label_v1(c.role),'first_name',s.first_name,'last_name',s.last_name,'country_code',s.country_code,'travel_cost',v_travel_each,'accommodation_cost',v_hotel_total,'total_cost',v_travel_each+v_hotel_total) order by c.role),'[]'::jsonb)
  into v_staff from unnest(coalesce(p_staff_contract_ids,'{}'::uuid[])) x join public.player_staff_contracts c on c.id=x join public.staff_members s on s.id=c.staff_id;
  return v_base || jsonb_build_object('staff_count',v_count,'staff_travel_cost',v_staff_travel,'staff_accommodation_cost',v_staff_hotel,'staff_cost',v_staff_total,'staff',v_staff,'grand_total',(v_base->>'grand_total')::integer+v_staff_total);
end;
$$;

create or replace function public.book_training_camp_v3(p_program_id uuid,p_start_season integer,p_start_week smallint,p_duration_weeks smallint,p_accommodation_slug text default 'standard-3-star',p_staff_contract_ids uuid[] default '{}'::uuid[])
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_quote jsonb; v_base jsonb; v_booking uuid; v_player uuid; r record;
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  select id into v_player from public.players where owner_user_id=auth.uid() and player_type='human';
  v_quote:=public.quote_training_camp_v3(p_program_id,p_start_season,p_start_week,p_duration_weeks,p_accommodation_slug,p_staff_contract_ids);
  v_base:=public.book_training_camp_v2(p_program_id,p_start_season,p_start_week,p_duration_weeks,p_accommodation_slug);
  v_booking:=(v_base->>'booking_id')::uuid;
  update public.player_training_camp_bookings set
    staff_count=(v_quote->>'staff_count')::smallint,
    staff_travel_cost=(v_quote->>'staff_travel_cost')::integer,
    staff_accommodation_cost=(v_quote->>'staff_accommodation_cost')::integer,
    staff_total_cost=(v_quote->>'staff_cost')::integer,
    total_cost=(v_quote->>'grand_total')::integer,
    updated_at=now()
  where id=v_booking and player_id=v_player;
  for r in select c.id contract_id,c.staff_id,c.role from unnest(coalesce(p_staff_contract_ids,'{}'::uuid[])) x join public.player_staff_contracts c on c.id=x where c.player_id=v_player and c.status='active' loop
    insert into public.player_training_camp_staff(booking_id,contract_id,staff_id,role,travel_cost,accommodation_cost,total_cost)
    values(v_booking,r.contract_id,r.staff_id,r.role,(v_quote->'travel'->>'cost')::integer,(v_quote->'accommodation'->>'total')::integer,(v_quote->'travel'->>'cost')::integer+(v_quote->'accommodation'->>'total')::integer);
  end loop;
  return v_base || jsonb_build_object('total_cost',(v_quote->>'grand_total')::integer,'quote',v_quote);
end;
$$;

grant execute on function public.quote_training_camp_v3(uuid,integer,smallint,smallint,text,uuid[]) to authenticated;
grant execute on function public.book_training_camp_v3(uuid,integer,smallint,smallint,text,uuid[]) to authenticated;

create or replace function public.apply_training_camp_staff_effects_v1()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_effects jsonb; v_category text; v_mult numeric:=1; v_red numeric:=0; v_rec numeric:=1; v_bonus jsonb:='{}'::jsonb; v_result jsonb; k text; val numeric; extra numeric; merged jsonb:=coalesce(new.development_gains,'{}'::jsonb); delta integer; add_recovery integer; cond jsonb:=coalesce(new.condition_changes,'{}'::jsonb); fb integer; fa integer; ma integer; fo integer; v_head boolean; v_fit boolean; v_physio boolean; v_psych boolean;
begin
  select p.category into v_category from public.player_training_camp_bookings b join public.training_camp_programs p on p.id=b.program_id where b.id=new.booking_id;
  select exists(select 1 from public.player_training_camp_staff where booking_id=new.booking_id and role='head_coach'),exists(select 1 from public.player_training_camp_staff where booking_id=new.booking_id and role='fitness_coach'),exists(select 1 from public.player_training_camp_staff where booking_id=new.booking_id and role='physiotherapist'),exists(select 1 from public.player_training_camp_staff where booking_id=new.booking_id and role='sports_psychologist') into v_head,v_fit,v_physio,v_psych;
  v_effects:=public.get_player_staff_effects_v1(new.player_id);
  if new.day_role='development' then
    if v_category='tennis_skills' and v_head then v_mult:=coalesce((v_effects->>'technical_camp_multiplier')::numeric,1);
    elsif v_category='physical' and v_fit then v_mult:=coalesce((v_effects->>'physical_camp_multiplier')::numeric,1); end if;
    if v_mult>1 then
      for k,val in select key,value::numeric from jsonb_each_text(coalesce(new.development_gains,'{}'::jsonb)) loop extra:=round(val*(v_mult-1),4); if extra>0 then v_bonus:=v_bonus||jsonb_build_object(k,extra); merged:=merged||jsonb_build_object(k,round(val+extra,4)); end if; end loop;
      v_result:=public.apply_player_effective_bonus_progress_v1(new.player_id,v_bonus); new.level_ups:=coalesce(new.level_ups,'{}'::jsonb)||coalesce(v_result->'level_ups','{}'::jsonb); new.development_gains:=merged;
    end if;
    if v_fit then v_red:=coalesce((v_effects->>'training_fatigue_reduction')::numeric,0); end if;
    fb:=coalesce((cond->>'fatigue_before')::integer,0);fa:=coalesce((cond->>'fatigue_after')::integer,fb);delta:=greatest(0,fa-fb);
    if delta>0 and v_red>0 then fa:=greatest(fb,fa-round(delta*v_red));cond:=jsonb_set(cond,'{fatigue_after}',to_jsonb(fa));update public.player_skills set fatigue=fa where player_id=new.player_id;end if;
  else
    fb:=coalesce((cond->>'fatigue_before')::integer,0);fa:=coalesce((cond->>'fatigue_after')::integer,fb);delta:=greatest(0,fb-fa);
    if v_physio then v_rec:=coalesce((v_effects->>'recovery_multiplier')::numeric,1); end if;add_recovery:=round(delta*(v_rec-1));
    if add_recovery>0 then fa:=greatest(0,fa-add_recovery);cond:=jsonb_set(cond,'{fatigue_after}',to_jsonb(fa));update public.player_skills set fatigue=fa where player_id=new.player_id;end if;
    if v_psych then
      ma:=coalesce((cond->>'morale_after')::integer,50);if coalesce((v_effects->>'morale_recovery_multiplier')::numeric,1)>=1.08 then ma:=least(100,ma+1);cond:=jsonb_set(cond,'{morale_after}',to_jsonb(ma));update public.player_skills set morale=ma where player_id=new.player_id;end if;
      fo:=coalesce((cond->>'focus_after')::integer,50);if coalesce((v_effects->>'focus_recovery_multiplier')::numeric,1)>=1.08 then fo:=least(100,fo+1);cond:=jsonb_set(cond,'{focus_after}',to_jsonb(fo));update public.player_skills set focus=fo where player_id=new.player_id;end if;
    end if;
  end if;
  new.condition_changes:=cond;return new;
end;
$$;