-- Apply only after retirement schema migration on isolated test database.
BEGIN;
CREATE OR REPLACE FUNCTION private.guard_registered_retired_entry_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE ids uuid[];
BEGIN
 IF TG_TABLE_NAME='tournament_doubles_teams' THEN
   IF TG_OP='UPDATE' THEN
     IF NEW.player1_id IS NOT DISTINCT FROM OLD.player1_id AND NEW.player2_id IS NOT DISTINCT FROM OLD.player2_id THEN RETURN NEW; END IF;
   END IF;
   ids:=ARRAY[NEW.player1_id,NEW.player2_id];
 ELSE
   ids:=ARRAY[NEW.player_id];
 END IF;
 IF EXISTS(SELECT 1 FROM public.players WHERE id=ANY(ids) AND registered_retired_at IS NOT NULL) THEN
   RAISE EXCEPTION 'Retired registered player cannot enter a tournament' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.guard_registered_retired_entry_v1() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_registered_retired_application_v1 BEFORE INSERT OR UPDATE OF player_id ON public.tournament_applications FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
CREATE TRIGGER guard_registered_retired_entry_v1 BEFORE INSERT OR UPDATE OF player_id ON public.tournament_entries FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
CREATE TRIGGER guard_registered_retired_doubles_v1 BEFORE INSERT OR UPDATE OF player1_id,player2_id ON public.tournament_doubles_teams FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
-- Existing historical rows remain unchanged. Review status-only reactivation,
-- pre-existing doubles teams and concurrent retirement before activation.
ROLLBACK;
