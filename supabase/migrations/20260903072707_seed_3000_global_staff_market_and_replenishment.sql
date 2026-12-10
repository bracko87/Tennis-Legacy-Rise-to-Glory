create table if not exists public.staff_generation_state (
  role text primary key,
  next_local_serial integer not null,
  updated_at timestamptz not null default now(),
  check (role in ('head_coach','fitness_coach','physiotherapist','sports_psychologist','performance_analyst','agent_manager')),
  check (next_local_serial>0)
);

create or replace function public.staff_role_prefix_v1(p_role text)
returns integer language sql immutable set search_path=public as $$
  select case p_role when 'head_coach' then 1 when 'fitness_coach' then 2 when 'physiotherapist' then 3 when 'sports_psychologist' then 4 when 'performance_analyst' then 5 when 'agent_manager' then 6 else 9 end;
$$;

create or replace function public.staff_attr_v1(p_rating integer,p_seed integer,p_offset integer)
returns integer language sql immutable set search_path=public as $$
  select greatest(40,least(100,p_rating + (mod(abs(p_seed*13+p_offset*17),13)-6)));
$$;

create or replace function public.create_staff_candidate_v1(p_role text,p_local_serial integer)
returns uuid language plpgsql security definer set search_path=public as $$
declare
  v_prefix integer:=public.staff_role_prefix_v1(p_role);
  v_market_serial bigint:=v_prefix::bigint*1000000+p_local_serial;
  v_weight_pos integer;
  v_total_weight integer;
  v_country text;
  np public.ai_name_pools%rowtype;
  v_gender text;
  v_first text;
  v_last text;
  v_role_offset integer:=v_prefix*11;
  v_q integer;
  v_rating integer;
  v_tier text;
  v_specialty text;
  v_attrs jsonb;
  v_salary numeric;
  v_role_mult numeric;
  v_sign integer;
  v_req integer;
  v_id uuid;
  v_firsts text[];
  v_fi integer; v_si integer;
begin
  if p_role not in ('head_coach','fitness_coach','physiotherapist','sports_psychologist','performance_analyst','agent_manager') then raise exception 'Invalid staff role.'; end if;
  select sum(d.players_per_world)::integer into v_total_weight from public.ai_country_distribution d join public.ai_name_pools n on n.country_code=d.country_code and n.is_active;
  v_weight_pos:=mod(p_local_serial+v_role_offset-1,v_total_weight)+1;
  with weights as (
    select d.country_code,d.players_per_world,
      sum(d.players_per_world) over(order by d.country_code) hi,
      sum(d.players_per_world) over(order by d.country_code)-d.players_per_world+1 lo
    from public.ai_country_distribution d join public.ai_name_pools n on n.country_code=d.country_code and n.is_active
  ) select country_code into v_country from weights where v_weight_pos between lo and hi limit 1;
  select * into np from public.ai_name_pools where country_code=v_country;
  v_gender:=case when mod(p_local_serial+v_role_offset,2)=0 then 'female' else 'male' end;
  v_firsts:=case when v_gender='female' then np.female_first_names else np.male_first_names end;
  v_fi:=mod(p_local_serial+v_role_offset*3-1,cardinality(v_firsts))+1;
  v_si:=mod(((p_local_serial-1)/greatest(1,cardinality(v_firsts)))+v_role_offset-1,cardinality(np.surnames))+1;
  v_first:=v_firsts[v_fi]; v_last:=np.surnames[v_si];

  v_q:=mod((p_local_serial-1)*37+v_role_offset,100);
  if v_q<20 then v_tier:='developing'; v_rating:=40+mod(p_local_serial*7+v_role_offset,15);
  elsif v_q<55 then v_tier:='professional'; v_rating:=55+mod(p_local_serial*7+v_role_offset,15);
  elsif v_q<85 then v_tier:='advanced'; v_rating:=70+mod(p_local_serial*7+v_role_offset,15);
  elsif v_q<97 then v_tier:='elite'; v_rating:=85+mod(p_local_serial*7+v_role_offset,10);
  else v_tier:='world_class'; v_rating:=95+mod(p_local_serial*7+v_role_offset,6); end if;

  if p_role='head_coach' then
    v_specialty:=(array['Clay Development','Hard Court Development','Grass Development','Technical Development','Match Preparation','Serve & Volley'])[mod(p_local_serial+v_role_offset-1,6)+1];
    v_attrs:=jsonb_build_object('technical_coaching',public.staff_attr_v1(v_rating,p_local_serial,1),'tactical_knowledge',public.staff_attr_v1(v_rating,p_local_serial,2),'player_development',public.staff_attr_v1(v_rating,p_local_serial,3),'motivation',public.staff_attr_v1(v_rating,p_local_serial,4));
    v_role_mult:=1.15;
  elsif p_role='fitness_coach' then
    v_specialty:=(array['Stamina Specialist','Movement Specialist','Recovery Specialist','Conditioning','Workload Management'])[mod(p_local_serial+v_role_offset-1,5)+1];
    v_attrs:=jsonb_build_object('conditioning',public.staff_attr_v1(v_rating,p_local_serial,5),'physical_development',public.staff_attr_v1(v_rating,p_local_serial,6),'workload_management',public.staff_attr_v1(v_rating,p_local_serial,7),'recovery_knowledge',public.staff_attr_v1(v_rating,p_local_serial,8));
    v_role_mult:=1.00;
  elsif p_role='physiotherapist' then
    v_specialty:=(array['Injury Prevention','Fatigue Recovery','Rehabilitation','Treatment'])[mod(p_local_serial+v_role_offset-1,4)+1];
    v_attrs:=jsonb_build_object('recovery',public.staff_attr_v1(v_rating,p_local_serial,9),'injury_prevention',public.staff_attr_v1(v_rating,p_local_serial,10),'rehabilitation',public.staff_attr_v1(v_rating,p_local_serial,11),'treatment',public.staff_attr_v1(v_rating,p_local_serial,12));
    v_role_mult:=1.00;
  elsif p_role='sports_psychologist' then
    v_specialty:=(array['Confidence','Pressure Matches','Morale Recovery','Focus'])[mod(p_local_serial+v_role_offset-1,4)+1];
    v_attrs:=jsonb_build_object('morale',public.staff_attr_v1(v_rating,p_local_serial,13),'confidence',public.staff_attr_v1(v_rating,p_local_serial,14),'focus',public.staff_attr_v1(v_rating,p_local_serial,15),'pressure_management',public.staff_attr_v1(v_rating,p_local_serial,16));
    v_role_mult:=0.90;
  elsif p_role='performance_analyst' then
    v_specialty:=(array['Opponent Analysis','Tactical Analysis','Match Preparation','Scouting'])[mod(p_local_serial+v_role_offset-1,4)+1];
    v_attrs:=jsonb_build_object('opponent_analysis',public.staff_attr_v1(v_rating,p_local_serial,17),'tactical_analysis',public.staff_attr_v1(v_rating,p_local_serial,18),'match_preparation',public.staff_attr_v1(v_rating,p_local_serial,19),'scouting',public.staff_attr_v1(v_rating,p_local_serial,20));
    v_role_mult:=0.85;
  else
    v_specialty:=(array['Negotiation','Sponsorship Network','Commercial Reputation','Career Management'])[mod(p_local_serial+v_role_offset-1,4)+1];
    v_attrs:=jsonb_build_object('negotiation',public.staff_attr_v1(v_rating,p_local_serial,21),'sponsorship_network',public.staff_attr_v1(v_rating,p_local_serial,22),'commercial_reputation',public.staff_attr_v1(v_rating,p_local_serial,23),'career_management',public.staff_attr_v1(v_rating,p_local_serial,24));
    v_role_mult:=0.80;
  end if;

  v_salary:=case v_tier
    when 'developing' then 300+(v_rating-40)*30
    when 'professional' then 700+(v_rating-55)*50
    when 'advanced' then 1400+(v_rating-70)*110
    when 'elite' then 3000+(v_rating-85)*330
    else 6000+(v_rating-95)*1200 end;
  v_salary:=round((v_salary*v_role_mult)/10.0)*10;
  v_sign:=round((v_salary*(case v_tier when 'developing' then 2 when 'professional' then 3 when 'advanced' then 4 when 'elite' then 4 else 5 end))/100.0)*100;
  v_req:=case v_tier when 'advanced' then 500 when 'elite' then 200 when 'world_class' then 50 else null end;

  insert into public.staff_members(market_serial,role,gender,first_name,last_name,country_code,overall_rating,quality_tier,specialty,attributes,base_weekly_salary,signing_fee,required_rank_position)
  values(v_market_serial,p_role,v_gender,v_first,v_last,v_country,v_rating,v_tier,v_specialty,v_attrs,v_salary::integer,v_sign,v_req)
  on conflict(market_serial) do update set updated_at=public.staff_members.updated_at
  returning id into v_id;
  return v_id;
end;
$$;

do $$
declare r text; i integer;
begin
  foreach r in array array['head_coach','fitness_coach','physiotherapist','sports_psychologist','performance_analyst','agent_manager'] loop
    for i in 1..500 loop perform public.create_staff_candidate_v1(r,i); end loop;
    insert into public.staff_generation_state(role,next_local_serial) values(r,501)
    on conflict(role) do update set next_local_serial=greatest(public.staff_generation_state.next_local_serial,501),updated_at=now();
  end loop;
end $$;

create or replace function public.replenish_staff_market_v1(p_min_available integer default 200,p_target_available integer default 250)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r text; v_available integer; v_need integer; v_serial integer; v_generated integer:=0;
begin
  foreach r in array array['head_coach','fitness_coach','physiotherapist','sports_psychologist','performance_analyst','agent_manager'] loop
    select count(*) into v_available from public.staff_members where role=r and status='available';
    if v_available<p_min_available then
      v_need:=p_target_available-v_available;
      select next_local_serial into v_serial from public.staff_generation_state where role=r for update;
      for i in 1..v_need loop perform public.create_staff_candidate_v1(r,v_serial); v_serial:=v_serial+1; v_generated:=v_generated+1; end loop;
      update public.staff_generation_state set next_local_serial=v_serial,updated_at=now() where role=r;
    end if;
  end loop;
  return jsonb_build_object('status','processed','generated',v_generated,'minimum',p_min_available,'target',p_target_available);
end;
$$;

create extension if not exists pg_cron;
do $$ declare j record; begin
  for j in select jobid from cron.job where jobname='tennis_legacy_staff_market_maintenance' loop perform cron.unschedule(j.jobid); end loop;
end $$;
select cron.schedule('tennis_legacy_staff_market_maintenance','17 * * * *',$cron$select public.process_staff_contract_expiry_v1(); select public.replenish_staff_market_v1();$cron$);