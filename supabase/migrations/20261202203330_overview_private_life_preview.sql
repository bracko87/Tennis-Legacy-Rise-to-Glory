CREATE OR REPLACE FUNCTION public.get_overview_private_life_preview_v1()
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_player uuid;
  v_assets jsonb;
  v_investment_count integer;
  v_investment_value numeric;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required.'; END IF;
  SELECT p.id INTO v_player FROM public.players p
    WHERE p.owner_user_id = auth.uid() AND p.player_type = 'human'
    ORDER BY p.created_at DESC LIMIT 1;
  IF v_player IS NULL THEN RAISE EXCEPTION 'Player not found.'; END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', o.id, 'category', c.category, 'name', c.name, 'city', l.city,
    'country_code', l.country_code,
    'image_url', coalesce(
      nullif(c.metadata->'city_image_urls'->>(l.country_code || '|' || l.city),''),
      nullif(c.metadata->'city_image_urls'->>l.city,''),
      nullif(c.metadata->'location_image_urls'->>l.code,''),
      CASE WHEN l.code IS NOT NULL AND o.acquisition_type = 'starter_home' THEN nullif(c.metadata->>'home_country_image_url','') END,
      c.image_url)
  ) ORDER BY CASE c.category WHEN 'house_villa' THEN 0 WHEN 'apartment' THEN 1 WHEN 'car' THEN 2 WHEN 'private_jet' THEN 3 WHEN 'yacht' THEN 4 ELSE 5 END, c.category, c.name, o.id), '[]'::jsonb)
  INTO v_assets
  FROM public.private_life_player_assets o
  JOIN public.private_life_asset_catalog c ON c.code = o.catalog_code
  LEFT JOIN public.private_life_property_locations l ON l.code = o.location_code
  WHERE o.player_id = v_player AND o.sold_absolute_day IS NULL;

  SELECT count(*)::integer, coalesce(sum(round(p.quantity * coalesce(q.price, p.cost_basis::numeric / nullif(p.quantity,0)),2)),0)
  INTO v_investment_count, v_investment_value
  FROM public.private_life_investment_positions p
  LEFT JOIN public.private_life_investment_quotes q ON q.instrument_code = p.instrument_code
  WHERE p.player_id = v_player AND p.quantity > 0;
  RETURN jsonb_build_object('assets',v_assets,'investment_count',v_investment_count,'investment_value',v_investment_value);
END;
$function$;
REVOKE ALL ON FUNCTION public.get_overview_private_life_preview_v1() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_overview_private_life_preview_v1() TO authenticated;
