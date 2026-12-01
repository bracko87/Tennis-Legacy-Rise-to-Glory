-- Exact production replay triggers; captured read-only. Fixture only.
CREATE OR REPLACE FUNCTION public.lock_match_simulation_payload_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if old.engine_version is distinct from new.engine_version
     or old.engine_seed is distinct from new.engine_seed
     or old.replay_schema_version is distinct from new.replay_schema_version
     or old.replay_duration_seconds is distinct from new.replay_duration_seconds
     or old.total_points is distinct from new.total_points
     or old.total_games is distinct from new.total_games
     or old.final_winner_id is distinct from new.final_winner_id
     or old.final_score is distinct from new.final_score
     or old.sets_payload is distinct from new.sets_payload
     or old.player1_stats is distinct from new.player1_stats
     or old.player2_stats is distinct from new.player2_stats
     or old.events_payload is distinct from new.events_payload
     or old.metadata is distinct from new.metadata
  then raise exception 'Match simulation payload is immutable after registration.';end if;
  if old.simulation_status='completed' and new.simulation_status<>'completed' then raise exception 'Completed simulation cannot be reopened.';end if;
  if old.simulation_status='live' and new.simulation_status='prepared' then raise exception 'Live simulation cannot return to prepared.';end if;
  return new;
end;$function$;

CREATE OR REPLACE FUNCTION control_center_private.compress_season1_final_replay_on_insert_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
DECLARE
  v_is_final boolean;
  v_original integer;
  v_new_events jsonb;
BEGIN
  SELECT EXISTS(
    SELECT 1 FROM public.tournament_matches m
    JOIN public.tournament_world_competitions wc ON wc.id=m.competition_id
    JOIN public.tournament_editions ed ON ed.id=wc.tournament_edition_id
    JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=ed.id
    WHERE m.id=NEW.match_id AND ed.season_number=1
      AND sl.season_week=52 AND m.scheduled_season_week=52
      AND m.scheduled_day=7 AND m.draw_type='main_draw'
      AND lower(m.round_label)='final'
  ) INTO v_is_final;

  IF NOT v_is_final OR NEW.replay_duration_seconds<=480 THEN
    RETURN NEW;
  END IF;
  v_original:=NEW.replay_duration_seconds;

  -- Rescale event offsets in place: every simulated point remains present
  -- in the same order, now displayed over at most 480 real seconds.
  SELECT COALESCE(jsonb_agg(
    jsonb_set(ev,'{offset_seconds}',
      to_jsonb(least(480,greatest(0,
        round((ev->>'offset_seconds')::numeric*480/v_original)::integer
      ))),true)
    ORDER BY ord
  ),'[]'::jsonb) INTO v_new_events
  FROM jsonb_array_elements(NEW.events_payload) WITH ORDINALITY AS e(ev,ord);

  IF NOT public.validate_match_replay_events_v1(v_new_events,480) THEN
    RAISE EXCEPTION 'Season 1 final replay cannot be accelerated safely: match %',NEW.match_id;
  END IF;

  NEW.events_payload:=v_new_events;
  NEW.replay_duration_seconds:=480;
  NEW.metadata:=COALESCE(NEW.metadata,'{}'::jsonb)||jsonb_build_object(
    'season1_final_8min_replay',true,
    'uncompressed_replay_duration_seconds',v_original,
    'reason','finish_and_settle_real_final_before_game_22_00'
  );
  RETURN NEW;
END
$function$;

DO $check$ BEGIN
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='lock_match_simulation_payload_v1' AND md5(p.prosrc)='1e63ba54c2bf37bab4779a6bc0ae3a65')<>1 THEN RAISE EXCEPTION 'Replay trigger archive fingerprint mismatch'; END IF;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='control_center_private' AND p.proname='compress_season1_final_replay_on_insert_v1' AND md5(p.prosrc)='a62413399b51a9dbc44e91afcb51c66b')<>1 THEN RAISE EXCEPTION 'Replay trigger archive fingerprint mismatch'; END IF;
END $check$;
CREATE TRIGGER lock_match_simulation_payload_v1 BEFORE UPDATE ON public.tournament_match_simulations FOR EACH ROW EXECUTE FUNCTION public.lock_match_simulation_payload_v1();
CREATE TRIGGER trg_compress_season1_final_replay_on_insert_v1 BEFORE INSERT ON public.tournament_match_simulations FOR EACH ROW EXECUTE FUNCTION control_center_private.compress_season1_final_replay_on_insert_v1();
