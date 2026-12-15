-- Run after applying the draft migration to a disposable database.
begin;
do $$
declare
  v_capacity integer;
  v_order integer[];
  v_count integer;
  v_blocks integer;
  v_n integer;
  i integer;
begin
  foreach v_capacity in array array[2,4,8,16,32] loop
    v_order:=public.national_knockout_seed_order_v1(v_capacity);
    if cardinality(v_order)<>v_capacity or v_order[1]<>1 or v_order[v_capacity]<>2 then
      raise exception 'Incorrect draw endpoints for %',v_capacity;
    end if;
    select count(distinct seed) into v_count from unnest(v_order) seed;
    if v_count<>v_capacity then raise exception 'Duplicate seed'; end if;
    if exists(select 1 from unnest(v_order) seed where seed<1 or seed>v_capacity) then
      raise exception 'Seed outside capacity';
    end if;
    v_n:=2;
    while v_n<=v_capacity loop
      select count(distinct ((ord-1)/(v_capacity/v_n))) into v_blocks
      from unnest(v_order) with ordinality as x(seed,ord) where seed<=v_n;
      if v_blocks<>v_n then raise exception 'Unbalanced draw'; end if;
      v_n:=v_n*2;
    end loop;
    for i in 1..v_capacity by 2 loop
      if v_order[i]+v_order[i+1]<>v_capacity+1 then raise exception 'Incorrect pairing'; end if;
    end loop;
  end loop;
  if public.national_knockout_seed_order_v1(32)<>array[1,32,17,16,9,24,25,8,5,28,21,12,13,20,29,4,3,30,19,14,11,22,27,6,7,26,23,10,15,18,31,2] then
    raise exception 'SQL and frontend seed order diverged';
  end if;
end;
$$;
rollback;
