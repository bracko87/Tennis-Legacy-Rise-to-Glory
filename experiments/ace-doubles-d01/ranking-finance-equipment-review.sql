-- REVIEW ONLY. Archived original bodies except explicit national ranking-publication exclusion.
-- Source blobs 31c1e3c59afca68f74685368ae95e92d2920a14d, 2fe33be21f5e3508f928f3853fb7c8a0545ff6f7, 2cf7b6034dadbfe12f051a1058c5397b34b723ed, 36a7b0215aeee37c6d6c2250a0ea9d1e49d18652, 588c63dda926835d25a8fbe0ba00cbafa50b498d.
create or replace function public.equipment_condition_factor_v1(p_condition numeric) returns numeric language sql immutable set search_path='public' as $$
  select round(greatest(0.35::numeric,least(1.0::numeric,0.35 + 0.65*(least(100::numeric,greatest(0::numeric,coalesce(p_condition,0)))/100.0))),4);
$$;
DROP FUNCTION public.apply_doubles_equipment_wear_v1(uuid,uuid,text,numeric);
create or replace function public.apply_doubles_equipment_wear_v1(p_player_id uuid,p_doubles_match_id uuid,p_surface text,p_multiplier numeric)
returns jsonb
language plpgsql security definer set search_path=public
as $$
declare
  l public.player_equipment_loadouts%rowtype;rb numeric;ra numeric;sb numeric;sa numeric;ab numeric;aa numeric;rw numeric:=0;sw numeric:=0;aw numeric:=0;
  shoe_surface text;shoe_mult numeric:=1;bag_protect numeric:=0;a record;before_acc jsonb:='{}'::jsonb;after_acc jsonb:='{}'::jsonb;a_after numeric;v_surface text:=lower(coalesce(p_surface,'hard'));v_mult numeric:=greatest(0.1,least(1,coalesce(p_multiplier,0.7)));
begin
  if exists(select 1 from public.player_doubles_equipment_wear_events where player_id=p_player_id and doubles_match_id=p_doubles_match_id) then return jsonb_build_object('status','already_applied'); end if;
  select * into l from public.player_equipment_loadouts where player_id=p_player_id;
  if l.player_id is null then return jsonb_build_object('status','no_loadout'); end if;
  select i.condition,c.wear_per_match into rb,rw from public.player_equipment_inventory i join public.equipment_catalog_items c on c.id=i.catalog_item_id where i.id=l.racket_inventory_id and i.player_id=p_player_id for update of i;
  select i.condition,c.wear_per_match,c.surface,c.wrong_surface_wear_multiplier into sb,sw,shoe_surface,shoe_mult from public.player_equipment_inventory i join public.equipment_catalog_items c on c.id=i.catalog_item_id where i.id=l.shoes_inventory_id and i.player_id=p_player_id for update of i;
  select i.condition,c.wear_per_match into ab,aw from public.player_equipment_inventory i join public.equipment_catalog_items c on c.id=i.catalog_item_id where i.id=l.apparel_inventory_id and i.player_id=p_player_id for update of i;
  select coalesce(max(coalesce((c.gameplay_effects->>'racket_wear_reduction_pct')::numeric,0)*public.equipment_condition_factor_v1(i.condition)),0) into bag_protect
  from public.player_equipment_accessory_loadout al join public.player_equipment_inventory i on i.id=al.inventory_id and i.player_id=al.player_id join public.equipment_catalog_items c on c.id=i.catalog_item_id where al.player_id=p_player_id and c.accessory_kind='bag';
  ra:=greatest(0,round(coalesce(rb,0)-(coalesce(rw,0)*(1-greatest(0,least(35,bag_protect))/100.0)*v_mult),2));
  sa:=greatest(0,round(coalesce(sb,0)-(case when shoe_surface=v_surface then coalesce(sw,0) when shoe_surface='all' then coalesce(sw,0)*1.15 else coalesce(sw,0)*coalesce(shoe_mult,1.8) end)*v_mult,2));
  aa:=greatest(0,round(coalesce(ab,0)-coalesce(aw,0)*v_mult,2));
  if l.racket_inventory_id is not null then update public.player_equipment_inventory set condition=ra,updated_at=now() where id=l.racket_inventory_id and player_id=p_player_id; end if;
  if l.shoes_inventory_id is not null then update public.player_equipment_inventory set condition=sa,updated_at=now() where id=l.shoes_inventory_id and player_id=p_player_id; end if;
  if l.apparel_inventory_id is not null then update public.player_equipment_inventory set condition=aa,updated_at=now() where id=l.apparel_inventory_id and player_id=p_player_id; end if;
  for a in select al.accessory_kind,i.id inventory_id,i.condition,c.wear_per_match from public.player_equipment_accessory_loadout al join public.player_equipment_inventory i on i.id=al.inventory_id and i.player_id=al.player_id join public.equipment_catalog_items c on c.id=i.catalog_item_id where al.player_id=p_player_id for update of i loop
    before_acc:=before_acc||jsonb_build_object(a.accessory_kind,jsonb_build_object('inventory_id',a.inventory_id,'condition',a.condition));
    a_after:=greatest(0,round(a.condition-coalesce(a.wear_per_match,0)*v_mult,2));
    update public.player_equipment_inventory set condition=a_after,updated_at=now() where id=a.inventory_id and player_id=p_player_id;
    after_acc:=after_acc||jsonb_build_object(a.accessory_kind,jsonb_build_object('inventory_id',a.inventory_id,'condition',a_after));
  end loop;
  insert into public.player_doubles_equipment_wear_events(doubles_match_id,player_id,surface,wear_multiplier,racket_before,racket_after,shoes_before,shoes_after,apparel_before,apparel_after,accessories_before,accessories_after)
  values(p_doubles_match_id,p_player_id,v_surface,v_mult,rb,ra,sb,sa,ab,aa,before_acc,after_acc);
  return jsonb_build_object('status','applied','wear_multiplier',v_mult,'racket',jsonb_build_array(rb,ra),'shoes',jsonb_build_array(sb,sa),'apparel',jsonb_build_array(ab,aa));
end;
$$;
CREATE OR REPLACE FUNCTION public.process_doubles_rankings_for_day_v1(p_absolute_day integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record;v_pub integer:=0;v_exp integer:=0;v_act integer:=0;v_cycles integer:=0;v_n integer;v_cycle_pub integer;v_cycle_exp integer;v_cycle_act integer;
begin
  for c in
    select wc.id competition_id,e.tournament_series_id,wc.world,e.season_number,
      public.training_camp_week_start_absolute_v1(e.season_number,max(ss.season_week)::smallint)+7 publish_day
    from public.tournament_world_competitions wc
    join public.tournament_editions e on e.id=wc.tournament_edition_id
    join public.tournament_schedule_slots ss on ss.tournament_edition_id=e.id
    where not exists(select 1 from public.national_team_engine_competitions nc where nc.competition_id=wc.id)
      and exists(select 1 from public.tournament_doubles_matches dm where dm.competition_id=wc.id and lower(dm.round_label)='final' and dm.status in ('completed','walkover') and dm.winner_team_id is not null)
    group by wc.id,e.tournament_series_id,wc.world,e.season_number
    having public.training_camp_week_start_absolute_v1(e.season_number,max(ss.season_week)::smallint)+7<=p_absolute_day
       and not exists(select 1 from public.doubles_ranking_defence_cycles dc where dc.competition_id=wc.id)
  loop
    v_cycle_pub:=0;v_cycle_exp:=0;v_cycle_act:=0;
    update public.player_doubles_tournament_results r set ranking_publish_status='published',ranking_published_at=coalesce(r.ranking_published_at,now()),updated_at=now()
    where r.competition_id=c.competition_id and r.ranking_publish_status='pending' and r.ranking_publish_absolute_day<=p_absolute_day;
    get diagnostics v_n=row_count;v_cycle_pub:=v_n;v_pub:=v_pub+v_n;
    if c.season_number>1 then
      update public.player_doubles_ranking_contributions oldc set is_active=false,deactivated_absolute_day=p_absolute_day,deactivated_at=now(),
        replaced_by_result_id=(select r.id from public.player_doubles_tournament_results r where r.competition_id=c.competition_id and r.player_id=oldc.player_id and r.ranking_publish_status='published' limit 1),
        replaced_by_competition_id=c.competition_id,replacement_reason=case when exists(select 1 from public.player_doubles_tournament_results r where r.competition_id=c.competition_id and r.player_id=oldc.player_id and r.ranking_publish_status='published') then 'next_edition_result' else 'next_edition_no_result' end,updated_at=now()
      where oldc.is_active and oldc.tournament_series_id=c.tournament_series_id and oldc.world=c.world and oldc.season_number=c.season_number-1;
      get diagnostics v_n=row_count;v_cycle_exp:=v_n;v_exp:=v_exp+v_n;
    end if;
    insert into public.player_doubles_ranking_contributions(player_id,source_result_id,competition_id,tournament_series_id,world,season_number,ranking_points,awarded_absolute_day,expires_absolute_day,published_at,is_active)
    select r.player_id,r.id,r.competition_id,c.tournament_series_id,c.world,c.season_number,r.ranking_points_earned,coalesce(r.ranking_publish_absolute_day,p_absolute_day),coalesce(r.ranking_publish_absolute_day,p_absolute_day)+366,coalesce(r.ranking_published_at,now()),true
    from public.player_doubles_tournament_results r where r.competition_id=c.competition_id and r.ranking_publish_status='published'
    on conflict(source_result_id) do nothing;
    get diagnostics v_n=row_count;v_cycle_act:=v_n;v_act:=v_act+v_n;
    insert into public.doubles_ranking_defence_cycles(competition_id,tournament_series_id,world,season_number,scheduled_publish_absolute_day,processed_absolute_day,published_results,expired_contributions,activated_contributions)
    values(c.competition_id,c.tournament_series_id,c.world,c.season_number,c.publish_day,p_absolute_day,v_cycle_pub,v_cycle_exp,v_cycle_act) on conflict(competition_id) do nothing;
    v_cycles:=v_cycles+1;
  end loop;

  update public.player_doubles_ranking_contributions
  set is_active=false,deactivated_absolute_day=p_absolute_day,deactivated_at=now(),replacement_reason=coalesce(replacement_reason,'scheduled_expiration'),updated_at=now()
  where is_active and expires_absolute_day<=p_absolute_day;
  get diagnostics v_n=row_count;v_exp:=v_exp+v_n;

  update public.player_doubles_rankings r
  set ranking_points=coalesce((
    select sum(rc.ranking_points)::integer
    from public.player_doubles_ranking_contributions rc
    where rc.player_id=r.player_id and rc.is_active
  ),0),
  updated_at=now();

  insert into public.player_doubles_ranking_snapshots(player_id,world,game_absolute_day,ranking_position,ranking_points)
  select r.player_id,r.world,p_absolute_day,
    row_number() over(partition by r.world
      order by r.ranking_points desc,
      public.is_tennis_zero_point_guest_rank_tie_v1(p.owner_user_id,r.ranking_points) asc,
      r.seed_rating desc,r.player_id)::integer,r.ranking_points
  from public.player_doubles_rankings r
  join public.players p on p.id=r.player_id
  on conflict(player_id,game_absolute_day) do update set ranking_position=excluded.ranking_position,ranking_points=excluded.ranking_points;

  insert into public.doubles_ranking_publication_runs(game_absolute_day,published_results,defence_cycles_processed,contributions_expired,contributions_activated,processed_at)
  values(p_absolute_day,v_pub,v_cycles,v_exp,v_act,now())
  on conflict(game_absolute_day) do update set
    published_results=excluded.published_results,
    defence_cycles_processed=excluded.defence_cycles_processed,
    contributions_expired=excluded.contributions_expired,
    contributions_activated=excluded.contributions_activated,
    processed_at=now();

  return jsonb_build_object('status','published','game_absolute_day',p_absolute_day,'published_results',v_pub,'defence_cycles_processed',v_cycles,'contributions_expired',v_exp,'contributions_activated',v_act);
end;
$function$
;
create or replace function public.ensure_player_career_finance_v1(p_player_id uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_start bigint; v_currency text; v_balance bigint; gd record;
begin
  if not exists(select 1 from public.players p where p.id=p_player_id and p.player_type='human' and p.owner_user_id is not null) then raise exception 'Human player not found.'; end if;
  select starting_balance,currency into v_start,v_currency from public.career_finance_settings where id=1;
  insert into public.player_career_finance_accounts(player_id,balance,currency,is_live,updated_at)
  values(p_player_id,v_start,v_currency,true,now())
  on conflict(player_id) do update set balance=coalesce(public.player_career_finance_accounts.balance,v_start),currency=coalesce(public.player_career_finance_accounts.currency,v_currency),is_live=true,updated_at=now();
  select balance into v_balance from public.player_career_finance_accounts where player_id=p_player_id;
  if not exists(select 1 from public.career_finance_transactions where player_id=p_player_id and idempotency_key='career-opening-balance') then
    select * into gd from public.get_current_game_day_internal_v1();
    insert into public.career_finance_transactions(player_id,game_absolute_day,season,month,day,category,subcategory,amount,balance_before,balance_after,description,source_type,source_id,idempotency_key,metadata)
    values(p_player_id,public.game_day_absolute_v1(gd.season,gd.month,gd.day),gd.season,gd.month,gd.day,'career','opening_balance',v_balance,0,v_balance,'Starting career funds','career_account',p_player_id::text,'career-opening-balance',jsonb_build_object('starting_balance',v_balance));
  end if;
  return jsonb_build_object('player_id',p_player_id,'balance',v_balance,'currency',v_currency,'is_live',true);
end; $$;
-- Drop N03-D's unnamed-argument stub before creating the real named-argument function.
DROP FUNCTION public.post_career_finance_transaction_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,int);
create or replace function public.post_career_finance_transaction_v1(
  p_player_id uuid,p_amount bigint,p_category text,p_subcategory text,p_description text,p_source_type text,p_source_id text,p_idempotency_key text,p_metadata jsonb default '{}'::jsonb,p_require_funds boolean default true,p_game_absolute_day integer default null
) returns jsonb language plpgsql security definer set search_path=public as $$
declare a public.player_career_finance_accounts%rowtype; t public.career_finance_transactions%rowtype; v_abs integer; gd record; v_after bigint; v_taxable boolean:=false;
begin
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'Finance idempotency key is required.'; end if;
  if p_amount=0 then raise exception 'Finance transaction amount cannot be zero.'; end if;
  select * into t from public.career_finance_transactions where player_id=p_player_id and idempotency_key=p_idempotency_key;
  if t.id is not null then return jsonb_build_object('status','already_posted','transaction_id',t.id,'amount',t.amount,'balance',t.balance_after); end if;
  perform public.ensure_player_career_finance_v1(p_player_id);
  select * into a from public.player_career_finance_accounts where player_id=p_player_id for update;
  if p_require_funds and p_amount<0 and a.balance+p_amount<0 then raise exception 'Insufficient career funds. Available: $%, required: $%.',a.balance,abs(p_amount); end if;
  v_after:=a.balance+p_amount;
  select coalesce((p_metadata->>'taxable')::boolean,false) or exists(
    select 1 from public.career_taxable_categories c where c.category=lower(p_category) and c.is_active
  ) into v_taxable;
  v_taxable:=v_taxable and p_amount>0;
  v_abs:=coalesce(p_game_absolute_day,public.game_day_absolute_v1(d.season,d.month,d.day)) from public.get_current_game_day_internal_v1() d;
  select * into gd from public.absolute_game_day_v1(v_abs);
  update public.player_career_finance_accounts set balance=v_after,is_live=true,currency='USD',updated_at=now() where player_id=p_player_id;
  insert into public.career_finance_transactions(player_id,game_absolute_day,season,month,day,category,subcategory,amount,balance_before,balance_after,description,source_type,source_id,idempotency_key,metadata,is_taxable)
  values(p_player_id,v_abs,gd.season,gd.month,gd.day,lower(p_category),lower(p_subcategory),p_amount,a.balance,v_after,p_description,p_source_type,p_source_id,p_idempotency_key,coalesce(p_metadata,'{}'::jsonb),v_taxable) returning * into t;
  return jsonb_build_object('status','posted','transaction_id',t.id,'amount',t.amount,'balance_before',t.balance_before,'balance',t.balance_after,'is_taxable',t.is_taxable);
end; $$;
create or replace function public.process_due_career_tax_v1(p_player_id uuid,p_through_absolute_day integer default null)
returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_through integer; v_opening integer; v_rate numeric(6,4); v_count integer:=0; v_total bigint:=0;
  curgd record; r record; v_income bigint; v_tax bigint; v_post jsonb; v_tx uuid;
begin
  if not exists(select 1 from public.players p where p.id=p_player_id and p.player_type='human' and p.owner_user_id is not null) then return jsonb_build_object('status','skipped','reason','not_human_player'); end if;
  select tax_rate into v_rate from public.career_tax_settings where id=1;
  v_through:=coalesce(p_through_absolute_day,public.game_day_absolute_v1(d.season,d.month,d.day)) from public.get_current_game_day_internal_v1() d;
  select min(game_absolute_day) into v_opening from public.career_finance_transactions where player_id=p_player_id;
  if v_opening is null then perform public.ensure_player_career_finance_v1(p_player_id); select min(game_absolute_day) into v_opening from public.career_finance_transactions where player_id=p_player_id; end if;
  select * into curgd from public.absolute_game_day_v1(v_through);
  for r in
    select s.season::integer as season,m.month::smallint as month,
      public.game_day_absolute_v1((case when m.month=12 then s.season+1 else s.season end)::integer,(case when m.month=12 then 1 else m.month+1 end)::smallint,1::smallint) due_abs
    from generate_series(1,curgd.season::integer) s(season)
    cross join generate_series(1,12) m(month)
    where public.game_day_absolute_v1((case when m.month=12 then s.season+1 else s.season end)::integer,(case when m.month=12 then 1 else m.month+1 end)::smallint,1::smallint)<=v_through
      and public.game_day_absolute_v1((case when m.month=12 then s.season+1 else s.season end)::integer,(case when m.month=12 then 1 else m.month+1 end)::smallint,1::smallint)>v_opening
    order by s.season,m.month
  loop
    if not exists(select 1 from public.career_tax_periods p where p.player_id=p_player_id and p.season=r.season and p.month=r.month) then
      select coalesce(sum(amount),0) into v_income from public.career_finance_transactions where player_id=p_player_id and season=r.season and month=r.month and amount>0 and is_taxable;
      v_tax:=round(v_income*v_rate)::bigint;
      v_tx:=null;
      if v_tax>0 then
        v_post:=public.post_career_finance_transaction_v1(p_player_id,-v_tax,'tax','monthly_income_tax',format('Monthly income tax — Season %s, %s',r.season,to_char(make_date(2000,r.month,1),'FMMonth')),'career_tax',format('%s-%s',r.season,r.month),format('monthly-tax:%s:%s',r.season,r.month),jsonb_build_object('taxable_income',v_income,'tax_rate',v_rate,'tax_period_season',r.season,'tax_period_month',r.month),false,r.due_abs);
        v_tx:=(v_post->>'transaction_id')::uuid;
      end if;
      insert into public.career_tax_periods(player_id,season,month,taxable_income,tax_rate,tax_amount,due_absolute_day,settled_absolute_day,transaction_id)
      values(p_player_id,r.season,r.month,v_income,v_rate,v_tax,r.due_abs,v_through,v_tx)
      on conflict(player_id,season,month) do nothing;
      v_count:=v_count+1; v_total:=v_total+v_tax;
    end if;
  end loop;
  return jsonb_build_object('status','processed','periods_settled',v_count,'tax_posted',v_total,'through_absolute_day',v_through,'tax_rate',v_rate);
end; $$;
REVOKE ALL ON FUNCTION public.apply_doubles_equipment_wear_v1(uuid,uuid,text,numeric),public.process_doubles_rankings_for_day_v1(integer),public.ensure_player_career_finance_v1(uuid),public.post_career_finance_transaction_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,integer),public.process_due_career_tax_v1(uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
