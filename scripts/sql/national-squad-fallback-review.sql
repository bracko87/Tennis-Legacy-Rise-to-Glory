BEGIN;
ALTER TABLE public.national_team_callups ALTER COLUMN invited_by_user_id DROP NOT NULL;
ALTER TABLE public.national_team_squad_members ALTER COLUMN nominated_by_user_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION private.complete_national_squad_v1(p_fixture_id uuid,p_association_id uuid)
RETURNS integer LANGUAGE plpgsql SET search_path = '' AS $fn$
DECLARE
 f public.national_team_fixtures%rowtype;
 a public.national_associations%rowtype;
 w public.national_team_windows%rowtype;
 d integer := public.national_team_current_abs_day_v1();
 n integer; added integer := 0; p record; cid uuid; r jsonb; captain record;
BEGIN
 SELECT * INTO f FROM public.national_team_fixtures WHERE id=p_fixture_id FOR UPDATE;
 IF NOT FOUND OR f.status NOT IN ('announced','lineups_pending') OR d < f.squad_deadline_absolute_day-1 OR d > f.squad_deadline_absolute_day OR public.current_game_second_v1() >= f.lineup_deadline_game_second THEN RETURN 0; END IF;
 IF p_association_id IS DISTINCT FROM f.home_association_id AND p_association_id IS DISTINCT FROM f.away_association_id THEN RETURN 0; END IF;
 IF EXISTS (SELECT 1 FROM public.national_team_lineups WHERE fixture_id=f.id AND association_id=p_association_id AND status IN ('locked','auto_locked')) THEN RETURN 0; END IF;
 SELECT * INTO a FROM public.national_associations WHERE id=p_association_id;
 SELECT * INTO w FROM public.national_team_windows WHERE id=f.window_id;
 IF a.id IS NULL OR w.id IS NULL OR a.world IS DISTINCT FROM w.world THEN RETURN 0; END IF;
 SELECT count(*) INTO n FROM public.national_team_squad_members WHERE fixture_id=f.id AND association_id=a.id;
 IF n>=4 THEN RETURN 0; END IF;
 FOR p IN
 SELECT pl.id, c.id AS callup_id, c.status AS callup_status
 FROM public.players pl
 LEFT JOIN public.national_team_callups c ON c.fixture_id=f.id AND c.player_id=pl.id
 WHERE pl.country_code=a.country_code AND pl.world=a.world AND pl.moderation_status IS DISTINCT FROM 'rejected'
 AND ((c.status='accepted' AND c.association_id=a.id) OR (pl.player_type='ai' AND c.id IS NULL))
 AND NOT EXISTS (SELECT 1 FROM public.national_team_squad_members s WHERE s.fixture_id=f.id AND s.player_id=pl.id)
 ORDER BY (c.status='accepted') DESC NULLS LAST, public.get_player_world_rank_position_v1(pl.id) ASC NULLS LAST, pl.id
 LOOP
 EXIT WHEN n>=4;
 BEGIN
 IF public.player_tournament_blocked_by_health_v1(p.id,w.start_absolute_day) IS DISTINCT FROM false THEN CONTINUE; END IF;
 cid:=p.callup_id;
 IF cid IS NULL THEN
 INSERT INTO public.national_team_callups(fixture_id,association_id,player_id,invited_by_user_id,status,response_deadline_absolute_day,expected_compensation_usd,invited_game_day)
 VALUES(f.id,a.id,p.id,NULL,'pending',d,f.expected_appearance_fee_usd,d) RETURNING id INTO cid;
 r:=public.accept_national_team_callup_internal_v1(cid,true,'automatic_ai');
 IF r->>'status' IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION 'AI unavailable'; END IF;
 END IF;
 INSERT INTO public.national_team_squad_members(fixture_id,association_id,player_id,nominated_by_user_id,nominated_game_day)
 VALUES(f.id,a.id,p.id,NULL,d);
 n:=n+1; added:=added+1;
 EXCEPTION WHEN OTHERS THEN RAISE WARNING 'National squad fallback candidate % skipped: %',p.id,SQLERRM;
 END;
 END LOOP;
 IF added>0 THEN
 SELECT * INTO captain FROM public.national_team_captain_for_association_v1(a.id);
 IF captain.user_id IS NOT NULL THEN
 BEGIN
 PERFORM public.emit_notification_v1(captain.user_id,captain.player_id,'national_team.callup','Automatic national squad selection',format('The system added %s player(s). Your squad now contains %s players.',added,n),'/game/national-team?tab=competition',jsonb_build_object('fixture_id',f.id,'association_id',a.id,'notification_category','national_team'),format('national-squad-fallback:%s:%s:%s',f.id,a.id,n));
 EXCEPTION WHEN OTHERS THEN RAISE WARNING 'National squad notification failed: %',SQLERRM;
 END;
 END IF;
 END IF;
 RETURN added;
END;
$fn$;
REVOKE ALL ON FUNCTION private.complete_national_squad_v1(uuid,uuid) FROM PUBLIC, anon, authenticated;

DO $patch$
DECLARE src text; anchor text := 'IF v_now >= f.lineup_deadline_game_second THEN';
BEGIN
 SELECT replace(pg_get_functiondef('public.process_national_team_deadlines_v1()'::regprocedure),chr(13),'') INTO src;
 IF (length(src)-length(replace(src,anchor,'')))/length(anchor) <> 1 THEN RAISE EXCEPTION 'Unexpected deadline processor definition'; END IF;
 IF strpos(src,'private.complete_national_squad_v1')>0 THEN RAISE EXCEPTION 'Already patched'; END IF;
 EXECUTE replace(src,anchor,'PERFORM private.complete_national_squad_v1(f.id,f.home_association_id);
        PERFORM private.complete_national_squad_v1(f.id,f.away_association_id);
        '||anchor);
END;
$patch$;
COMMIT;
