-- Extension of disposable N03-E fixture only.
ALTER TABLE public.equipment_catalog_items ADD COLUMN item_type text,ADD COLUMN brand text DEFAULT 'Fixture',ADD COLUMN model text DEFAULT 'Gear',ADD COLUMN is_active boolean DEFAULT true;
UPDATE public.equipment_catalog_items SET item_type=CASE id WHEN n03_id(201) THEN 'racket' WHEN n03_id(202) THEN 'shoes' WHEN n03_id(203) THEN 'apparel' ELSE 'accessory' END;
ALTER TABLE public.player_equipment_inventory ADD COLUMN acquired_source text DEFAULT 'starter',ADD COLUMN created_at timestamptz DEFAULT now();
ALTER TABLE public.player_equipment_loadouts ADD COLUMN string_inventory_id uuid,ADD COLUMN updated_at timestamptz;
ALTER TABLE public.player_equipment_accessory_loadout ADD COLUMN updated_at timestamptz;
CREATE TABLE public.player_equipment_match_setups(id uuid PRIMARY KEY,player_id uuid,racket_inventory_id uuid,shoes_inventory_id uuid,apparel_inventory_id uuid,updated_at timestamptz);
CREATE TABLE public.player_equipment_match_setup_accessories(setup_id uuid,inventory_id uuid,updated_at timestamptz);
CREATE TABLE public.player_equipment_broken_starters_v1(player_id uuid,catalog_item_id uuid,broken_at timestamptz DEFAULT now(),PRIMARY KEY(player_id,catalog_item_id));
-- Synthetic notification sink; deduplication is a fixture contract, not the live implementation.
CREATE TABLE public.n03f_notifications(owner_id uuid,player_id uuid,code text,payload jsonb,event_key text PRIMARY KEY);
CREATE FUNCTION public.emit_notification_v1(uuid,uuid,text,text,text,text,jsonb,text) RETURNS void LANGUAGE sql AS $$ INSERT INTO public.n03f_notifications VALUES($1,$2,$3,$7,$8) ON CONFLICT(event_key) DO NOTHING $$;
-- One spare racket, no shoes spare; player 1 has a named match setup.
INSERT INTO public.player_equipment_inventory(id,player_id,catalog_item_id,condition,updated_at,acquired_source) VALUES(n03_id(501),n03_id(1),n03_id(201),75,now(),'purchase');
INSERT INTO public.player_equipment_match_setups VALUES(n03_id(601),n03_id(1),n03_id(311),n03_id(312),n03_id(313),now());
INSERT INTO public.player_equipment_match_setup_accessories VALUES(n03_id(601),n03_id(314),now());
UPDATE public.player_equipment_inventory SET condition=22 WHERE id=n03_id(311);
UPDATE public.player_equipment_inventory SET condition=5 WHERE id=n03_id(312);
UPDATE public.player_equipment_inventory SET condition=1 WHERE id=n03_id(314);
