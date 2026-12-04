-- Qualification rounds use the reserved storage round numbers 101/102.
-- Main-draw round keys and existing scoring-format keys remain unchanged.
-- Both phases use the existing doubles match engine, court and recovery rules.
CREATE FUNCTION ace_doubles_review_private.qualifier_places_v1(p_competition_id uuid)
RETURNS integer LANGUAGE sql STABLE SET search_path TO 'public','pg_temp' AS $$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id AND s.phase='qualification')
 AND EXISTS(SELECT 1 FROM public.tournament_schedule_slots s WHERE s.tournament_edition_id=e.id AND s.phase='main_draw')
 THEN CASE WHEN ts.category_code='grand_slam_2000' AND ds.draw_size=64 THEN 8
 WHEN ts.category_code='masters_1000' AND ds.draw_size=32 THEN 4 ELSE 0 END ELSE 0 END
 FROM public.tournament_world_competitions wc JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=e.tournament_series_id JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id AND ds.is_enabled
 WHERE wc.id=p_competition_id;
$$;
CREATE FUNCTION ace_doubles_review_private.qualification_window_v1(p_competition_id uuid)
RETURNS TABLE(start_day integer,end_day integer) LANGUAGE sql STABLE SET search_path TO 'public','pg_temp' AS $$
 SELECT (e.season_number-1)*366+2+(min(s.season_week)-1)*7+CASE WHEN tc.qualification_rest_day_first THEN 1 ELSE 0 END,
 least((e.season_number-1)*366+2+(max(s.season_week)-1)*7+6,ace_doubles_review_private.singles_main_start_day_v1(wc.id)-1)
 FROM public.tournament_world_competitions wc JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id
 JOIN public.tournament_series ts ON ts.id=e.tournament_series_id JOIN public.tournament_categories tc ON tc.code=ts.category_code
 JOIN public.tournament_schedule_slots s ON s.tournament_edition_id=e.id AND s.phase='qualification'
 WHERE wc.id=p_competition_id GROUP BY wc.id,e.season_number,tc.qualification_rest_day_first;
$$;
-- Resolve a match only after all of its feeders are known.
CREATE FUNCTION ace_doubles_review_private.ready_qualification_fixture_v1(p_match_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path TO 'public','pg_temp' AS $$
DECLARE m public.tournament_doubles_matches%rowtype;a text;b text;
BEGIN
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id FOR UPDATE;
 IF m.status<>'scheduled' THEN RETURN; END IF;
 SELECT status INTO a FROM public.tournament_doubles_teams WHERE id=m.team1_id;
 SELECT status INTO b FROM public.tournament_doubles_teams WHERE id=m.team2_id;
 IF coalesce(a,'withdrawn')<>'active' AND coalesce(b,'withdrawn')<>'active' THEN
   UPDATE public.tournament_doubles_matches SET status='cancelled',winner_team_id=NULL,completion_reason='empty_or_withdrawn',completed_at=now(),updated_at=now() WHERE id=m.id;
 ELSIF coalesce(a,'withdrawn')<>'active' OR coalesce(b,'withdrawn')<>'active' THEN
   UPDATE public.tournament_doubles_matches SET status=CASE WHEN m.team1_id IS NULL OR m.team2_id IS NULL THEN 'bye' ELSE 'walkover' END,
   winner_team_id=CASE WHEN a='active' THEN m.team1_id ELSE m.team2_id END,completion_reason=CASE WHEN m.team1_id IS NULL OR m.team2_id IS NULL THEN 'draw_bye' ELSE 'team_withdrawal' END,completed_at=now(),updated_at=now() WHERE id=m.id;
 ELSE
   PERFORM public.schedule_doubles_match_v1(m.id);
 END IF;
END $$;
CREATE FUNCTION ace_doubles_review_private.advance_qualification_v1(p_match_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path TO 'public','pg_temp' AS $$
DECLARE m public.tournament_doubles_matches%rowtype;next_id uuid;section integer;left_winner uuid;right_winner uuid;terminal_count integer;loser uuid;
BEGIN
 SELECT * INTO STRICT m FROM public.tournament_doubles_matches WHERE id=p_match_id;
 IF m.round_number NOT IN (101,102) OR m.status NOT IN ('completed','walkover','bye','cancelled') THEN RETURN; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(m.competition_id::text,42102));
 IF m.winner_team_id IS NOT NULL THEN
   loser:=CASE WHEN m.winner_team_id=m.team1_id THEN m.team2_id ELSE m.team1_id END;
   UPDATE public.tournament_doubles_teams SET status='eliminated',updated_at=now() WHERE id=loser AND status='active';
 END IF;
 IF m.round_number=101 THEN
   section:=(m.match_number+1)/2;
   SELECT count(*),(array_agg(winner_team_id ORDER BY match_number))[1],(array_agg(winner_team_id ORDER BY match_number))[2]
   INTO terminal_count,left_winner,right_winner FROM public.tournament_doubles_matches
   WHERE competition_id=m.competition_id AND round_number=101 AND match_number IN (2*section-1,2*section) AND status IN ('completed','walkover','bye','cancelled');
   IF terminal_count<>2 THEN RETURN; END IF;
   UPDATE public.tournament_doubles_matches SET team1_id=left_winner,team2_id=right_winner,updated_at=now()
   WHERE competition_id=m.competition_id AND round_number=102 AND match_number=section AND status='scheduled' AND team1_id IS NULL AND team2_id IS NULL RETURNING id INTO next_id;
   IF next_id IS NOT NULL THEN PERFORM ace_doubles_review_private.ready_qualification_fixture_v1(next_id); END IF;
 ELSE
   -- One four-team section feeds the second slot in every fourth main R1 match.
   UPDATE public.tournament_doubles_matches SET team2_id=m.winner_team_id,schedule_reason='qualification_resolved',updated_at=now()
   WHERE competition_id=m.competition_id AND round_number=1 AND match_number=m.match_number*4
     AND status='scheduled' AND schedule_reason='qualification_pending' AND team2_id IS NULL RETURNING id INTO next_id;
   IF next_id IS NULL THEN RETURN; END IF;
   IF m.winner_team_id IS NOT NULL THEN
     UPDATE public.tournament_doubles_teams SET bracket_slot=(m.match_number*8)::smallint,updated_at=now() WHERE id=m.winner_team_id AND status='active';
   END IF;
   PERFORM ace_doubles_review_private.ready_qualification_fixture_v1(next_id);
 END IF;
END $$;
CREATE FUNCTION ace_doubles_review_private.publish_qualified_doubles_draw_v1(p_competition_id uuid,p_main integer,p_places integer,p_count integer)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO 'public','pg_temp' AS $$
DECLARE ids uuid[];direct_count integer:=p_main-p_places;q_count integer;rank_no integer:=0;slot_no integer;match_no integer;section integer;layer integer;seed_limit integer;season integer;main_day integer;q_start integer;q_end integer;main_week integer;main_weekday integer;q_week integer;q_weekday integer;main_base integer;mid uuid;r record;team_a uuid;team_b uuid;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended(p_competition_id::text,42102));
 IF EXISTS(SELECT 1 FROM public.tournament_doubles_draw_publications WHERE competition_id=p_competition_id) THEN RETURN jsonb_build_object('status','already_published'); END IF;
 IF (p_main,p_places) NOT IN ((64,8),(32,4)) OR p_count<=p_main THEN RAISE EXCEPTION 'Invalid qualification format'; END IF;
 SELECT e.season_number INTO STRICT season FROM public.tournament_world_competitions wc JOIN public.tournament_editions e ON e.id=wc.tournament_edition_id WHERE wc.id=p_competition_id;
 main_base:=(season-1)*366+2;
 main_day:=ace_doubles_review_private.singles_main_start_day_v1(p_competition_id);
 SELECT start_day,end_day INTO q_start,q_end FROM ace_doubles_review_private.qualification_window_v1(p_competition_id);
 IF q_start IS NULL OR q_end<q_start+1 OR main_day IS NULL OR public.current_game_second_v1()/86400>q_end THEN RETURN jsonb_build_object('status','qualification_window_unavailable'); END IF;
 main_week:=(main_day-main_base)/7+1;main_weekday:=mod(main_day-main_base,7)+1;
 q_week:=(q_start-main_base)/7+1;q_weekday:=mod(q_start-main_base,7)+1;
 SELECT array_agg(id ORDER BY entry_strength_snapshot DESC,combined_ranking_points_snapshot DESC,created_at,id) INTO ids
 FROM public.tournament_doubles_teams WHERE competition_id=p_competition_id AND status='active';
 IF cardinality(ids)<>p_count THEN RAISE EXCEPTION 'Doubles entrant count changed'; END IF;
 q_count:=least(p_places*4,cardinality(ids)-direct_count);
 UPDATE public.tournament_doubles_teams SET seed_number=NULL,bracket_slot=NULL,updated_at=now() WHERE competition_id=p_competition_id AND status='active';
 IF cardinality(ids)>direct_count+q_count THEN
   UPDATE public.tournament_doubles_teams SET status='alternate',updated_at=now() WHERE id=ANY(ids[direct_count+q_count+1:cardinality(ids)]);
 END IF;
 seed_limit:=least(8,p_main/4);
 -- All seeds occupy the first slot of each main first-round match, as in the original draw.
 FOR slot_no IN SELECT x FROM generate_series(1,p_main,2) x UNION ALL SELECT x FROM generate_series(p_main,2,-2) x WHERE mod(x,8)<>0 LOOP
   rank_no:=rank_no+1;
   UPDATE public.tournament_doubles_teams SET bracket_slot=slot_no::smallint,seed_number=CASE WHEN rank_no<=seed_limit THEN rank_no::smallint ELSE NULL END,updated_at=now() WHERE id=ids[rank_no];
 END LOOP;
 IF rank_no<>direct_count THEN RAISE EXCEPTION 'Direct entry slot count mismatch'; END IF;
 INSERT INTO public.tournament_doubles_draw_publications(competition_id,bracket_size,team_count) VALUES(p_competition_id,p_main,p_main);
 -- Main slots are reserved, not byes; the missing side cannot play until its Q section settles.
 FOR match_no IN 1..p_main/2 LOOP
   INSERT INTO public.tournament_doubles_matches(competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,team1_id,team2_id,status,schedule_reason)
   SELECT p_competition_id,1,public.doubles_round_label_v1(p_main,1),match_no,p_main,main_week,main_weekday,
    (SELECT id FROM public.tournament_doubles_teams WHERE competition_id=p_competition_id AND status='active' AND bracket_slot=match_no*2-1),
    (SELECT id FROM public.tournament_doubles_teams WHERE competition_id=p_competition_id AND status='active' AND bracket_slot=match_no*2),
    'scheduled',CASE WHEN mod(match_no,4)=0 THEN 'qualification_pending' ELSE 'standard' END;
 END LOOP;
 -- Seed four-team qualification sections using rank bands: top vs bottom, middle vs middle.
 FOR section IN 1..p_places LOOP
   INSERT INTO public.tournament_doubles_matches(competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,status)
   VALUES(p_competition_id,102,'Final qualification',section,p_places*4,q_week,q_weekday+1,'scheduled');
   team_a:=CASE WHEN section<=q_count THEN ids[direct_count+section] END;
   team_b:=CASE WHEN 3*p_places+section<=q_count THEN ids[direct_count+3*p_places+section] END;
   INSERT INTO public.tournament_doubles_matches(competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,team1_id,team2_id,status)
   VALUES(p_competition_id,101,'Qualification 1',section*2-1,p_places*4,q_week,q_weekday,team_a,team_b,'scheduled');
   team_a:=CASE WHEN p_places+section<=q_count THEN ids[direct_count+p_places+section] END;
   team_b:=CASE WHEN 2*p_places+section<=q_count THEN ids[direct_count+2*p_places+section] END;
   INSERT INTO public.tournament_doubles_matches(competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,team1_id,team2_id,status)
   VALUES(p_competition_id,101,'Qualification 1',section*2,p_places*4,q_week,q_weekday,team_a,team_b,'scheduled');
 END LOOP;
 FOR r IN SELECT id FROM public.tournament_doubles_matches WHERE competition_id=p_competition_id AND round_number=101 ORDER BY match_number LOOP
   PERFORM ace_doubles_review_private.ready_qualification_fixture_v1(r.id);
 END LOOP;
 FOR r IN SELECT id FROM public.tournament_doubles_matches WHERE competition_id=p_competition_id AND round_number=1 AND status='scheduled' AND team1_id IS NOT NULL AND team2_id IS NOT NULL AND scheduled_start_minute IS NULL ORDER BY match_number LOOP
   PERFORM public.schedule_doubles_match_v1(r.id);
 END LOOP;
 INSERT INTO public.tournament_doubles_entry_lifecycle(competition_id,draw_processed_at,updated_at) VALUES(p_competition_id,now(),now())
 ON CONFLICT(competition_id) DO UPDATE SET draw_processed_at=excluded.draw_processed_at,updated_at=now();
 RETURN jsonb_build_object('status','published','teams',direct_count+q_count,'bracket_size',p_main,'direct_entries',direct_count,'qualification_teams',q_count,'qualifier_slots',p_places);
END $$;
REVOKE ALL ON FUNCTION ace_doubles_review_private.qualifier_places_v1(uuid),ace_doubles_review_private.qualification_window_v1(uuid),ace_doubles_review_private.ready_qualification_fixture_v1(uuid),ace_doubles_review_private.advance_qualification_v1(uuid),ace_doubles_review_private.publish_qualified_doubles_draw_v1(uuid,integer,integer,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.allocate_doubles_entries_v1(p_competition_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_timeline jsonb;
  v_now bigint:=public.current_game_second_v1();
  v_draw_size integer;
  v_minimum integer;
  v_valid integer:=0;
  v_active integer:=0;
  v_alternate integer:=0;
  v_processed_at timestamptz:=clock_timestamp();
  r record;
  v_a jsonb;
  v_b jsonb;
  v_doubles_points integer;
  v_strength integer;
begin
  v_timeline:=public.get_tournament_doubles_entry_timeline_v1(p_competition_id);
  if not coalesce((v_timeline->>'enabled')::boolean,false) then
    return jsonb_build_object('status','doubles_disabled');
  end if;

  if v_now<(v_timeline->>'partnership_deadline_game_second')::bigint then
    return jsonb_build_object('status','not_due');
  end if;

  if exists(
    select 1
    from public.tournament_doubles_entry_lifecycle
    where competition_id=p_competition_id
      and allocation_processed_at is not null
  ) then
    return jsonb_build_object('status','already_allocated');
  end if;

  select ds.draw_size,ds.minimum_teams
  into v_draw_size,v_minimum
  from public.tournament_world_competitions wc
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ed.tournament_series_id
  where wc.id=p_competition_id;

  v_draw_size:=v_draw_size+3*coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0);

  for r in
    select *
    from public.tournament_doubles_teams
    where competition_id=p_competition_id
      and status='confirmed'
    for update
  loop
    v_a:=public.check_player_competition_availability_v1(r.player1_id,p_competition_id);
    v_b:=public.check_player_competition_availability_v1(r.player2_id,p_competition_id);

    if not coalesce((v_a->>'available')::boolean,false)
       or not coalesce((v_b->>'available')::boolean,false) then
      update public.tournament_doubles_teams
      set status='withdrawn',withdrawn_at=now(),entry_decided_at=v_processed_at,updated_at=now()
      where id=r.id;
      continue;
    end if;

    select coalesce(sum(dr.ranking_points),0)::integer
    into v_doubles_points
    from public.player_doubles_rankings dr
    where dr.player_id in (r.player1_id,r.player2_id);

    v_strength:=
      public.get_doubles_player_entry_strength_v1(r.player1_id,p_competition_id)
      +public.get_doubles_player_entry_strength_v1(r.player2_id,p_competition_id);

    update public.tournament_doubles_teams
    set combined_ranking_points_snapshot=coalesce(v_doubles_points,0),
        entry_strength_snapshot=coalesce(v_strength,0),
        updated_at=now()
    where id=r.id;

    v_valid:=v_valid+1;
  end loop;

  if v_valid<v_minimum then
    return jsonb_build_object(
      'status','insufficient_teams',
      'teams',v_valid,
      'minimum_teams',v_minimum
    );
  end if;

  with ranked as (
    select id,
           row_number() over(
             order by entry_strength_snapshot desc,
                      combined_ranking_points_snapshot desc,
                      created_at,
                      id
           ) rn
    from public.tournament_doubles_teams
    where competition_id=p_competition_id
      and status='confirmed'
  )
  update public.tournament_doubles_teams t
  set status=case when ranked.rn<=v_draw_size then 'active' else 'alternate' end,
      entry_decided_at=v_processed_at,
      updated_at=now()
  from ranked
  where ranked.id=t.id;

  select count(*) filter(where status='active'),
         count(*) filter(where status='alternate')
  into v_active,v_alternate
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and entry_decided_at=v_processed_at;

  insert into public.tournament_doubles_entry_lifecycle(
    competition_id,partnership_closed_at,allocation_processed_at,updated_at
  )
  values(p_competition_id,now(),v_processed_at,now())
  on conflict(competition_id) do update
  set partnership_closed_at=coalesce(public.tournament_doubles_entry_lifecycle.partnership_closed_at,excluded.partnership_closed_at),
      allocation_processed_at=excluded.allocation_processed_at,
      updated_at=now();

  for r in
    select id,status
    from public.tournament_doubles_teams
    where competition_id=p_competition_id
      and entry_decided_at=v_processed_at
      and status in ('active','alternate')
  loop
    if r.status='active' then
      perform public.notify_doubles_team_entry_v1(r.id,'doubles.entry.accepted','accepted');
    else
      perform public.notify_doubles_team_entry_v1(r.id,'doubles.entry.waitlisted','waitlisted');
    end if;
  end loop;

  return jsonb_build_object(
    'status','allocated',
    'accepted_teams',v_active,
    'waitlisted_teams',v_alternate,
    'draw_capacity',v_draw_size
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.publish_doubles_draw_v1(p_competition_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_series uuid;
  v_enabled boolean;
  v_draw_max smallint;
  v_bracket smallint:=4;
  v_min smallint;
  v_count integer;
  v_selected integer;
  v_start_week integer;
  v_team record;
  v_ready record;
  v_rank integer:=0;
  v_match integer;
  v_id uuid;
  v_created integer:=0;
  v_seed_limit integer;
  v_timeline jsonb;
  v_alloc jsonb;
begin
  if exists(
    select 1
    from public.tournament_doubles_draw_publications
    where competition_id=p_competition_id
  ) then
    return jsonb_build_object('status','already_published');
  end if;

  select e.tournament_series_id,ds.is_enabled,ds.draw_size,ds.minimum_teams,min(ss.season_week)
  into v_series,v_enabled,v_draw_max,v_min,v_start_week
  from public.tournament_world_competitions wc
  join public.tournament_editions e on e.id=wc.tournament_edition_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=e.tournament_series_id
  join public.tournament_schedule_slots ss on ss.tournament_edition_id=e.id
  where wc.id=p_competition_id
  group by e.tournament_series_id,ds.is_enabled,ds.draw_size,ds.minimum_teams;

  if not coalesce(v_enabled,false) then
    raise exception 'Doubles is not enabled for this tournament.';
  end if;

  v_timeline:=public.get_tournament_doubles_entry_timeline_v1(p_competition_id);
  if public.current_game_second_v1()<(v_timeline->>'draw_lock_game_second')::bigint then
    return jsonb_build_object('status','draw_not_due');
  end if;

  if not exists(
    select 1
    from public.tournament_doubles_entry_lifecycle
    where competition_id=p_competition_id
      and allocation_processed_at is not null
  ) then
    v_alloc:=public.allocate_doubles_entries_v1(p_competition_id);
    if coalesce(v_alloc->>'status','') not in ('allocated','already_allocated') then
      return v_alloc;
    end if;
  end if;

  select count(*) into v_count
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and status='active';

  if v_count<v_min then
    return jsonb_build_object(
      'status','insufficient_teams',
      'team_count',v_count,
      'minimum_teams',v_min
    );
  end if;

  if v_count>v_draw_max and coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0)>0 then
    return ace_doubles_review_private.publish_qualified_doubles_draw_v1(p_competition_id,v_draw_max,ace_doubles_review_private.qualifier_places_v1(p_competition_id),v_count);
  end if;
  v_selected:=least(v_count,v_draw_max);

  while v_bracket<v_selected loop
    v_bracket:=(v_bracket*2)::smallint;
  end loop;
  v_bracket:=least(v_bracket,v_draw_max)::smallint;
  v_seed_limit:=least(8,greatest(1,v_bracket/4));

  update public.tournament_doubles_teams
  set seed_number=null,bracket_slot=null,updated_at=now()
  where competition_id=p_competition_id
    and status='active';

  for v_team in
    select id
    from public.tournament_doubles_teams
    where competition_id=p_competition_id
      and status='active'
    order by
      entry_strength_snapshot desc,
      combined_ranking_points_snapshot desc,
      created_at,
      id
    limit v_selected
  loop
    v_rank:=v_rank+1;
    update public.tournament_doubles_teams
    set seed_number=case when v_rank<=v_seed_limit then v_rank::smallint else null end,
        bracket_slot=case
          when v_rank<=v_bracket/2 then (v_rank*2-1)::smallint
          else ((v_bracket-v_rank+1)*2)::smallint
        end,
        updated_at=now()
    where id=v_team.id;
  end loop;

  insert into public.tournament_doubles_draw_publications(
    competition_id,bracket_size,team_count
  )
  values(p_competition_id,v_bracket,v_selected);

  for v_match in 1..(v_bracket/2) loop
    insert into public.tournament_doubles_matches(
      competition_id,round_number,round_label,match_number,bracket_size,
      scheduled_season_week,scheduled_day,team1_id,team2_id,status
    )
    values(
      p_competition_id,
      1,
      public.doubles_round_label_v1(v_bracket,1),
      v_match,
      v_bracket,
      v_start_week,
      1,
      (
        select id
        from public.tournament_doubles_teams
        where competition_id=p_competition_id
          and status='active'
          and bracket_slot=v_match*2-1
      ),
      (
        select id
        from public.tournament_doubles_teams
        where competition_id=p_competition_id
          and status='active'
          and bracket_slot=v_match*2
      ),
      'scheduled'
    )
    returning id into v_id;
    v_created:=v_created+1;
  end loop;

  update public.tournament_doubles_matches
  set status=case when team1_id is null and team2_id is null then 'cancelled' else 'bye' end,
      winner_team_id=case
        when (team1_id is null)<>(team2_id is null) then coalesce(team1_id,team2_id)
        else null
      end,
      completion_reason=case
        when (team1_id is null)<>(team2_id is null) then 'draw_bye'
        else 'empty_draw_slot'
      end,
      completed_at=now(),
      updated_at=now()
  where competition_id=p_competition_id
    and round_number=1
    and status='scheduled'
    and (team1_id is null or team2_id is null);

  for v_ready in
    select id
    from public.tournament_doubles_matches
    where competition_id=p_competition_id
      and round_number=1
      and status='scheduled'
      and team1_id is not null
      and team2_id is not null
  loop
    perform public.schedule_doubles_match_v1(v_ready.id);
  end loop;

  insert into public.tournament_doubles_entry_lifecycle(
    competition_id,draw_processed_at,updated_at
  )
  values(p_competition_id,now(),now())
  on conflict(competition_id) do update
  set draw_processed_at=excluded.draw_processed_at,
      updated_at=now();

  return jsonb_build_object(
    'status','published',
    'teams',v_selected,
    'bracket_size',v_bracket,
    'maximum_draw_size',v_draw_max,
    'first_round_matches',v_created,
    'byes',greatest(v_bracket-v_selected,0)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.advance_doubles_bracket_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_max integer;v_next_no integer;v_next_id uuid;v_loser uuid;v_feeders integer;v_t1 uuid;v_t2 uuid;v_s1 text;v_s2 text;
begin
  if new.status not in ('completed','walkover','bye','cancelled') then return new; end if;
  if tg_op='UPDATE' and old.status is not distinct from new.status and old.winner_team_id is not distinct from new.winner_team_id then return new; end if;
  if new.round_number in (101,102) then
    perform ace_doubles_review_private.advance_qualification_v1(new.id);return new;
  end if;
  v_max:=ceil(log(2::numeric,greatest(new.bracket_size,2)::numeric))::integer;
  if new.winner_team_id is not null then
    v_loser:=case when new.team1_id=new.winner_team_id then new.team2_id when new.team2_id=new.winner_team_id then new.team1_id else null end;
    if v_loser is not null then update public.tournament_doubles_teams set status=case when status='withdrawn' then 'withdrawn' else 'eliminated' end,updated_at=now() where id=v_loser; end if;
  end if;
  if new.round_number<v_max then
    v_next_no:=(new.match_number+1)/2;
    select id into v_next_id from public.tournament_doubles_matches where competition_id=new.competition_id and round_number=new.round_number+1 and match_number=v_next_no;
    if v_next_id is null then
      insert into public.tournament_doubles_matches(competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,status)
      values(new.competition_id,new.round_number+1,public.doubles_round_label_v1(new.bracket_size,new.round_number+1),v_next_no,new.bracket_size,new.scheduled_season_week,least(7,new.scheduled_day+1),'scheduled')
      on conflict(competition_id,round_number,match_number) do nothing returning id into v_next_id;
      if v_next_id is null then select id into v_next_id from public.tournament_doubles_matches where competition_id=new.competition_id and round_number=new.round_number+1 and match_number=v_next_no; end if;
    end if;
    if new.winner_team_id is not null then
      if mod(new.match_number,2)=1 then update public.tournament_doubles_matches set team1_id=new.winner_team_id,updated_at=now() where id=v_next_id;
      else update public.tournament_doubles_matches set team2_id=new.winner_team_id,updated_at=now() where id=v_next_id; end if;
    end if;
    select count(*) into v_feeders from public.tournament_doubles_matches f
    where f.competition_id=new.competition_id and f.round_number=new.round_number and f.match_number in (v_next_no*2-1,v_next_no*2)
      and f.status in ('completed','walkover','bye','cancelled');
    if v_feeders=2 then
      select team1_id,team2_id into v_t1,v_t2 from public.tournament_doubles_matches where id=v_next_id;
      if v_t1 is null and v_t2 is null then
        update public.tournament_doubles_matches set status='cancelled',completed_at=now(),updated_at=now() where id=v_next_id and status='scheduled';
      elsif (v_t1 is null)<>(v_t2 is null) then
        update public.tournament_doubles_matches set status='bye',winner_team_id=coalesce(v_t1,v_t2),completed_at=now(),updated_at=now() where id=v_next_id and status='scheduled';
      else
        select status into v_s1 from public.tournament_doubles_teams where id=v_t1;select status into v_s2 from public.tournament_doubles_teams where id=v_t2;
        if v_s1='withdrawn' and v_s2<>'withdrawn' then update public.tournament_doubles_matches set status='walkover',winner_team_id=v_t2,completion_reason='team_withdrawal',completed_at=now(),updated_at=now() where id=v_next_id;
        elsif v_s2='withdrawn' and v_s1<>'withdrawn' then update public.tournament_doubles_matches set status='walkover',winner_team_id=v_t1,completion_reason='team_withdrawal',completed_at=now(),updated_at=now() where id=v_next_id;
        elsif v_s1='withdrawn' and v_s2='withdrawn' then update public.tournament_doubles_matches set status='cancelled',completion_reason='both_teams_withdrawn',completed_at=now(),updated_at=now() where id=v_next_id;
        else perform public.schedule_doubles_match_v1(v_next_id); end if;
      end if;
    end if;
  elsif new.winner_team_id is not null then
    update public.tournament_doubles_teams set status='champion',updated_at=now() where id=new.winner_team_id;
  end if;
  return new;
end;$function$;

CREATE OR REPLACE FUNCTION public.finalize_doubles_team_result_v1(p_match_id uuid, p_team_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  m public.tournament_doubles_matches%rowtype;t public.tournament_doubles_teams%rowtype;v_series uuid;v_category text;v_name text;v_season integer;v_world text;v_stage text;v_code text;v_points integer:=0;v_team_prize bigint:=0;v_player_prize bigint:=0;v_publish integer;v_abs integer;v_player uuid;v_type text;
begin
  select * into m from public.tournament_doubles_matches where id=p_match_id;select * into t from public.tournament_doubles_teams where id=p_team_id;
  if m.id is null or t.id is null or m.status not in ('completed','walkover') or m.winner_team_id is null then return jsonb_build_object('status','not_final'); end if;
  if p_team_id not in (m.team1_id,m.team2_id) then raise exception 'Team is not in this match.'; end if;
  select e.tournament_series_id,ts.category_code,ts.name,e.season_number,wc.world into v_series,v_category,v_name,v_season,v_world
  from public.tournament_world_competitions wc join public.tournament_editions e on e.id=wc.tournament_edition_id join public.tournament_series ts on ts.id=e.tournament_series_id where wc.id=m.competition_id;
  if p_team_id=m.winner_team_id then
    if lower(m.round_label)<>'final' then return jsonb_build_object('status','still_active'); end if;
    v_stage:='winner';v_code:='champion';
  else
    if m.round_number in (101,102) then
      v_stage:=case when m.round_number=101 then 'qualification_round_1' else 'qualification_final' end;v_code:=v_stage;
    else
    v_stage:=case lower(m.round_label) when 'final' then 'runner_up' when 'semifinal' then 'semifinal' when 'quarterfinal' then 'quarterfinal' when 'round of 16' then 'round_16' when 'round of 32' then 'round_32' when 'round of 64' then 'round_64' else 'other' end;v_code:=v_stage;
    end if;
  end if;
  select coalesce(points,0) into v_points from public.tournament_doubles_ranking_point_rules where world=v_world and category_code=v_category and stage_code=v_stage;
  select coalesce(team_prize_usd,0) into v_team_prize from public.tournament_doubles_prize_payouts where tournament_series_id=v_series and world=v_world and stage_code=v_stage;
  if m.round_number in (101,102) then v_points:=coalesce(v_points,0);v_team_prize:=coalesce(v_team_prize,0);end if;
  v_player_prize:=floor(v_team_prize/2.0)::bigint;
  select public.training_camp_week_start_absolute_v1(v_season,max(ss.season_week)::smallint)+7 into v_publish
  from public.tournament_world_competitions wc join public.tournament_editions e on e.id=wc.tournament_edition_id join public.tournament_schedule_slots ss on ss.tournament_edition_id=e.id where wc.id=m.competition_id;
  v_abs:=public.training_camp_week_start_absolute_v1(v_season,m.scheduled_season_week::smallint)+m.scheduled_day-1;
  foreach v_player in array array[t.player1_id,t.player2_id] loop
    insert into public.player_doubles_tournament_results(player_id,team_id,competition_id,world,result_code,result_stage_code,ranking_points_earned,team_prize_money_earned,player_prize_money_earned,ranking_publish_status,ranking_publish_absolute_day,completed_at,updated_at)
    values(v_player,t.id,m.competition_id,v_world,v_code,v_stage,v_points,v_team_prize,v_player_prize,'pending',v_publish,coalesce(m.completed_at,now()),now())
    on conflict(player_id,competition_id) do update set team_id=excluded.team_id,result_code=excluded.result_code,result_stage_code=excluded.result_stage_code,ranking_points_earned=excluded.ranking_points_earned,team_prize_money_earned=excluded.team_prize_money_earned,player_prize_money_earned=excluded.player_prize_money_earned,ranking_publish_absolute_day=excluded.ranking_publish_absolute_day,completed_at=excluded.completed_at,updated_at=now();
    select player_type into v_type from public.players where id=v_player;
    if v_type='human' and v_player_prize>0 then
      perform public.post_career_finance_transaction_v1(v_player,v_player_prize,'prize_money','doubles_'||v_stage,format('%s — Doubles %s prize money',v_name,initcap(replace(v_stage,'_',' '))),'doubles_tournament_result',m.competition_id::text,'doubles-prize:'||m.competition_id::text||':'||v_player::text,jsonb_build_object('tournament_name',v_name,'discipline','doubles','team_id',t.id,'stage_code',v_stage,'team_prize_usd',v_team_prize,'split_pct',50,'taxable',true),false,v_abs);
    end if;
  end loop;
  return jsonb_build_object('status','finalized','stage_code',v_stage,'ranking_points_earned',v_points,'team_prize_money_earned',v_team_prize,'player_prize_money_earned',v_player_prize,'ranking_publish_absolute_day',v_publish);
end;$function$;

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
   coalesce(ace_doubles_review_private.singles_main_start_day_v1(wc.id),main_phase.main_start,w.start_absolute_day),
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
  end if;
  v_base:=(v_season-1)*366+2;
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
end;$function$;

CREATE OR REPLACE FUNCTION public.process_due_doubles_matches_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 m record;
 v_now bigint;
 v_started integer:=0;
 v_held integer:=0;
 v_rebooked integer:=0;
 v_failed integer:=0;
 v_players uuid[];
 v_player uuid;
 v_conflict boolean;
 v_result jsonb;
 v_recovery integer;
 v_main_first_week integer;
 v_main_last_week integer;
 v_main_start_day integer;
 v_q_start integer;v_q_end integer;v_booked_day integer;
BEGIN
 -- Serialize singles and doubles starts in the same database transaction.
 PERFORM pg_advisory_xact_lock(171106,20261117);
 v_now:=public.current_game_second_v1();
 FOR m IN SELECT id FROM public.tournament_doubles_matches
     WHERE status='scheduled' AND scheduled_start_minute IS NULL
       AND team1_id IS NOT NULL AND team2_id IS NOT NULL
     ORDER BY created_at LIMIT 50
 LOOP
   PERFORM public.schedule_doubles_match_v1(m.id);
 END LOOP;

 FOR m IN
   SELECT dm.id,dm.competition_id,dm.round_number,dm.scheduled_season_week,dm.scheduled_day,
          dm.scheduled_start_minute,dm.court_number,
          coalesce(dm.estimated_duration_minutes,105) duration_minutes,
          ed.season_number,
          coalesce(ds.minimum_recovery_minutes,60) recovery_minutes,
          t1.player1_id p1,t1.player2_id p2,t2.player1_id p3,t2.player2_id p4
   FROM public.tournament_doubles_matches dm
   JOIN public.tournament_world_competitions wc ON wc.id=dm.competition_id
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_series ts ON ts.id=ed.tournament_series_id
   JOIN public.tournament_doubles_settings ds ON ds.tournament_series_id=ts.id
   JOIN public.tournament_doubles_teams t1 ON t1.id=dm.team1_id
   JOIN public.tournament_doubles_teams t2 ON t2.id=dm.team2_id
   WHERE dm.status='scheduled' AND dm.team1_id IS NOT NULL AND dm.team2_id IS NOT NULL
      AND dm.scheduled_start_minute IS NOT NULL
      AND public.doubles_match_game_second_v1(dm.id)<=v_now
   ORDER BY public.doubles_match_game_second_v1(dm.id),dm.id LIMIT 25
 LOOP
   v_players:=array[m.p1,m.p2,m.p3,m.p4];
   -- Preserve the deployed main-draw week correction before the routing decision.
   SELECT min(sl.season_week),max(sl.season_week) INTO v_main_first_week,v_main_last_week
   FROM public.tournament_world_competitions wc
   JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
   JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
   WHERE wc.id=m.competition_id AND sl.phase='main_draw';
   v_main_start_day:=ace_doubles_review_private.singles_main_start_day_v1(m.competition_id);
   v_booked_day:=(m.season_number-1)*366+2+(m.scheduled_season_week-1)*7+m.scheduled_day-1;
   v_q_start:=NULL;v_q_end:=NULL;
   IF m.round_number IN (101,102) THEN SELECT start_day,end_day INTO v_q_start,v_q_end FROM ace_doubles_review_private.qualification_window_v1(m.competition_id); END IF;
   IF (m.round_number IN (101,102) AND (v_q_start IS NULL OR v_booked_day NOT BETWEEN v_q_start AND v_q_end))
      OR (m.round_number NOT IN (101,102) AND ((v_main_first_week IS NOT NULL AND m.scheduled_season_week NOT BETWEEN v_main_first_week AND v_main_last_week)
      OR (v_main_start_day IS NOT NULL AND v_booked_day<v_main_start_day))) THEN
     UPDATE public.tournament_doubles_matches SET scheduled_start_minute=NULL,court_number=NULL,schedule_reason='conflict_pending',updated_at=now() WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1; ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;
   -- A live singles replay is still a real occupied match, regardless of
   -- how far the game clock advanced while the replay was playing.
   IF EXISTS (
     SELECT 1 FROM public.tournament_matches sm
     WHERE sm.status='in_progress'
       AND (
         sm.player1_id=ANY(v_players) OR sm.player2_id=ANY(v_players)
         OR (sm.competition_id=m.competition_id AND sm.court_number=m.court_number)
       )
   ) THEN
     v_held:=v_held+1;
     CONTINUE;
   END IF;

   v_conflict:=false;
   FOREACH v_player IN ARRAY v_players LOOP
     IF v_player IS NULL THEN CONTINUE; END IF;
     IF public.player_match_slot_conflict_v1(
       v_player,m.competition_id,m.season_number,m.scheduled_season_week,
       m.scheduled_day,m.scheduled_start_minute,m.duration_minutes,
       m.recovery_minutes,m.id
     ) THEN
       v_conflict:=true; EXIT;
     END IF;
   END LOOP;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_matches sm
       LEFT JOIN public.tournament_match_simulations sim ON sim.match_id=sm.id
       WHERE sm.competition_id=m.competition_id
         AND sm.court_number=m.court_number
         AND sm.scheduled_season_week=m.scheduled_season_week
         AND sm.scheduled_day=m.scheduled_day
         AND sm.status IN ('scheduled','in_progress','completed')
         AND sm.player1_id IS NOT NULL AND sm.player2_id IS NOT NULL
         AND sm.scheduled_start_minute IS NOT NULL
         AND sm.scheduled_start_minute<=m.scheduled_start_minute
         AND m.scheduled_start_minute <
             sm.scheduled_start_minute+
             coalesce(sm.actual_duration_minutes,
               case when sim.match_id is not null
                 then public.simulated_tennis_duration_minutes_v1(sim.total_games,sim.total_points) end,
               sm.estimated_duration_minutes,150)+15
      ) INTO v_conflict;
   END IF;

   IF NOT v_conflict THEN
      SELECT EXISTS(
       SELECT 1 FROM public.tournament_doubles_matches dm2
       WHERE dm2.competition_id=m.competition_id AND dm2.id<>m.id
         AND dm2.court_number=m.court_number
         AND dm2.scheduled_season_week=m.scheduled_season_week
         AND dm2.scheduled_day=m.scheduled_day
         AND dm2.status IN ('scheduled','completed')
         AND dm2.scheduled_start_minute IS NOT NULL
         AND (dm2.scheduled_start_minute<m.scheduled_start_minute
              OR (dm2.scheduled_start_minute=m.scheduled_start_minute AND dm2.id<m.id))
         AND m.scheduled_start_minute <
              dm2.scheduled_start_minute+
              coalesce(dm2.actual_duration_minutes,dm2.estimated_duration_minutes,105)+15
      ) INTO v_conflict;
   END IF;

   IF v_conflict THEN
     UPDATE public.tournament_doubles_matches
       SET scheduled_start_minute=NULL,court_number=NULL,
           schedule_reason='conflict_pending',updated_at=now()
       WHERE id=m.id AND status='scheduled';
     v_result:=public.schedule_doubles_match_v1(m.id);
     IF v_result->>'status'='scheduled' THEN v_rebooked:=v_rebooked+1;
     ELSE v_failed:=v_failed+1; END IF;
     CONTINUE;
   END IF;

   v_result:=ace_doubles_review_private.route_due_v1(m.id);
   IF v_result->>'status' IN ('reserved','completed') THEN v_started:=v_started+1;
   ELSE v_held:=v_held+1; END IF;
 END LOOP;
 RETURN jsonb_build_object('processed',v_started,'held_live',v_held,
                           'rescheduled',v_rebooked,'no_safe_slot',v_failed);
END;
$function$;

CREATE OR REPLACE FUNCTION public.seed_ai_doubles_partner_marketplace_v1(p_competition_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_world text;
  v_draw_size integer;
  v_timeline jsonb;
  v_now bigint:=public.current_game_second_v1();
  v_inserted integer:=0;
begin
  select wc.world,ds.draw_size
  into v_world,v_draw_size
  from public.tournament_world_competitions wc
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ed.tournament_series_id
  where wc.id=p_competition_id
    and ds.is_enabled;

  if v_world is null then return 0; end if;
  v_draw_size:=v_draw_size+3*coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0);

  v_timeline:=public.get_tournament_doubles_entry_timeline_v1(p_competition_id);
  if v_now<(v_timeline->>'registration_open_game_second')::bigint
     or v_now>=(v_timeline->>'partnership_deadline_game_second')::bigint then
    return 0;
  end if;

  with pool as (
    select
      p.id,
      te.draw_type,
      coalesce(te.ranking_position_snapshot,999999) ranking_position,
      ((hashtextextended(p.id::text||':'||p_competition_id::text,0)%100000)+100000)%100000 as hash_bucket
    from public.tournament_entries te
    join public.players p on p.id=te.player_id
    where te.competition_id=p_competition_id
      and te.entry_status='active'
      and te.draw_type in ('qualification','main_draw')
      and p.world=v_world
      and p.player_type='ai'
      and p.moderation_status<>'rejected'
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
  ),
  ranked as (
    select
      pool.*,
      row_number() over(
        partition by draw_type
        order by hash_bucket,ranking_position desc,id
      ) rn,
      count(*) over(partition by draw_type) cnt
    from pool
  ),
  selected as (
    select *
    from ranked
    where
      (draw_type='qualification' and rn<=ceil(cnt*0.40)::integer)
      or
      (draw_type='main_draw' and rn<=floor(cnt*0.15)::integer)
    order by
      case when draw_type='qualification' then 0 else 1 end,
      rn
    limit greatest(0,coalesce(v_draw_size,16)*2)
  )
  insert into public.tournament_doubles_partner_listings(
    competition_id,player_id,owner_user_id,status,created_at,updated_at,closed_at
  )
  select p_competition_id,id,null,'active',now(),now(),null
  from selected
  on conflict(competition_id,player_id) do update
  set owner_user_id=null,
      status=case
        when public.tournament_doubles_partner_listings.status='matched'
          then public.tournament_doubles_partner_listings.status
        else 'active'
      end,
      updated_at=now(),
      closed_at=case
        when public.tournament_doubles_partner_listings.status='matched'
          then public.tournament_doubles_partner_listings.closed_at
        else null
      end;

  get diagnostics v_inserted=row_count;
  return v_inserted;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pair_ai_doubles_teams_v1(p_competition_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_draw_size integer;
  v_existing integer;
  v_needed integer;
  v_p1 uuid;
  v_p2 uuid;
  v_team uuid;
  v_created integer:=0;
begin
  select ds.draw_size into v_draw_size
  from public.tournament_world_competitions wc
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ed.tournament_series_id
  where wc.id=p_competition_id
    and ds.is_enabled;

  if v_draw_size is null then return 0; end if;
  v_draw_size:=v_draw_size+3*coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0);

  select count(*) into v_existing
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and status in ('confirmed','active','alternate');

  v_needed:=greatest(0,v_draw_size-v_existing);

  while v_needed>0 loop
    v_p1:=null;
    v_p2:=null;

    select l.player_id into v_p1
    from public.tournament_doubles_partner_listings l
    join public.players p on p.id=l.player_id
    where l.competition_id=p_competition_id
      and l.status='active'
      and p.player_type='ai'
      and (
        exists(
          select 1 from public.tournament_entries te
          where te.competition_id=p_competition_id
            and te.player_id=p.id
            and te.entry_status='active'
        )
        or exists(
          select 1 from public.tournament_applications ta
          where ta.competition_id=p_competition_id
            and ta.player_id=p.id
            and ta.status='applied'
        )
      )
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
    order by public.get_doubles_player_entry_strength_v1(p.id,p_competition_id) desc,p.id
    limit 1;

    exit when v_p1 is null;

    select l.player_id into v_p2
    from public.tournament_doubles_partner_listings l
    join public.players p on p.id=l.player_id
    where l.competition_id=p_competition_id
      and l.status='active'
      and p.player_type='ai'
      and l.player_id<>v_p1
      and (
        exists(
          select 1 from public.tournament_entries te
          where te.competition_id=p_competition_id
            and te.player_id=p.id
            and te.entry_status='active'
        )
        or exists(
          select 1 from public.tournament_applications ta
          where ta.competition_id=p_competition_id
            and ta.player_id=p.id
            and ta.status='applied'
        )
      )
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
    order by public.get_doubles_player_entry_strength_v1(p.id,p_competition_id) desc,p.id
    limit 1;

    exit when v_p2 is null;

    begin
      v_team:=public.create_doubles_team_internal_v1(
        p_competition_id,v_p1,v_p2,'ai_same_tournament_pool'
      );

      update public.tournament_doubles_partner_listings
      set status='matched',closed_at=now(),updated_at=now()
      where competition_id=p_competition_id
        and player_id in (v_p1,v_p2)
        and status='active';

      v_created:=v_created+1;
      v_needed:=v_needed-1;
    exception when others then
      update public.tournament_doubles_partner_listings
      set status='expired',closed_at=now(),updated_at=now()
      where competition_id=p_competition_id
        and player_id in (v_p1,v_p2)
        and status='active';
    end;
  end loop;

  return v_created;
end;
$function$;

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
     or v_category not in ('tour_250','tour_500','masters_1000','grand_slam_2000') then
    return 0;
  end if;

  v_timeline:=public.get_tournament_doubles_entry_timeline_v1(p_competition_id);
  if v_now < (v_timeline->>'partnership_deadline_game_second')::bigint - 300
     or v_now >= (v_timeline->>'partnership_deadline_game_second')::bigint then
    return 0;
  end if;

  select count(*) into v_existing
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and status in ('confirmed','active','alternate');

  v_needed:=greatest(0,coalesce(v_draw_size,0)+3*coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0)-v_existing);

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
      and p.player_type='ai'
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
    order by
      case te.draw_type when 'qualification' then 0 else 1 end,
      coalesce(te.ranking_position_snapshot,999999) desc,
      p.id
    limit 1;

    -- Only when the same-event pool is exhausted may a truly free AI be added.
    if v_p1 is null then
      select p.id into v_p1
      from public.players p
      where p.world=v_world
        and p.player_type='ai'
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
      order by p.id
      limit 1;
    end if;

    exit when v_p1 is null;

    select p.id into v_p2
    from public.tournament_entries te
    join public.players p on p.id=te.player_id
    where te.competition_id=p_competition_id
      and te.entry_status='active'
      and te.draw_type in ('qualification','main_draw')
      and p.player_type='ai'
      and p.id<>v_p1
      and not exists(
        select 1 from public.tournament_doubles_teams t
        where t.competition_id=p_competition_id
          and t.status in ('confirmed','active','alternate')
          and (t.player1_id=p.id or t.player2_id=p.id)
      )
    order by
      case te.draw_type when 'qualification' then 0 else 1 end,
      coalesce(te.ranking_position_snapshot,999999) desc,
      p.id
    limit 1;

    if v_p2 is null then
      select p.id into v_p2
      from public.players p
      where p.world=v_world
        and p.player_type='ai'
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
      order by p.id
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
      exit;
    end;
  end loop;

  return v_created;
end;
$function$;

CREATE OR REPLACE FUNCTION public.promote_doubles_alternate_v1(p_competition_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_capacity integer;
  v_active integer;
  v_team uuid;
begin
  if exists(
    select 1 from public.tournament_doubles_draw_publications
    where competition_id=p_competition_id
  ) then return null; end if;

  select ds.draw_size
  into v_capacity
  from public.tournament_world_competitions wc
  join public.tournament_editions ed on ed.id=wc.tournament_edition_id
  join public.tournament_doubles_settings ds on ds.tournament_series_id=ed.tournament_series_id
  where wc.id=p_competition_id;

  select count(*) into v_active
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and status='active';

  if v_active>=coalesce(v_capacity,0)+3*coalesce(ace_doubles_review_private.qualifier_places_v1(p_competition_id),0) then return null; end if;

  select id into v_team
  from public.tournament_doubles_teams
  where competition_id=p_competition_id
    and status='alternate'
  order by entry_strength_snapshot desc,combined_ranking_points_snapshot desc,created_at,id
  limit 1
  for update;

  if v_team is null then return null; end if;

  update public.tournament_doubles_teams
  set status='active',entry_decided_at=now(),updated_at=now()
  where id=v_team;

  perform public.notify_doubles_team_entry_v1(v_team,'doubles.entry.accepted','accepted_from_alternate');

  return v_team;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_tournament_doubles_draw_v1(p_competition_id uuid)
 RETURNS TABLE(match_id uuid, discipline text, round_number smallint, round_label text, match_number smallint, bracket_size smallint, scheduled_season_week integer, scheduled_day smallint, scheduled_start_minute smallint, court_number smallint, schedule_reason text, match_status text, team1_id uuid, team1_player1_id uuid, team1_player1_first_name text, team1_player1_last_name text, team1_player2_id uuid, team1_player2_first_name text, team1_player2_last_name text, team2_id uuid, team2_player1_id uuid, team2_player1_first_name text, team2_player1_last_name text, team2_player2_id uuid, team2_player2_first_name text, team2_player2_last_name text, winner_team_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 select m.id,case when m.round_number in (101,102) then 'doubles_qualification' else 'doubles' end::text,m.round_number,m.round_label,m.match_number,m.bracket_size,m.scheduled_season_week,m.scheduled_day,m.scheduled_start_minute,m.court_number,m.schedule_reason,m.status,
        t1.id,p11.id,p11.first_name,p11.last_name,p12.id,p12.first_name,p12.last_name,
        t2.id,p21.id,p21.first_name,p21.last_name,p22.id,p22.first_name,p22.last_name,m.winner_team_id
 from public.tournament_doubles_matches m
 left join public.tournament_doubles_teams t1 on t1.id=m.team1_id left join public.players p11 on p11.id=t1.player1_id left join public.players p12 on p12.id=t1.player2_id
 left join public.tournament_doubles_teams t2 on t2.id=m.team2_id left join public.players p21 on p21.id=t2.player1_id left join public.players p22 on p22.id=t2.player2_id
 where m.competition_id=p_competition_id order by m.round_number,m.match_number;
$function$;

CREATE OR REPLACE FUNCTION public.get_tournament_doubles_core_v1(p_competition_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  select jsonb_build_object(
    'competition_id',wc.id,'world',wc.world,'enabled',coalesce(ds.is_enabled,false),'draw_size',ds.draw_size,'qualification_capacity',4*coalesce(ace_doubles_review_private.qualifier_places_v1(wc.id),0),'qualifier_slots',coalesce(ace_doubles_review_private.qualifier_places_v1(wc.id),0),'minimum_teams',ds.minimum_teams,
    'confirmed_teams',(select count(*) from public.tournament_doubles_teams t where t.competition_id=wc.id and t.status in ('confirmed','active')),
    'draw_published',exists(select 1 from public.tournament_doubles_draw_publications dp where dp.competition_id=wc.id),
    'fatigue_multiplier',ds.fatigue_multiplier,'equipment_wear_multiplier',ds.equipment_wear_multiplier,'minimum_recovery_minutes',ds.minimum_recovery_minutes,
    'announced_team_prize_pool_usd',coalesce((select sum(pp.team_prize_usd*case pp.stage_code when 'winner' then 1 when 'runner_up' then 1 when 'semifinal' then 2 when 'quarterfinal' then 4 when 'round_16' then 8 when 'round_32' then 16 when 'round_64' then 32 else 0 end) from public.tournament_doubles_prize_payouts pp where pp.tournament_series_id=e.tournament_series_id and pp.world=wc.world),0),
    'winner_points',coalesce((select points from public.tournament_doubles_ranking_point_rules rr where rr.world=wc.world and rr.category_code=ts.category_code and rr.stage_code='winner'),0),
    'reward_rows',coalesce((select jsonb_agg(jsonb_build_object('stage_code',rr.stage_code,'stage_label',rr.stage_label,'ranking_points',rr.points,'team_prize_usd',coalesce(pp.team_prize_usd,0),'player_prize_usd',floor(coalesce(pp.team_prize_usd,0)/2.0)::bigint) order by rr.sort_order) from public.tournament_doubles_ranking_point_rules rr left join public.tournament_doubles_prize_payouts pp on pp.tournament_series_id=e.tournament_series_id and pp.world=wc.world and pp.stage_code=rr.stage_code where rr.world=wc.world and rr.category_code=ts.category_code and rr.min_draw_size<=coalesce(ds.draw_size,0)),'[]'::jsonb)
  ) into v
  from public.tournament_world_competitions wc join public.tournament_editions e on e.id=wc.tournament_edition_id join public.tournament_series ts on ts.id=e.tournament_series_id left join public.tournament_doubles_settings ds on ds.tournament_series_id=e.tournament_series_id
  where wc.id=p_competition_id;
  return coalesce(v,jsonb_build_object('competition_id',p_competition_id,'enabled',false));
end;$function$;
