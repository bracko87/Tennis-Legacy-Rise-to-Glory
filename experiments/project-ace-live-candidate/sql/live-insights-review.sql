-- Additive read-only live insights; never expose raw checkpoints or unrevealed points.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='15s';
CREATE FUNCTION ace_runtime_private.insight_band(p_value numeric,p_width integer) RETURNS jsonb
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
 SELECT jsonb_build_object('min',b,'max',CASE WHEN b+p_width>=100 THEN 100 ELSE b+p_width-1 END)
 FROM (SELECT least(100-p_width,floor(greatest(0,least(100,p_value))/p_width)::integer*p_width) b) q
$$;
REVOKE ALL ON FUNCTION ace_runtime_private.insight_band(numeric,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.ace_live_insights_v1(p_match_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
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
       confidence:=greatest(25,least(98,round(analyst_rating*factor)::integer));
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
     IF i-1=side THEN attrs:=attrs||jsonb_build_object(k,v);
     ELSIF analyst_id IS NOT NULL THEN attrs:=attrs||jsonb_build_object(k,ace_runtime_private.insight_band(v,width)); END IF;
   END LOOP;
   IF i-1=side THEN
     people:=people||jsonb_build_array(jsonb_build_object('visibility','own','skills',attrs,'fatigue',round(fatigue,1),
       'focus',round((cond->>'focus')::numeric,1),'confidence',round((cond->>'confidence')::numeric,1)));
   ELSE
     people:=people||jsonb_build_array(jsonb_build_object('visibility',CASE WHEN analyst_id IS NULL THEN 'observed' ELSE 'scouted' END,
       'skills',attrs,'fatigue_label',CASE WHEN fatigue IS NULL THEN NULL WHEN fatigue<35 THEN 'Fresh' WHEN fatigue<65 THEN 'Moderate fatigue' ELSE 'High fatigue' END,
       'fatigue_range',CASE WHEN analyst_id IS NOT NULL THEN ace_runtime_private.insight_band(fatigue,width) ELSE NULL END,
       'scouting_confidence',confidence,'preparation_hours',CASE WHEN analyst_id IS NOT NULL THEN round(prep,1) ELSE NULL END));
   END IF;
 END LOOP;
 RETURN jsonb_build_object('status',v_live->>'status','visible_points',visible,'stats',stats,'players',people);
END;$$;
REVOKE ALL ON FUNCTION public.ace_live_insights_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ace_live_insights_v1(uuid) TO authenticated;
COMMIT;
