-- Structural scouting fixtures for isolated live insights tests.
CREATE TABLE public.staff_members(id uuid PRIMARY KEY,overall_rating integer NOT NULL);
CREATE TABLE public.player_staff_contracts(player_id uuid,staff_id uuid,role text,status text,signed_at timestamptz DEFAULT now());
CREATE TABLE public.player_opponent_scouting_tasks(player_id uuid,target_player_id uuid,match_id uuid,analyst_staff_id uuid,started_game_second bigint);
CREATE FUNCTION public.get_player_staff_effects_v1(uuid) RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT '{"scouting_margin":3}'::jsonb $$;
CREATE FUNCTION public.tournament_match_game_second_v1(uuid) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT 20*86400::bigint+36000 $$;
