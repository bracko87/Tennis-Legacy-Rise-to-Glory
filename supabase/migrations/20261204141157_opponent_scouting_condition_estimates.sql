CREATE OR REPLACE FUNCTION public.get_player_scouting_report_v1(p_target_player_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_me public.players%rowtype;
  v_target public.players%rowtype;
  sk public.player_skills%rowtype;
  mysk public.player_skills%rowtype;
  v_staff public.staff_members%rowtype;
  v_contract public.player_staff_contracts%rowtype;
  v_effects jsonb;
  v_base_margin integer:=10;
  v_margin integer:=10;
  v_attrs jsonb:='{}'::jsonb;
  v_observations jsonb:='[]'::jsonb;
  v_recommendations jsonb:='[]'::jsonb;
  v_strength text;
  v_weakness text;
  v_match_id uuid;
  v_task public.player_opponent_scouting_tasks%rowtype;
  v_now bigint:=public.current_game_second_v1();
  v_prep_hours numeric:=0;
  v_time_factor numeric:=0.70;
  v_stage text:='general';
  v_confidence integer:=0;
  k text;
  v integer;
  v_condition_width integer;
  v_condition_low integer;
begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;

  select * into v_me
  from public.players
  where owner_user_id=auth.uid()
    and player_type='human'
  limit 1;

  if v_me.id is null then raise exception 'Player not found.'; end if;

  select * into v_target
  from public.players
  where id=p_target_player_id
    and moderation_status<>'rejected';

  if v_target.id is null then raise exception 'Target player not found.'; end if;

  if v_target.id=v_me.id then
    return jsonb_build_object(
      'available',false,
      'reason','Use your Skills page for exact personal attributes.',
      'playing_hand',v_target.playing_hand,
      'preferred_surface',v_target.preferred_surface,
      'playing_style',v_target.playing_style
    );
  end if;

  select c.*
  into v_contract
  from public.player_staff_contracts c
  where c.player_id=v_me.id
    and c.role='performance_analyst'
    and c.status='active'
  order by c.signed_at desc
  limit 1;

  if v_contract.id is not null then
    select s.*
    into v_staff
    from public.staff_members s
    where s.id=v_contract.staff_id;
  end if;

  if v_contract.id is null then
    return jsonb_build_object(
      'available',false,
      'reason','Hire a Performance Analyst to unlock opponent estimates.',
      'playing_hand',v_target.playing_hand,
      'preferred_surface',v_target.preferred_surface,
      'playing_style',v_target.playing_style
    );
  end if;

  select m.id
  into v_match_id
  from public.tournament_matches m
  where m.status='scheduled'
    and (
      (m.player1_id=v_me.id and m.player2_id=v_target.id)
      or (m.player2_id=v_me.id and m.player1_id=v_target.id)
    )
    and public.tournament_match_game_second_v1(m.id)>v_now
  order by public.tournament_match_game_second_v1(m.id)
  limit 1;

  if v_match_id is not null then
    insert into public.player_opponent_scouting_tasks(
      player_id,target_player_id,match_id,analyst_staff_id,started_game_second
    ) values(
      v_me.id,v_target.id,v_match_id,v_staff.id,v_now
    )
    on conflict(player_id,match_id) do update
      set analyst_staff_id=excluded.analyst_staff_id,
          target_player_id=excluded.target_player_id,
          updated_at=now();

    select * into v_task
    from public.player_opponent_scouting_tasks
    where player_id=v_me.id and match_id=v_match_id;

    v_prep_hours:=greatest(0,(v_now-v_task.started_game_second)::numeric/3600.0);

    if v_prep_hours<6 then
      v_stage:='quick';
      v_time_factor:=0.55;
    elsif v_prep_hours<12 then
      v_stage:='partial';
      v_time_factor:=0.70;
    elsif v_prep_hours<24 then
      v_stage:='normal';
      v_time_factor:=0.85;
    else
      v_stage:='full';
      v_time_factor:=1.00;
    end if;
  else
    v_stage:='general';
    v_time_factor:=0.70;
  end if;

  v_effects:=public.get_player_staff_effects_v1(v_me.id);
  v_base_margin:=coalesce((v_effects->>'scouting_margin')::integer,10);
  v_margin:=greatest(1,least(14,ceil(v_base_margin/greatest(0.45,v_time_factor))::integer));
  v_confidence:=greatest(25,least(98,round(v_staff.overall_rating*v_time_factor)::integer));

  select * into sk from public.player_skills where player_id=v_target.id;
  select * into mysk from public.player_skills where player_id=v_me.id;

  foreach k in array array[
    'serve','forehand','backhand','return_skill','volley','slice',
    'drop_shot','lob','smash','fitness','stamina','recovery','movement'
  ] loop
    v:=(to_jsonb(sk)->>k)::integer;
    v_attrs:=v_attrs||jsonb_build_object(
      k,jsonb_build_object(
        'min',greatest(1,v-v_margin),
        'max',least(100,v+v_margin)
      )
    );
  end loop;

  -- Condition estimates are only provided for upcoming direct opponents.
  -- Use coarse buckets instead of symmetric ranges that reveal the exact midpoint.
  if v_match_id is not null and sk.player_id is not null then
    v_condition_width:=greatest(10,ceil(v_margin/5.0)::integer*10);
    foreach k in array array['fatigue','sharpness'] loop
      v:=(to_jsonb(sk)->>k)::integer;
      if v is not null then
        v_condition_low:=least(100-v_condition_width,greatest(0,(v/v_condition_width)*v_condition_width));
        v_attrs:=v_attrs||jsonb_build_object(k,jsonb_build_object(
          'min',v_condition_low,'max',v_condition_low+v_condition_width
        ));
      end if;
    end loop;
  end if;

  select key into v_strength
  from jsonb_each_text(jsonb_build_object(
    'serve',sk.serve,'forehand',sk.forehand,'backhand',sk.backhand,
    'return_skill',sk.return_skill,'volley',sk.volley,'slice',sk.slice,
    'drop_shot',sk.drop_shot,'lob',sk.lob,'smash',sk.smash
  ))
  order by value::integer desc,key
  limit 1;

  select key into v_weakness
  from jsonb_each_text(jsonb_build_object(
    'serve',sk.serve,'forehand',sk.forehand,'backhand',sk.backhand,
    'return_skill',sk.return_skill,'volley',sk.volley,'slice',sk.slice,
    'drop_shot',sk.drop_shot,'lob',sk.lob,'smash',sk.smash
  ))
  order by value::integer asc,key
  limit 1;

  if sk.backhand+5<=sk.forehand then
    v_observations:=v_observations||jsonb_build_array('Backhand is meaningfully weaker than the forehand.');
    v_recommendations:=v_recommendations||jsonb_build_array('Consider directing sustained rally pressure toward the backhand.');
  elsif sk.forehand+5<=sk.backhand then
    v_observations:=v_observations||jsonb_build_array('Forehand is the weaker groundstroke side.');
    v_recommendations:=v_recommendations||jsonb_build_array('Consider testing the forehand rather than feeding the stronger backhand.');
  end if;

  if sk.serve>=75 then
    v_observations:=v_observations||jsonb_build_array('First-strike serving is a major strength.');
    v_recommendations:=v_recommendations||jsonb_build_array('A deeper return position can improve stability against the first serve.');
  elsif sk.serve<=60 then
    v_observations:=v_observations||jsonb_build_array('Serve pressure is below the opponent''s stronger technical areas.');
    v_recommendations:=v_recommendations||jsonb_build_array('Stepping closer and attacking second serves may create pressure.');
  end if;

  if sk.stamina<=60 then
    v_observations:=v_observations||jsonb_build_array('Stamina may become vulnerable in long exchanges.');
    if mysk.stamina>sk.stamina then
      v_recommendations:=v_recommendations||jsonb_build_array('Extending rallies can be useful if your own stamina is stronger.');
    end if;
  end if;

  if sk.movement<=60 then
    v_observations:=v_observations||jsonb_build_array('Movement is a possible pressure point.');
    v_recommendations:=v_recommendations||jsonb_build_array('Wide patterns and changes of direction may stretch court coverage.');
  end if;

  if v_me.playing_hand<>v_target.playing_hand then
    v_observations:=v_observations||jsonb_build_array(
      'This is an opposite-handed matchup, creating natural forehand-to-backhand cross-court patterns.'
    );
  else
    v_observations:=v_observations||jsonb_build_array(
      'Both players use the same playing hand; cross-court forehand and backhand exchanges are more symmetrical.'
    );
  end if;

  return jsonb_build_object(
    'available',true,
    'analyst_rating',v_staff.overall_rating,
    'analyst_name',v_staff.first_name||' '||v_staff.last_name,
    'estimate_margin',v_margin,
    'confidence_percent',v_confidence,
    'report_stage',v_stage,
    'preparation_hours',round(v_prep_hours,1),
    'match_id',v_match_id,
    'attributes',v_attrs,
    'identified_strength',v_strength,
    'identified_weakness',v_weakness,
    'preferred_surface',v_target.preferred_surface,
    'playing_style',v_target.playing_style,
    'playing_hand',v_target.playing_hand,
    'tactical_observations',v_observations,
    'recommendations',v_recommendations
  );
end;
$function$;
