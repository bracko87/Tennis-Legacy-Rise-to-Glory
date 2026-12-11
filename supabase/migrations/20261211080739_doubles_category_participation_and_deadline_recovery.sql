SELECT pg_advisory_xact_lock(171106,20261117);
CREATE OR REPLACE FUNCTION public.fill_high_tier_ai_doubles_teams_v1(p_competition_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_world text;
  v_category text;
  v_draw_size integer;
  v_season integer;
  v_week integer;
  v_timeline jsonb;
  v_now bigint:=public.current_game_second_v1();
  v_existing integer;
  v_needed integer;
  v_created integer:=0;
  v_p1 uuid;
  v_p2 uuid;
begin
  select wc.world,ts.category_code,ds.draw_size,ed.season_number,
         coalesce(
           max(ss.season_week) filter(where ss.phase='main_draw'),
           max(ss.season_week) filter(where ss.phase='full'),
           max(ss.season_week)
         )::integer
  into v_world,v_category,v_draw_size,v_season,v_week
  from public.tournament_world_competitions wc
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_series ts on ts.id=ed.tournament_series_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ts.id
  left join public.tournament_schedule_slots ss on ss.tournament_edition_id=ed.id
  where wc.id=p_competition_id
    and ds.is_enabled
  group by wc.world,ts.category_code,ds.draw_size,ed.season_number;

  if v_world is null
     or v_category not in ('tour_250','tour_500','masters_1000','grand_slam_2000','challenger_125','challenger_100') then
    return 0;
  end if;

  v_timeline:=public.get_tournament_doubles_entry_timeline_v1(p_competition_id);
  if not coalesce((v_timeline->>'enabled')::boolean,false)
     or v_now < (v_timeline->>'partnership_deadline_game_second')::bigint
     or v_now >= (v_timeline->'tournament_start'->>'game_second')::bigint
     or exists(select 1 from public.tournament_doubles_draw_publications where competition_id=p_competition_id)
     or exists(select 1 from public.tournament_doubles_matches where competition_id=p_competition_id)
     or exists(select 1 from public.tournament_doubles_entry_lifecycle where competition_id=p_competition_id and allocation_processed_at is not null) then
    return 0;
  end if;

  select count(*) into v_existing
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and status in ('confirmed','active','alternate');

  v_needed:=greatest(0,(case v_category when 'challenger_125' then least(v_draw_size,12) when 'challenger_100' then least(v_draw_size,8) else coalesce(v_draw_size,0)+3*coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0) end)-v_existing);

  while v_needed>0 loop
    v_p1:=null;
    v_p2:=null;

    -- First preference: AI already playing singles in this exact tournament.
    select p.id into v_p1
    from public.tournament_entries te
    join public.players p on p.id=te.player_id
    where te.competition_id=p_competition_id
      and te.entry_status='active'
      and te.draw_type in ('qualification','main_draw')
      and p.world=v_world and p.moderation_status<>'rejected'
      and coalesce((public.check_player_competition_availability_v1(p.id,p_competition_id)->>'available')::boolean,false)
      and p.player_type='ai'
      and public.player_tournament_entry_health_eligible_v1(p.id,p_competition_id)
      and coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0)<90
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
    order by
      case te.draw_type when 'qualification' then 0 else 1 end,
      coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0),
      coalesce(te.ranking_position_snapshot,999999) desc,
      p.id
    limit 1;

    -- Only when the same-event pool is exhausted may a truly free AI be added.
    if v_p1 is null then
      select p.id into v_p1
      from public.players p
      where p.world=v_world
        and p.player_type='ai'
      and public.player_tournament_entry_health_eligible_v1(p.id,p_competition_id)
      and coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0)<90
        and p.moderation_status<>'rejected'
        and coalesce(
          (public.check_player_competition_availability_v1(p.id,p_competition_id)->>'available')::boolean,
          false
        )
        and not exists(
          select 1
          from public.tournament_entries te2
          join public.tournament_world_competitions wc2 on wc2.id=te2.competition_id
          join public.tournament_editions ed2 on ed2.id=wc2.tournament_edition_id
          join public.tournament_schedule_slots ss2 on ss2.tournament_edition_id=ed2.id
          where te2.player_id=p.id
            and te2.entry_status='active'
            and ed2.season_number=v_season
            and ss2.season_week=v_week
            and te2.competition_id<>p_competition_id
        )
        and not exists(
          select 1
          from public.tournament_applications ta2
          join public.tournament_world_competitions wc2 on wc2.id=ta2.competition_id
          join public.tournament_editions ed2 on ed2.id=wc2.tournament_edition_id
          join public.tournament_schedule_slots ss2 on ss2.tournament_edition_id=ed2.id
          where ta2.player_id=p.id
            and ta2.status='applied'
            and ed2.season_number=v_season
            and ss2.season_week=v_week
            and ta2.competition_id<>p_competition_id
        )
        and not exists(
          select 1 from public.tournament_doubles_teams t
          where t.competition_id=p_competition_id
            and t.status in ('confirmed','active','alternate')
            and (t.player1_id=p.id or t.player2_id=p.id)
        )
      order by coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0),p.id
      limit 1;
    end if;

    exit when v_p1 is null;

    select p.id into v_p2
    from public.tournament_entries te
    join public.players p on p.id=te.player_id
    where te.competition_id=p_competition_id
      and te.entry_status='active'
      and te.draw_type in ('qualification','main_draw')
      and p.world=v_world and p.moderation_status<>'rejected'
      and coalesce((public.check_player_competition_availability_v1(p.id,p_competition_id)->>'available')::boolean,false)
      and p.player_type='ai'
      and public.player_tournament_entry_health_eligible_v1(p.id,p_competition_id)
      and coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0)<90
      and p.id<>v_p1
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
    order by
      case te.draw_type when 'qualification' then 0 else 1 end,
      coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0),
      coalesce(te.ranking_position_snapshot,999999) desc,
      p.id
    limit 1;

    if v_p2 is null then
      select p.id into v_p2
      from public.players p
      where p.world=v_world
        and p.player_type='ai'
      and public.player_tournament_entry_health_eligible_v1(p.id,p_competition_id)
      and coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0)<90
        and p.id<>v_p1
        and p.moderation_status<>'rejected'
        and coalesce(
          (public.check_player_competition_availability_v1(p.id,p_competition_id)->>'available')::boolean,
          false
        )
        and not exists(
          select 1
          from public.tournament_entries te2
          join public.tournament_world_competitions wc2 on wc2.id=te2.competition_id
          join public.tournament_editions ed2 on ed2.id=wc2.tournament_edition_id
          join public.tournament_schedule_slots ss2 on ss2.tournament_edition_id=ed2.id
          where te2.player_id=p.id
            and te2.entry_status='active'
            and ed2.season_number=v_season
            and ss2.season_week=v_week
            and te2.competition_id<>p_competition_id
        )
        and not exists(
          select 1
          from public.tournament_applications ta2
          join public.tournament_world_competitions wc2 on wc2.id=ta2.competition_id
          join public.tournament_editions ed2 on ed2.id=wc2.tournament_edition_id
          join public.tournament_schedule_slots ss2 on ss2.tournament_edition_id=ed2.id
          where ta2.player_id=p.id
            and ta2.status='applied'
            and ed2.season_number=v_season
            and ss2.season_week=v_week
            and ta2.competition_id<>p_competition_id
        )
        and not exists(
          select 1 from public.tournament_doubles_teams t
          where t.competition_id=p_competition_id
            and t.status in ('confirmed','active','alternate')
            and (t.player1_id=p.id or t.player2_id=p.id)
        )
      order by coalesce((select ps.fatigue from public.player_skills ps where ps.player_id=p.id),0),p.id
      limit 1;
    end if;

    exit when v_p2 is null;

    begin
      perform public.create_doubles_team_internal_v1(
        p_competition_id,v_p1,v_p2,'ai_last_minute_fill'
      );

      update public.tournament_doubles_partner_listings
      set status='matched',closed_at=now(),updated_at=now()
      where competition_id=p_competition_id
        and player_id in (v_p1,v_p2)
        and status='active';

      v_created:=v_created+1;
      v_needed:=v_needed-1;
    exception when others then
      raise warning 'Doubles AI fill failed for competition %: %',p_competition_id,SQLERRM;
      exit;
    end;
  end loop;

  return v_created;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_due_doubles_entry_lifecycle_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_now bigint:=public.current_game_second_v1();
  v_day record;
  v_current_week integer;
  v_current_abs_week integer;
  r record;
  v_timeline jsonb;
  v_expired integer:=0;
  v_allocated integer:=0;
  v_drawn integer:=0;
  v_ai_listed integer:=0;
  v_ai_paired integer:=0;
  v_ai_late_fill integer:=0;
  v_result jsonb;
  v_n integer;
  v_partnership_closed_at timestamptz;
begin
  select * into v_day from public.get_current_game_day_internal_v1();
  select season_week into v_current_week
  from public.absolute_game_day_v1(
    public.game_day_absolute_v1(v_day.season,v_day.month,v_day.day)
  );
  v_current_abs_week:=(v_day.season-1)*52+v_current_week;

  for r in
    select wc.id competition_id
    from public.tournament_world_competitions wc
    join public.tournament_editions ed on ed.id=wc.tournament_edition_id
    join public.tournament_series ts on ts.id=ed.tournament_series_id
    join public.tournament_doubles_settings ds
      on ds.tournament_series_id=ed.tournament_series_id
     and ds.is_enabled
    join lateral (
      select coalesce(
        max(ss.season_week) filter(where ss.phase='main_draw'),
        max(ss.season_week) filter(where ss.phase='full'),
        max(ss.season_week)
      )::integer season_week
      from public.tournament_schedule_slots ss
      where ss.tournament_edition_id=ed.id
    ) slot on slot.season_week is not null
    left join public.tournament_doubles_entry_lifecycle life
      on life.competition_id=wc.id
    where wc.status<>'canceled'
      and ed.status<>'canceled'
      and ((ed.season_number-1)*52+slot.season_week)
          between v_current_abs_week+1 and v_current_abs_week+6
      and not (
        life.draw_processed_at is not null
        and exists(
          select 1 from public.tournament_doubles_draw_publications dp
          where dp.competition_id=wc.id
        )
      )
    order by slot.season_week,case ts.category_code when 'grand_slam_2000' then 1 when 'masters_1000' then 2 when 'tour_500' then 3 when 'tour_250' then 4 when 'challenger_125' then 5 when 'challenger_100' then 6 else 7 end,wc.world,wc.id
  loop
    v_timeline:=public.get_tournament_doubles_entry_timeline_v1(r.competition_id);
    if not coalesce((v_timeline->>'enabled')::boolean,false) or v_now >= (v_timeline->'tournament_start'->>'game_second')::bigint then continue; end if;

    insert into public.tournament_doubles_entry_lifecycle(competition_id,updated_at)
    values(r.competition_id,now())
    on conflict(competition_id) do nothing;

    select partnership_closed_at
    into v_partnership_closed_at
    from public.tournament_doubles_entry_lifecycle
    where competition_id=r.competition_id;

    -- Cheap/idempotent and intentionally rerun while open so singles selection
    -- decisions made after doubles registration opens can feed the marketplace.
    if v_now>=(v_timeline->>'registration_open_game_second')::bigint
       and v_now<(v_timeline->>'partnership_deadline_game_second')::bigint then
      v_n:=public.seed_ai_doubles_partner_marketplace_v1(r.competition_id);
      v_ai_listed:=v_ai_listed+coalesce(v_n,0);
    end if;

    if v_now>=(v_timeline->>'registration_deadline_game_second')::bigint then
      update public.tournament_doubles_entry_lifecycle
      set registration_closed_at=coalesce(registration_closed_at,now()),updated_at=now()
      where competition_id=r.competition_id;
    end if;

    if v_partnership_closed_at is null
       and v_now>=(v_timeline->>'partnership_deadline_game_second')::bigint then
      v_n:=public.expire_doubles_partner_invitations_v1(r.competition_id,v_now);
      v_expired:=v_expired+coalesce(v_n,0);

      v_n:=public.pair_ai_doubles_teams_v1(r.competition_id);
      v_ai_paired:=v_ai_paired+coalesce(v_n,0);

      update public.tournament_doubles_partner_listings
      set status='expired',closed_at=now(),updated_at=now()
      where competition_id=r.competition_id and status='active';

      update public.tournament_doubles_entry_lifecycle
      set partnership_closed_at=now(),updated_at=now()
      where competition_id=r.competition_id;

    end if;

    -- Voluntary partnerships first, then category-based fill and recovery.
    if v_now >= (v_timeline->>'partnership_deadline_game_second')::bigint
       and not exists(select 1 from public.tournament_doubles_entry_lifecycle
         where competition_id=r.competition_id and allocation_processed_at is not null)
       and not exists(select 1 from public.tournament_doubles_draw_publications
         where competition_id=r.competition_id) then
      v_n:=public.fill_high_tier_ai_doubles_teams_v1(r.competition_id);
      v_ai_late_fill:=v_ai_late_fill+coalesce(v_n,0);
      v_result:=public.allocate_doubles_entries_v1(r.competition_id);
      if v_result->>'status'='allocated' then v_allocated:=v_allocated+1; end if;
    end if;

    if v_now>=(v_timeline->>'draw_lock_game_second')::bigint
       and not exists(
         select 1 from public.tournament_doubles_draw_publications
         where competition_id=r.competition_id
       ) then
      v_result:=public.publish_doubles_draw_v1(r.competition_id);
      if v_result->>'status'='published' then v_drawn:=v_drawn+1; end if;
    end if;
  end loop;

  return jsonb_build_object(
    'status','processed',
    'invitations_expired',v_expired,
    'ai_marketplace_listings',v_ai_listed,
    'ai_teams_created',v_ai_paired,
    'ai_last_minute_teams',v_ai_late_fill,
    'competitions_allocated',v_allocated,
    'draws_published',v_drawn
  );
end;
$function$;
