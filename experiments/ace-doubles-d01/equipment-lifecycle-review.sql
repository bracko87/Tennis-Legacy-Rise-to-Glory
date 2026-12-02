-- Isolated lifecycle review only. Archived final definitions; no live migration.
create or replace function public.prevent_broken_starter_regeneration_v1()
returns trigger language plpgsql security definer set search_path='public','pg_temp' as $$
begin
  if new.acquired_source='starter' and exists(
    select 1 from public.player_equipment_broken_starters_v1 b
    where b.player_id=new.player_id and b.catalog_item_id=new.catalog_item_id
  ) then return null; end if;
  return new;
end; $$;
create or replace function public.retire_broken_equipment_v1(p_inventory_id uuid)
returns jsonb language plpgsql security definer set search_path='public','pg_temp' as $$
declare
  v_item public.player_equipment_inventory%rowtype;
  v_type text;v_kind text;v_name text;v_new_id uuid;v_new_name text;
  v_owner uuid;v_equipped boolean:=false;v_slot text;
begin
  select * into v_item from public.player_equipment_inventory where id=p_inventory_id for update;
  if not found or v_item.condition>0 then return jsonb_build_object('status','not_broken');end if;
  select c.item_type,c.accessory_kind,concat_ws(' ',c.brand,c.model)
    into v_type,v_kind,v_name from public.equipment_catalog_items c where c.id=v_item.catalog_item_id;
  v_slot:=case when v_type='accessory' then v_kind else v_type end;
  perform 1 from public.player_equipment_loadouts where player_id=v_item.player_id for update;
  select
    exists(select 1 from public.player_equipment_loadouts l where l.player_id=v_item.player_id and v_item.id in (l.racket_inventory_id,l.shoes_inventory_id,l.apparel_inventory_id,l.string_inventory_id))
    or exists(select 1 from public.player_equipment_accessory_loadout a where a.player_id=v_item.player_id and a.inventory_id=v_item.id)
    or exists(select 1 from public.player_equipment_match_setups s where s.player_id=v_item.player_id and v_item.id in (s.racket_inventory_id,s.shoes_inventory_id,s.apparel_inventory_id))
    or exists(select 1 from public.player_equipment_match_setup_accessories a join public.player_equipment_match_setups s on s.id=a.setup_id where s.player_id=v_item.player_id and a.inventory_id=v_item.id)
    into v_equipped;
  if v_equipped then
    select i.id,concat_ws(' ',c.brand,c.model) into v_new_id,v_new_name
    from public.player_equipment_inventory i join public.equipment_catalog_items c on c.id=i.catalog_item_id
    where i.player_id=v_item.player_id and i.id<>v_item.id and i.condition>0 and c.is_active
      and c.item_type=v_type and (v_type<>'accessory' or c.accessory_kind=v_kind)
    order by i.condition desc,i.created_at asc,i.id asc limit 1;
    update public.player_equipment_loadouts set
      racket_inventory_id=case when racket_inventory_id=v_item.id then v_new_id else racket_inventory_id end,
      shoes_inventory_id=case when shoes_inventory_id=v_item.id then v_new_id else shoes_inventory_id end,
      apparel_inventory_id=case when apparel_inventory_id=v_item.id then v_new_id else apparel_inventory_id end,
      string_inventory_id=case when string_inventory_id=v_item.id then null else string_inventory_id end,
      updated_at=now()
    where player_id=v_item.player_id and v_item.id in (racket_inventory_id,shoes_inventory_id,apparel_inventory_id,string_inventory_id);
    update public.player_equipment_match_setups set
      racket_inventory_id=case when racket_inventory_id=v_item.id then v_new_id else racket_inventory_id end,
      shoes_inventory_id=case when shoes_inventory_id=v_item.id then v_new_id else shoes_inventory_id end,
      apparel_inventory_id=case when apparel_inventory_id=v_item.id then v_new_id else apparel_inventory_id end,
      updated_at=now()
    where player_id=v_item.player_id and v_item.id in (racket_inventory_id,shoes_inventory_id,apparel_inventory_id);
    if v_type='accessory' then
      if v_new_id is null then
        delete from public.player_equipment_accessory_loadout where player_id=v_item.player_id and inventory_id=v_item.id;
        delete from public.player_equipment_match_setup_accessories a using public.player_equipment_match_setups s where s.id=a.setup_id and s.player_id=v_item.player_id and a.inventory_id=v_item.id;
      else
        update public.player_equipment_accessory_loadout set inventory_id=v_new_id,updated_at=now() where player_id=v_item.player_id and inventory_id=v_item.id;
        update public.player_equipment_match_setup_accessories a set inventory_id=v_new_id from public.player_equipment_match_setups s where s.id=a.setup_id and s.player_id=v_item.player_id and a.inventory_id=v_item.id;
      end if;
    end if;
  end if;
  if v_item.acquired_source='starter' then
    insert into public.player_equipment_broken_starters_v1(player_id,catalog_item_id)
    values(v_item.player_id,v_item.catalog_item_id) on conflict do nothing;
  end if;
  select owner_user_id into v_owner from public.players where id=v_item.player_id;
  delete from public.player_equipment_inventory where id=v_item.id and player_id=v_item.player_id;
  if v_owner is not null then
    perform public.emit_notification_v1(v_owner,v_item.player_id,'equipment.condition.broken','Equipment broken: '||v_name,
      v_name||' reached 0% and was removed. '||case when not v_equipped then 'It was not equipped.' when v_new_id is null then 'No replacement available.' else 'Automatically equipped '||v_new_name||'.' end,
      '/game/equipment',jsonb_build_object('inventory_id',v_item.id,'item_type',v_type,'accessory_kind',v_kind,'replacement_inventory_id',v_new_id,'action_url','/game/equipment'),
      'equipment:broken:'||v_item.id::text);
  end if;
  return jsonb_build_object('status','removed','inventory_id',v_item.id,'replacement_inventory_id',v_new_id,'slot',v_slot);
end; $$;
create or replace function public.equipment_condition_lifecycle_v1()
returns trigger language plpgsql security definer set search_path='public','pg_temp' as $$
declare v_owner uuid; v_name text; v_type text; v_kind text;
begin
  if new.condition is not distinct from old.condition then return new; end if;
  if old.condition>=20 and new.condition<20 and new.condition>0 then
    select p.owner_user_id into v_owner from public.players p where p.id=new.player_id;
    select concat_ws(' ',c.brand,c.model),c.item_type,c.accessory_kind
      into v_name,v_type,v_kind from public.equipment_catalog_items c where c.id=new.catalog_item_id;
    if v_owner is not null then
      perform public.emit_notification_v1(v_owner,new.player_id,'equipment.condition.low',
        'Equipment warning: '||v_name,
        v_name||' is at '||new.condition||'% condition. Replace it before it breaks.',
        '/game/equipment',
        jsonb_build_object('inventory_id',new.id,'condition',new.condition,'item_type',v_type,
          'accessory_kind',v_kind,'action_url','/game/equipment'),
        'equipment:low20:'||new.id::text);
    end if;
  end if;
  if new.condition<=0 then perform public.retire_broken_equipment_v1(new.id); end if;
  return new;
end; $$;
CREATE TRIGGER equipment_prevent_starter_regeneration_v1 BEFORE INSERT ON public.player_equipment_inventory FOR EACH ROW EXECUTE FUNCTION public.prevent_broken_starter_regeneration_v1();
CREATE TRIGGER equipment_condition_lifecycle_after_update_v1 AFTER UPDATE OF condition ON public.player_equipment_inventory FOR EACH ROW WHEN (OLD.condition IS DISTINCT FROM NEW.condition) EXECUTE FUNCTION public.equipment_condition_lifecycle_v1();
REVOKE ALL ON FUNCTION public.prevent_broken_starter_regeneration_v1(),public.retire_broken_equipment_v1(uuid),public.equipment_condition_lifecycle_v1() FROM PUBLIC,anon,authenticated,service_role;
