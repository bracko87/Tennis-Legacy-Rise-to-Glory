-- Review only; transaction rolls back.
BEGIN;
CREATE OR REPLACE FUNCTION private.guard_registered_retired_entry_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE ids uuid[]; active_entry boolean; p record;
BEGIN
 IF TG_TABLE_NAME='tournament_doubles_teams' THEN
   ids:=ARRAY[NEW.player1_id,NEW.player2_id];
   active_entry:=NEW.status IN ('active','confirmed','alternate');
 ELSIF TG_TABLE_NAME='tournament_applications' THEN
   ids:=ARRAY[NEW.player_id];
   active_entry:=NEW.status IN ('applied','accepted_main_draw','accepted_qualification');
 ELSE
   ids:=ARRAY[NEW.player_id];
   active_entry:=NEW.entry_status='active';
 END IF;
 IF NOT coalesce(active_entry,false) THEN RETURN NEW; END IF;
 FOR p IN SELECT id,registered_retired_at FROM public.players WHERE id=ANY(ids) ORDER BY id FOR SHARE LOOP
   IF p.registered_retired_at IS NOT NULL THEN
     RAISE EXCEPTION 'Retired registered player cannot enter a tournament' USING ERRCODE='23514';
   END IF;
 END LOOP;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.guard_registered_retired_entry_v1() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER guard_registered_retired_application_v1 BEFORE INSERT OR UPDATE OF player_id,status ON public.tournament_applications FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
CREATE TRIGGER guard_registered_retired_entry_v1 BEFORE INSERT OR UPDATE OF player_id,entry_status ON public.tournament_entries FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
CREATE TRIGGER guard_registered_retired_doubles_v1 BEFORE INSERT OR UPDATE OF player1_id,player2_id,status ON public.tournament_doubles_teams FOR EACH ROW EXECUTE FUNCTION private.guard_registered_retired_entry_v1();
ROLLBACK;
