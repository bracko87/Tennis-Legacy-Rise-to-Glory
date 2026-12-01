CREATE FUNCTION public.validate_match_replay_events_v1(p_events jsonb, p_duration integer) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'public'
    AS $_$
declare v_count integer;v_prev integer;v_off integer;r record;
begin
  if jsonb_typeof(p_events)<>'array' then return false;end if;
  v_count:=jsonb_array_length(p_events);if v_count=0 then return false;end if;
  v_prev:=-1;
  for r in select value,ordinality from jsonb_array_elements(p_events) with ordinality loop
    if not (r.value ? 'offset_seconds') or coalesce(r.value->>'offset_seconds','') !~ '^[0-9]+$' then return false;end if;
    v_off:=(r.value->>'offset_seconds')::integer;
    if v_off<v_prev or v_off>p_duration then return false;end if;
    v_prev:=v_off;
  end loop;
  return true;
end;$_$;
