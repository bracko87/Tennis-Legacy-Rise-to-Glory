-- Structural fixture only. Must follow n03-fixture.sql and archive-settlement-review.sql.
ALTER TABLE public.tournament_doubles_matches ADD COLUMN schedule_reason text DEFAULT 'standard', ADD COLUMN round_label text DEFAULT 'Final';
ALTER TABLE public.tournament_doubles_teams ADD COLUMN entry_source text DEFAULT 'registration';
CREATE TABLE public.tournament_series(id uuid PRIMARY KEY,category_code text);
CREATE TABLE public.tournament_editions(id uuid PRIMARY KEY,tournament_series_id uuid);
CREATE TABLE public.tournament_world_competitions(id uuid PRIMARY KEY,tournament_edition_id uuid);
INSERT INTO public.tournament_series VALUES(n03_id(71),'atp_250'),(n03_id(72),'national_team');
INSERT INTO public.tournament_editions VALUES(n03_id(81),n03_id(71)),(n03_id(82),n03_id(72));
INSERT INTO public.tournament_world_competitions VALUES(n03_id(41),n03_id(81)),(n03_id(42),n03_id(82));
UPDATE public.tournament_doubles_matches SET schedule_reason='national_team',round_label='National Doubles' WHERE id=n03_id(22);
UPDATE public.tournament_doubles_teams SET entry_source='national_team' WHERE competition_id=n03_id(42);
