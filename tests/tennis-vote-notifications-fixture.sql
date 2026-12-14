-- Synthetic notification/admin contract. Never apply to production.
create table public.app_admins(user_id uuid unique, email text primary key, role text not null check(role='admin'),is_active boolean not null default true);
create table public.user_language_preferences(user_id uuid primary key,locale text not null);
create table public.notification_catalog(code text primary key,category text not null,label text not null,reason text not null,trigger_event text not null,trigger_condition text not null,trigger_mechanism text not null,source_name text,title_template text not null,message_template text not null,default_route text,severity text not null,default_in_app boolean not null,default_email boolean not null,default_push boolean not null,is_user_configurable boolean not null,is_active boolean not null);
create table public.notification_preferences(user_id uuid,notification_code text,in_app_enabled boolean,primary key(user_id,notification_code));
create table public.user_notifications(id uuid primary key default gen_random_uuid(),user_id uuid not null,player_id uuid,notification_code text not null,title text not null,message text not null,severity text,route text,payload jsonb,event_key text);
create unique index fixture_notification_event on public.user_notifications(user_id,event_key) where event_key is not null;
-- A failure switch exercises the outbox retry path without touching rewards.
create table public.fixture_notice_failure(code text primary key);
create function public.emit_notification_v1(p_user_id uuid,p_player_id uuid,p_notification_code text,p_title text,p_message text,p_route text,p_payload jsonb,p_event_key text)
returns uuid language plpgsql security definer set search_path='' as $emit$
declare v_id uuid; c public.notification_catalog%rowtype;
begin
 select * into strict c from public.notification_catalog where code=p_notification_code and is_active;
 if exists(select 1 from public.fixture_notice_failure where code=p_notification_code) then raise exception 'synthetic failure';end if;
 if c.is_user_configurable and exists(select 1 from public.notification_preferences where user_id=p_user_id and notification_code=p_notification_code and not in_app_enabled) then return null;end if;
 insert into public.user_notifications(user_id,player_id,notification_code,title,message,severity,route,payload,event_key)
 values(p_user_id,p_player_id,p_notification_code,p_title,p_message,c.severity,p_route,p_payload,p_event_key)
 on conflict(user_id,event_key) where event_key is not null do nothing returning id into v_id;
 return v_id;
end $emit$;
revoke all on function public.emit_notification_v1(uuid,uuid,text,text,text,text,jsonb,text) from public,anon,authenticated;
grant execute on function public.emit_notification_v1(uuid,uuid,text,text,text,text,jsonb,text) to service_role;
grant select on public.app_admins,public.user_language_preferences to service_role;
insert into public.app_admins(user_id,email,role) values('00000000-0000-4000-8000-000000000006','admin@example.invalid','admin');
insert into public.user_language_preferences values('00000000-0000-4000-8000-000000000001','de'),('00000000-0000-4000-8000-000000000002','sr');
