-- Tennis Legacy. Charge on settlement day and preserve the original tax period and key.
do $guard$
begin
  if (select md5(prosrc) from pg_proc where oid='public.process_due_career_tax_v1(uuid,integer)'::regprocedure) is distinct from '4c5938ca92cac644d6f3cd70fc55ac18' then
    raise exception 'Tax routine changed, review before applying';
  end if;
end;
$guard$;
CREATE OR REPLACE FUNCTION public.process_due_career_tax_v1(p_player_id uuid, p_through_absolute_day integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_through integer; v_opening integer; v_rate numeric(6,4); v_count integer:=0; v_total bigint:=0;
  v_balance bigint;
  v_deferred integer := 0;
  v_pending bigint := 0;
  curgd record; r record; v_income bigint; v_tax bigint; v_post jsonb; v_tx uuid;
begin
  if not exists(select 1 from public.players p where p.id=p_player_id and p.player_type='human' and p.owner_user_id is not null) then return jsonb_build_object('status','skipped','reason','not_human_player'); end if;
  select tax_rate into v_rate from public.career_tax_settings where id=1;
  v_through:=coalesce(p_through_absolute_day,public.game_day_absolute_v1(d.season,d.month,d.day)) from public.get_current_game_day_internal_v1() d;
  select min(game_absolute_day) into v_opening from public.career_finance_transactions where player_id=p_player_id;
  if v_opening is null then perform public.ensure_player_career_finance_v1(p_player_id); select min(game_absolute_day) into v_opening from public.career_finance_transactions where player_id=p_player_id; end if;
  -- Serialize hourly and daily processing before checking settled periods.
  select balance into strict v_balance from public.player_career_finance_accounts
  where player_id=p_player_id for update;
  select * into curgd from public.absolute_game_day_v1(v_through);
  for r in
    select s.season::integer as season,m.month::smallint as month,
      public.game_day_absolute_v1(
        (case when m.month=12 then s.season+1 else s.season end)::integer,
        (case when m.month=12 then 1 else m.month+1 end)::smallint,
        1::smallint
      ) due_abs
    from generate_series(1,curgd.season::integer) s(season)
    cross join generate_series(1,12) m(month)
    where public.game_day_absolute_v1(
        (case when m.month=12 then s.season+1 else s.season end)::integer,
        (case when m.month=12 then 1 else m.month+1 end)::smallint,
        1::smallint
      )<=v_through
      and public.game_day_absolute_v1(
        (case when m.month=12 then s.season+1 else s.season end)::integer,
        (case when m.month=12 then 1 else m.month+1 end)::smallint,
        1::smallint
      )>v_opening
    order by s.season,m.month
  loop
    if not exists(select 1 from public.career_tax_periods p where p.player_id=p_player_id and p.season=r.season and p.month=r.month) then
      select coalesce(sum(amount),0) into v_income from public.career_finance_transactions
      where player_id=p_player_id and season=r.season and month=r.month and amount>0 and is_taxable;
      v_tax:=round(v_income*v_rate)::bigint;
      v_tx:=null;
      if v_tax>0 then
        -- Leave the period open. Both schedulers revisit unpaid periods.
        -- Never record an unfunded charge as settled or borrow on a player's behalf.
        if (v_balance is null or v_balance < v_tax) and not exists (
          select 1 from public.career_finance_transactions t
          where t.player_id=p_player_id and t.idempotency_key=format('monthly-tax:%s:%s',r.season,r.month)
        ) then
          v_deferred:=v_deferred+1;
          v_pending:=v_pending+v_tax;
          continue;
        end if;
        v_post:=public.post_career_finance_transaction_v1(p_player_id,-v_tax,'tax','monthly_income_tax',format('Monthly income tax — Season %s, %s',r.season,to_char(make_date(2000,r.month,1),'FMMonth')),'career_tax',format('%s-%s',r.season,r.month),format('monthly-tax:%s:%s',r.season,r.month),jsonb_build_object('taxable_income',v_income,'tax_rate',v_rate,'tax_period_season',r.season,'tax_period_month',r.month,'original_due_day',r.due_abs),true,v_through);
        select balance into strict v_balance from public.player_career_finance_accounts where player_id=p_player_id;
        v_tx:=(v_post->>'transaction_id')::uuid;
      end if;
      insert into public.career_tax_periods(player_id,season,month,taxable_income,tax_rate,tax_amount,due_absolute_day,settled_absolute_day,transaction_id)
      values(p_player_id,r.season,r.month,v_income,v_rate,v_tax,r.due_abs,v_through,v_tx)
      on conflict(player_id,season,month) do nothing;
      v_count:=v_count+1; v_total:=v_total+v_tax;
    end if;
  end loop;
  return jsonb_build_object('status','processed','periods_settled',v_count,'periods_deferred',v_deferred,'tax_pending',v_pending,'tax_posted',v_total,'through_absolute_day',v_through,'tax_rate',v_rate);
end; $function$
;
