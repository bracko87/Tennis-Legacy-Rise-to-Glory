create or replace function public.get_staff_dashboard_v1()
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare v_player uuid; v_abs integer; v_contracts jsonb; v_fin jsonb; v_count integer; v_weekly integer; v_exp integer; v_rank bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  select id into v_player from public.players where owner_user_id=auth.uid() and player_type='human';
  if v_player is null then raise exception 'Player not found.'; end if;
  v_rank:=public.player_current_rank_position_v1(v_player);
  select public.game_day_absolute_v1(d.season,d.month,d.day) into v_abs from public.get_current_game_day_internal_v1() d;
  select coalesce(jsonb_agg(jsonb_build_object(
    'contract_id',c.id,'role',c.role,'role_label',public.staff_role_label_v1(c.role),'start_absolute_day',c.start_absolute_day,'end_absolute_day',c.end_absolute_day,
    'duration_weeks',c.duration_weeks,'weekly_salary',c.weekly_salary,'signing_fee',c.signing_fee,'status',c.status,'finance_status',c.finance_status,
    'weeks_remaining',greatest(0,ceil((c.end_absolute_day-v_abs+1)::numeric/7)::integer),
    'staff',jsonb_build_object('id',s.id,'first_name',s.first_name,'last_name',s.last_name,'country_code',s.country_code,'overall_rating',s.overall_rating,
      'quality_tier',s.quality_tier,'quality_label',public.staff_quality_label_v1(s.quality_tier),'specialty',s.specialty,'attributes',s.attributes,
      'base_weekly_salary',s.base_weekly_salary,'signing_fee',s.signing_fee,'required_rank_position',s.required_rank_position)
  ) order by c.role),'[]'::jsonb),count(*),coalesce(sum(c.weekly_salary),0),count(*) filter(where c.end_absolute_day-v_abs<=28)
  into v_contracts,v_count,v_weekly,v_exp
  from public.player_staff_contracts c join public.staff_members s on s.id=c.staff_id
  where c.player_id=v_player and c.status='active';
  select jsonb_build_object('is_live',coalesce(f.is_live,false),'balance',f.balance,'currency',coalesce(f.currency,'USD')) into v_fin from public.player_career_finance_accounts f where f.player_id=v_player;
  return jsonb_build_object('current_absolute_day',v_abs,'rank_position',v_rank,'employed_count',coalesce(v_count,0),'max_staff',6,'weekly_cost',coalesce(v_weekly,0),'contracts_expiring_4_weeks',coalesce(v_exp,0),'contracts',v_contracts,'effects',public.get_player_staff_effects_v1(v_player),'finance',coalesce(v_fin,jsonb_build_object('is_live',false,'balance',null,'currency','USD')));
end;
$$;