create unique index if not exists staff_financial_events_contract_type_day_uidx
  on public.staff_financial_events(contract_id,event_type,game_absolute_day)
  where contract_id is not null;

create or replace function public.process_staff_weekly_salary_events_v1()
returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_abs integer;
  c record;
  v_due integer;
  v_created integer:=0;
  v_posted integer:=0;
  f public.player_career_finance_accounts%rowtype;
  v_status text;
begin
  select public.game_day_absolute_v1(d.season,d.month,d.day) into v_abs from public.get_current_game_day_internal_v1() d;
  for c in
    select pc.id contract_id,pc.player_id,pc.start_absolute_day,pc.end_absolute_day,pc.weekly_salary
    from public.player_staff_contracts pc
    where pc.status in ('active','expired') and pc.start_absolute_day<=v_abs
  loop
    v_due:=c.start_absolute_day+6;
    while v_due<=least(v_abs,c.end_absolute_day) loop
      if not exists(select 1 from public.staff_financial_events e where e.contract_id=c.contract_id and e.event_type='weekly_salary' and e.game_absolute_day=v_due) then
        insert into public.player_career_finance_accounts(player_id) values(c.player_id) on conflict(player_id) do nothing;
        select * into f from public.player_career_finance_accounts where player_id=c.player_id for update;
        v_status:='pending';
        if coalesce(f.is_live,false) and f.balance is not null and f.balance>=c.weekly_salary then
          update public.player_career_finance_accounts set balance=balance-c.weekly_salary where player_id=c.player_id;
          v_status:='posted'; v_posted:=v_posted+1;
        end if;
        insert into public.staff_financial_events(player_id,contract_id,event_type,amount,status,game_absolute_day,posted_at)
        values(c.player_id,c.contract_id,'weekly_salary',c.weekly_salary,v_status,v_due,case when v_status='posted' then now() else null end)
        on conflict do nothing;
        v_created:=v_created+1;
      end if;
      v_due:=v_due+7;
    end loop;
  end loop;
  return jsonb_build_object('status','processed','current_absolute_day',v_abs,'salary_events_created',v_created,'posted',v_posted,'pending',v_created-v_posted);
end;
$$;

do $$ declare j record; begin
  for j in select jobid from cron.job where jobname='tennis_legacy_staff_market_maintenance' loop perform cron.unschedule(j.jobid); end loop;
end $$;
select cron.schedule('tennis_legacy_staff_market_maintenance','17 * * * *',$cron$select public.process_staff_weekly_salary_events_v1(); select public.process_staff_contract_expiry_v1(); select public.replenish_staff_market_v1();$cron$);