-- Fatigue rebalance; future activities only.
DO $migration$
DECLARE d text;
BEGIN
SELECT pg_get_functiondef(p.oid) INTO STRICT d FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='calculate_match_fatigue_v2';
IF strpos(d, $old$greatest(4,least(28,round(v_base*v_surface$old$)=0 THEN RAISE EXCEPTION 'Unexpected definition: calculate_match_fatigue_v2'; END IF;
EXECUTE replace(d,$old$greatest(4,least(28,round(v_base*v_surface$old$,$new$greatest(3,least(21,round(0.72*v_base*v_surface$new$);
SELECT pg_get_functiondef(p.oid) INTO STRICT d FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='process_regular_training_for_player_v2';
IF strpos(d, $old$round(v_base_fatigue*(1.15-0.30*v_resilience))$old$)=0 THEN RAISE EXCEPTION 'Unexpected definition: process_regular_training_for_player_v2'; END IF;
EXECUTE replace(d,$old$round(v_base_fatigue*(1.15-0.30*v_resilience))$old$,$new$round(0.75*v_base_fatigue*(1.15-0.30*v_resilience))$new$);
SELECT pg_get_functiondef(p.oid) INTO STRICT d FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='process_training_camp_day_v1';
IF strpos(d, $old$s.fatigue+greatest(1,greatest(2,round(4*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0))$old$)=0 THEN RAISE EXCEPTION 'Unexpected definition: process_training_camp_day_v1'; END IF;
EXECUTE replace(d,$old$s.fatigue+greatest(1,greatest(2,round(4*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0))$old$,$new$s.fatigue+greatest(1,round(0.75*greatest(1,greatest(2,round(4*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0))))$new$);
SELECT pg_get_functiondef(p.oid) INTO STRICT d FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='process_training_camp_day_v1';
IF strpos(d, $old$s.fatigue+greatest(1,greatest(3,round(6*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0))$old$)=0 THEN RAISE EXCEPTION 'Unexpected definition: process_training_camp_day_v1'; END IF;
EXECUTE replace(d,$old$s.fatigue+greatest(1,greatest(3,round(6*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0))$old$,$new$s.fatigue+greatest(1,round(0.75*greatest(1,greatest(3,round(6*v_program.quality_multiplier)::integer)-coalesce(v_tier.fatigue_mitigation,0))))$new$);
END;
$migration$;
