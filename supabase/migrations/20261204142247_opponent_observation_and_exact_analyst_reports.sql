CREATE FUNCTION ace_runtime_private.scouting_observation_band_v1(p_value numeric) RETURNS jsonb
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
 SELECT jsonb_build_object('min',b,'max',b+20)
 FROM (SELECT least(80,floor(greatest(0,least(100,p_value))/20)::integer*20) b) q
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.scouting_observation_band_v1(numeric) FROM PUBLIC,anon,authenticated,service_role;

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

  if v_match_id is not null and v_staff.id is not null then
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

  v_margin:=case when v_staff.id is null then 20 else 0 end;
  v_confidence:=case when v_staff.id is null then null else 100 end;

  select * into sk from public.player_skills where player_id=v_target.id;
  select * into mysk from public.player_skills where player_id=v_me.id;

  foreach k in array array[
    'serve','forehand','backhand','return_skill','volley','slice',
    'drop_shot','lob','smash','fitness','stamina','recovery','movement'
  ] loop
    v:=(to_jsonb(sk)->>k)::integer;
    if v is not null then
      v_attrs:=v_attrs||jsonb_build_object(k,case when v_staff.id is null
        then ace_runtime_private.scouting_observation_band_v1(v)
        else jsonb_build_object('min',v,'max',v) end);
    end if;
  end loop;

  -- Current condition is limited to the actual upcoming opponent.
  if v_match_id is not null and sk.player_id is not null then
    foreach k in array array['fatigue','sharpness','focus','confidence','morale'] loop
      v:=(to_jsonb(sk)->>k)::integer;
      if v is not null then
        v_attrs:=v_attrs||jsonb_build_object(k,case when v_staff.id is null
          then ace_runtime_private.scouting_observation_band_v1(v)
          else jsonb_build_object('min',v,'max',v) end);
      end if;
    end loop;
  end if;

  -- Unstaffed reports contain no exact-value-derived tactical observations.
  if v_staff.id is null then
    return jsonb_build_object('available',true,'exact',false,'estimate_margin',20,
      'report_stage','general','attributes',v_attrs,'playing_hand',v_target.playing_hand,
      'preferred_surface',v_target.preferred_surface,'playing_style',v_target.playing_style,
      'match_id',v_match_id);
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
    'exact',true,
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

CREATE OR REPLACE FUNCTION public.ace_live_insights_v1(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
DECLARE
 v_live jsonb; j ace_runtime_private.live_jobs%rowtype; m public.tournament_matches%rowtype;
 visible integer; side integer; own_id uuid; opp_id uuid; e jsonb; last_event jsonb;
 srv integer; win integer; ret integer; first_in boolean; bp boolean; i integer;
 points_won integer[]:=ARRAY[0,0]; aces integer[]:=ARRAY[0,0]; dfs integer[]:=ARRAY[0,0];
 winners integer[]:=ARRAY[0,0]; errors integer[]:=ARRAY[0,0]; serves integer[]:=ARRAY[0,0];
 first_serves integer[]:=ARRAY[0,0]; first_won integer[]:=ARRAY[0,0]; second_won integer[]:=ARRAY[0,0];
 breaks integer[]:=ARRAY[0,0]; break_won integer[]:=ARRAY[0,0];
 stats jsonb:='[]'; people jsonb:='[]'; attrs jsonb; profile jsonb; cond jsonb;
 base jsonb; fatigue numeric; k text; v numeric; analyst_id uuid; analyst_rating numeric;
 task_start bigint; prep numeric:=0; factor numeric:=0.55; margin integer; width integer:=25; confidence integer;
BEGIN
 PERFORM public.assert_my_tennis_guest_access_v1();
 -- The established public read contract determines exactly what is revealed.
 v_live:=public.ace_live_get_v1(p_match_id);
 IF coalesce(v_live->>'status','') NOT IN ('active','settling') THEN
   RETURN jsonb_build_object('status',coalesce(v_live->>'status','unavailable'));
 END IF;
 SELECT * INTO STRICT j FROM ace_runtime_private.live_jobs WHERE match_id=p_match_id;
 SELECT * INTO STRICT m FROM public.tournament_matches WHERE id=p_match_id;
 visible:=coalesce((v_live->>'visible_total_points')::integer,0);
 side:=(v_live->>'own_side')::integer;
 IF side IN (0,1) THEN
   own_id:=CASE side WHEN 0 THEN m.player1_id ELSE m.player2_id END;
   opp_id:=CASE side WHEN 0 THEN m.player2_id ELSE m.player1_id END;
   -- Independent ownership check: even a malformed public response cannot expose a rival profile.
   IF NOT EXISTS(SELECT 1 FROM public.players WHERE id=own_id AND owner_user_id=auth.uid() AND player_type='human') THEN
     side:=NULL;
   ELSE
     SELECT c.staff_id,s.overall_rating INTO analyst_id,analyst_rating
     FROM public.player_staff_contracts c JOIN public.staff_members s ON s.id=c.staff_id
     WHERE c.player_id=own_id AND c.role='performance_analyst' AND c.status='active'
     ORDER BY c.signed_at DESC LIMIT 1;
     IF analyst_id IS NOT NULL THEN
       SELECT t.started_game_second INTO task_start FROM public.player_opponent_scouting_tasks t
       WHERE t.player_id=own_id AND t.target_player_id=opp_id AND t.match_id=p_match_id AND t.analyst_staff_id=analyst_id;
       prep:=greatest(0,coalesce((public.tournament_match_game_second_v1(p_match_id)-task_start)::numeric/3600,0));
       factor:=CASE WHEN prep>=24 THEN 1 WHEN prep>=12 THEN .85 WHEN prep>=6 THEN .70 ELSE .55 END;
       margin:=greatest(1,least(14,ceil(coalesce((public.get_player_staff_effects_v1(own_id)->>'scouting_margin')::integer,10)/factor)::integer));
       -- Fixed non-centered buckets; the exact value is not encoded by the midpoint.
       width:=CASE WHEN margin<=3 THEN 10 WHEN margin<=7 THEN 20 ELSE 25 END;
       confidence:=100;
     END IF;
   END IF;
 END IF;
 FOR e IN SELECT x FROM jsonb_array_elements(coalesce(j.checkpoint->'state'->'events','[]')) x
    WHERE x->>'kind'='point' AND (x->>'number')::integer<=visible ORDER BY (x->>'number')::integer
 LOOP
   last_event:=e; srv:=(e->>'server')::integer+1; win:=(e->>'winner')::integer+1; ret:=3-srv;
   first_in:=coalesce((e->>'first')::boolean,false);
   points_won[win]:=points_won[win]+1; serves[srv]:=serves[srv]+1;
   IF first_in THEN first_serves[srv]:=first_serves[srv]+1; IF win=srv THEN first_won[srv]:=first_won[srv]+1; END IF;
   ELSIF win=srv THEN second_won[srv]:=second_won[srv]+1; END IF;
   IF coalesce((e->>'ace')::boolean,false) THEN aces[srv]:=aces[srv]+1;
   ELSIF coalesce((e->>'df')::boolean,false) THEN dfs[srv]:=dfs[srv]+1;
   ELSIF coalesce((e->>'ue')::boolean,false) THEN errors[3-win]:=errors[3-win]+1;
   ELSE winners[win]:=winners[win]+1; END IF;
   bp:=NOT coalesce((e->>'tiebreak')::boolean,false)
       AND ((e->'points'->>(ret-1))::integer-(CASE WHEN win=ret THEN 1 ELSE 0 END))>=3
       AND ((e->'points'->>(ret-1))::integer-(CASE WHEN win=ret THEN 1 ELSE 0 END))>
           ((e->'points'->>(srv-1))::integer-(CASE WHEN win=srv THEN 1 ELSE 0 END));
   IF bp THEN breaks[ret]:=breaks[ret]+1; IF win=ret THEN break_won[ret]:=break_won[ret]+1; END IF; END IF;
 END LOOP;
 FOR i IN 1..2 LOOP
   stats:=stats||jsonb_build_array(jsonb_build_object('points',points_won[i],'aces',aces[i],'double_faults',dfs[i],
    'winners',winners[i],'unforced_errors',errors[i],'first_serves_in',first_serves[i],'service_points',serves[i],
    'first_serve_points_won',first_won[i],'second_serve_points_won',second_won[i],
    'break_points_won',break_won[i],'break_points_total',breaks[i]));
   IF side IS NULL THEN CONTINUE; END IF;
   profile:=j.snapshot->'players'->(i-1); base:=profile->'base';
   -- Only the last publicly revealed point may contribute live condition.
   cond:=CASE WHEN last_event IS NULL THEN base->'condition' ELSE last_event->'conditions'->(i-1) END;
   fatigue:=(cond->>'fatigue')::numeric;
   attrs:='{}';
   FOREACH k IN ARRAY ARRAY['serve','forehand','backhand','return_skill','volley','slice','drop_shot','lob','smash','fitness','stamina','recovery','movement'] LOOP
     v:=coalesce((base->'technical'->>k)::numeric,(base->'physical'->>k)::numeric);
     IF v IS NULL THEN CONTINUE; END IF;
     IF i-1=side OR analyst_id IS NOT NULL THEN attrs:=attrs||jsonb_build_object(k,v);
     ELSE attrs:=attrs||jsonb_build_object(k,ace_runtime_private.scouting_observation_band_v1(v)); END IF;
   END LOOP;
   IF i-1=side THEN
     people:=people||jsonb_build_array(jsonb_build_object('visibility','own','skills',attrs,'fatigue',round(fatigue,1),
       'focus',round((cond->>'focus')::numeric,1),'confidence',round((cond->>'confidence')::numeric,1)));
   ELSIF analyst_id IS NOT NULL THEN
     people:=people||jsonb_build_array(jsonb_build_object('visibility','scouted','skills',attrs,
       'fatigue',round(fatigue,1),'focus',round((cond->>'focus')::numeric,1),
       'confidence',round((cond->>'confidence')::numeric,1),'scouting_confidence',100,
       'preparation_hours',round(prep,1)));
   ELSE
     people:=people||jsonb_build_array(jsonb_build_object('visibility','observed','skills',attrs,
       'fatigue_range',ace_runtime_private.scouting_observation_band_v1(fatigue),
       'focus_range',ace_runtime_private.scouting_observation_band_v1((cond->>'focus')::numeric),
       'confidence_range',ace_runtime_private.scouting_observation_band_v1((cond->>'confidence')::numeric)));

   END IF;
 END LOOP;
 RETURN jsonb_build_object('status',v_live->>'status','visible_points',visible,'stats',stats,'players',people);
END;$function$;
