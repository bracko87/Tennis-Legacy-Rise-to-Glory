BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='15s';
DO $guard$ BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid='public.get_player_next_match_v1(uuid)'::regprocedure) <> '98ee8ed281ab5d605bc1b66ac213847b' THEN RAISE EXCEPTION 'Next match function drift'; END IF;
END $guard$;
CREATE OR REPLACE FUNCTION public.get_player_next_match_v1(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_result jsonb;begin
  if auth.uid() is null then raise exception 'Authentication required.'; end if;
  if not exists(select 1 from public.players p where p.id=p_player_id and p.moderation_status<>'rejected') then raise exception 'Player not found.'; end if;
  with candidates as (
    select public.tournament_match_game_second_v1(m.id) game_second,
      jsonb_build_object('discipline','singles','match_id',m.id,'competition_id',m.competition_id,'tournament_name',s.name,'city',s.city,'country_code',s.country_code,'round_label',m.round_label,'season_week',m.scheduled_season_week,'day',m.scheduled_day,'scheduled_start_minute',m.scheduled_start_minute,'status',m.status,'opponent_id',case when m.player1_id=p_player_id then m.player2_id else m.player1_id end,'opponent_first_name',case when m.player1_id=p_player_id then p2.first_name else p1.first_name end,'opponent_last_name',case when m.player1_id=p_player_id then p2.last_name else p1.last_name end,'opponent_country_code',case when m.player1_id=p_player_id then p2.country_code else p1.country_code end) payload
    from public.tournament_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join public.tournament_editions ed on ed.id=wc.tournament_edition_id join public.tournament_series s on s.id=ed.tournament_series_id left join public.players p1 on p1.id=m.player1_id left join public.players p2 on p2.id=m.player2_id
    where (m.player1_id=p_player_id or m.player2_id=p_player_id) and m.status in ('scheduled','in_progress') and m.scheduled_start_minute is not null
    union all
    select public.doubles_match_game_second_v1(dm.id),
      jsonb_build_object('discipline','doubles','match_id',dm.id,'competition_id',dm.competition_id,'tournament_name',s.name,'city',s.city,'country_code',s.country_code,'round_label',dm.round_label,'season_week',dm.scheduled_season_week,'day',dm.scheduled_day,'scheduled_start_minute',dm.scheduled_start_minute,'status',dm.status,'partner_id',case when p_player_id=t1.player1_id then t1.player2_id when p_player_id=t1.player2_id then t1.player1_id when p_player_id=t2.player1_id then t2.player2_id else t2.player1_id end,'opponent_team_id',case when p_player_id in (t1.player1_id,t1.player2_id) then t2.id else t1.id end)
    from public.tournament_doubles_matches dm join public.tournament_world_competitions wc on wc.id=dm.competition_id join public.tournament_editions ed on ed.id=wc.tournament_edition_id join public.tournament_series s on s.id=ed.tournament_series_id left join public.tournament_doubles_teams t1 on t1.id=dm.team1_id left join public.tournament_doubles_teams t2 on t2.id=dm.team2_id
    where p_player_id in (t1.player1_id,t1.player2_id,t2.player1_id,t2.player2_id) and dm.status='scheduled' and dm.scheduled_start_minute is not null
  ) select payload into v_result from candidates order by case when payload->>'status'='in_progress' then 0 else 1 end, game_second, payload->>'match_id' limit 1;
  return v_result;
end;$function$;
DO $verify$ BEGIN
 IF has_function_privilege('anon','public.get_player_next_match_v1(uuid)','EXECUTE') OR NOT has_function_privilege('authenticated','public.get_player_next_match_v1(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Next match access changed'; END IF;
END $verify$;
COMMIT;
