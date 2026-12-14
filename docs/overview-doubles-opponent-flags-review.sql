-- Additive response-only update to the authenticated overview RPC.
-- No changes to match scheduling, existing fields, grants, or player records.
DO $overview_flags$
DECLARE
 v_oid regprocedure:='public.get_overview_dashboard_v2()'::regprocedure;
 v_source text;
 v_old text:=$old$    'opponent_team_id',op.id,
    'opponent_team_name',CASE WHEN op.id IS NOT NULL THEN concat_ws(' / ',
       concat_ws(' ',p1.first_name,p1.last_name),concat_ws(' ',p2.first_name,p2.last_name)) END),$old$;
 v_new text:=$new$    'opponent_team_id',op.id,
    'opponent_players',CASE WHEN p1.id IS NOT NULL AND p2.id IS NOT NULL THEN jsonb_build_array(
       jsonb_build_object('id',p1.id,'name',concat_ws(' ',p1.first_name,p1.last_name),'country_code',p1.country_code),
       jsonb_build_object('id',p2.id,'name',concat_ws(' ',p2.first_name,p2.last_name),'country_code',p2.country_code)) END,
    'opponent_team_name',CASE WHEN op.id IS NOT NULL THEN concat_ws(' / ',
       concat_ws(' ',p1.first_name,p1.last_name),concat_ws(' ',p2.first_name,p2.last_name)) END),$new$;
BEGIN
 SELECT pg_get_functiondef(v_oid) INTO v_source;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=v_oid) IS DISTINCT FROM '754fbfce71b49ab2b80e09345a59e5ab'
 OR (length(v_source)-length(replace(v_source,v_old,'')))<>length(v_old) THEN
  RAISE EXCEPTION 'Overview RPC source drift; inspect before adding doubles flags';
 END IF;
 EXECUTE replace(v_source,v_old,v_new);
 IF (SELECT prosrc FROM pg_proc WHERE oid=v_oid) NOT LIKE '%''opponent_players''%' THEN RAISE EXCEPTION 'Overview flag response missing'; END IF;
END
$overview_flags$;
