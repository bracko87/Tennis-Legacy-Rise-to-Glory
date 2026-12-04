-- Read-only expected baseline function bodies verified 2026-12-03.
DO $fingerprints$
DECLARE item record; actual text;
BEGIN
 FOR item IN SELECT * FROM (VALUES
  ('ace_runtime_private.admit(uuid)','e5d31d987abcde9ecbb17de51feac69d'),
  ('ace_runtime_private.is_selected(uuid)','65d4a3142481757ba955758c215f7835'),
  ('ace_runtime_private.resolve_snapshot(uuid)','8888eeafcbc7bffdc642750170c45d66'),
  ('public.ace_live_coach_v1(uuid,uuid,integer,jsonb)','732e74cfe8f57a91436c4f411ca7c98b'),
  ('public.ensure_safe_singles_start_v1(uuid,bigint)','921a49f6969c1609994735c7cd057989'),
  ('public.prepare_tournament_match_simulation_core_v1(uuid)','b3baf5962efd0ac7293724510c7371d5'),
  ('public.process_due_doubles_matches_v1()','70832d5983126351bba94723f51bdf98')
 ) AS expected(signature,body_md5) LOOP
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=to_regprocedure(item.signature);
  IF actual IS DISTINCT FROM item.body_md5 THEN RAISE EXCEPTION 'Baseline function drift: %',item.signature; END IF;
 END LOOP;
END
$fingerprints$;
