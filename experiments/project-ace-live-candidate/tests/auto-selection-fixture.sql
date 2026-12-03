-- Test-only representations of publication and field-lock gates.
CREATE TABLE public.tournament_draw_publications(competition_id uuid PRIMARY KEY);
CREATE TABLE public.tournament_competition_entry_cycles(competition_id uuid PRIMARY KEY,field_locked_at timestamptz);
CREATE TABLE public.ace_auto_fixture_clock(game_sec bigint NOT NULL);
INSERT INTO public.ace_auto_fixture_clock VALUES(20::bigint*86400+600*60);
CREATE OR REPLACE FUNCTION public.get_game_clock_v1() RETURNS TABLE(server_now timestamptz,speed_multiplier numeric,game_total_seconds bigint) LANGUAGE sql AS $$
 SELECT now(),CASE WHEN c.is_paused THEN 0::numeric ELSE c.speed_multiplier END,t.game_sec FROM public.game_clock c CROSS JOIN public.ace_auto_fixture_clock t WHERE c.id=1
$$;
