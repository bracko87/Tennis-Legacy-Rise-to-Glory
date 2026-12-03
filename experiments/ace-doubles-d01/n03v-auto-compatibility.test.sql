-- Run on the isolated N03-J structural fixture after its attachments, before verify-n03j.cjs.
BEGIN;
ALTER TABLE ace_runtime_private.live_selection ADD COLUMN IF NOT EXISTS auto_selected boolean NOT NULL DEFAULT false;
-- Stub only the already-deployed automatic eligibility decision. Test the new combined gate, not the auto selector itself.
CREATE TABLE public.n03v_auto_eligible_test(match_id uuid PRIMARY KEY);
CREATE OR REPLACE FUNCTION ace_runtime_private.auto_eligible(p_match_id uuid) RETURNS boolean
LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM public.n03v_auto_eligible_test WHERE match_id=p_match_id) $$;
\ir national-auto-selection-compatibility-review.sql
DO $test$
DECLARE m uuid:=public.n03j_id(9);
BEGIN
 INSERT INTO ace_runtime_private.live_selection(match_id,auto_selected) VALUES(m,false);
 UPDATE ace_runtime_private.live_control SET admission_enabled=true;
 IF NOT ace_runtime_private.is_selected(m) THEN RAISE EXCEPTION 'Manual national nomination not admitted'; END IF;
 UPDATE ace_runtime_private.live_selection SET auto_selected=true WHERE match_id=m;
 IF ace_runtime_private.is_selected(m) THEN RAISE EXCEPTION 'Automatic eligibility bypass'; END IF;
 INSERT INTO public.n03v_auto_eligible_test VALUES(m);
 IF NOT ace_runtime_private.is_selected(m) THEN RAISE EXCEPTION 'Combined gate failed'; END IF;
 UPDATE public.national_team_lineups SET revealed_at_game_second=NULL;
 IF ace_runtime_private.is_selected(m) THEN RAISE EXCEPTION 'Automatic selection bypassed reveal gate'; END IF;
 UPDATE ace_runtime_private.live_selection SET auto_selected=false WHERE match_id=m;
 IF ace_runtime_private.is_selected(m) THEN RAISE EXCEPTION 'Manual selection bypassed reveal gate'; END IF;
 UPDATE public.national_team_lineups SET revealed_at_game_second=10;
 UPDATE ace_runtime_private.live_control SET admission_enabled=false;
 IF ace_runtime_private.is_selected(m) THEN RAISE EXCEPTION 'Disabled control bypass'; END IF;
END $test$;
ROLLBACK;
SELECT 'PASS: existing automatic eligibility recheck and national reveal gates preserved';
