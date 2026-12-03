-- Run only inside a transaction on a deliberately prepared local schema-only database.
DO $guard$
DECLARE n bigint;
BEGIN
 IF current_database()<>'ace_doubles_rehearsal' THEN RAISE EXCEPTION 'Rehearsal database name required'; END IF;
 IF to_regclass('ace_rehearsal_local.marker') IS NULL THEN RAISE EXCEPTION 'Explicit local rehearsal marker required'; END IF;
 EXECUTE 'SELECT count(*) FROM ace_rehearsal_local.marker WHERE purpose = ''schema-only rollback rehearsal''' INTO n;
 IF n<>1 THEN RAISE EXCEPTION 'Invalid rehearsal marker'; END IF;
 IF to_regclass('auth.users') IS NULL OR to_regclass('public.players') IS NULL OR to_regclass('public.tournament_matches') IS NULL OR to_regclass('public.tournament_doubles_matches') IS NULL THEN RAISE EXCEPTION 'Required baseline schema missing'; END IF;
 IF EXISTS(SELECT 1 FROM auth.users) OR EXISTS(SELECT 1 FROM public.players) OR EXISTS(SELECT 1 FROM public.tournament_matches) OR EXISTS(SELECT 1 FROM public.tournament_doubles_matches) THEN RAISE EXCEPTION 'Rehearsal requires zero users, players and matches'; END IF;
 IF to_regnamespace('ace_doubles_review_private') IS NOT NULL THEN RAISE EXCEPTION 'Existing doubles review installation'; END IF;
 IF to_regclass('cron.job') IS NOT NULL THEN
  EXECUTE 'SELECT count(*) FROM cron.job WHERE active' INTO n;
  IF n<>0 THEN RAISE EXCEPTION 'Disable all local cron jobs before rehearsal'; END IF;
 END IF;
END
$guard$;
