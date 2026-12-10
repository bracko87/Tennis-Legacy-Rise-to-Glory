CREATE OR REPLACE FUNCTION public.control_center_bug_resolution_message_v1(p_report_id uuid, p_actor_id uuid, p_body text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare r public.bug_reports%rowtype; d public.bug_report_resolution_deliveries%rowtype; eligible boolean; history jsonb;
begin
 select * into r from public.bug_reports where id=p_report_id for update;
 if not found then raise exception 'Bug report not found.'; end if;
 select * into d from public.bug_report_resolution_deliveries where report_id=r.id order by sent_at desc,delivery_id desc limit 1;
 eligible:=r.user_id is not null and exists(select 1 from public.players where owner_user_id=r.user_id);
 if p_body is not null then
  if r.status<>'resolved' then raise exception 'Save the report as Resolved before sending a message.'; end if;
  if not eligible then raise exception 'No linked inbox account is available for this report.'; end if;
  if p_actor_id is null or not exists(select 1 from public.app_admins where user_id=p_actor_id and is_active) then raise exception 'An active source administrator is required.'; end if;
  if length(btrim(p_body)) not between 1 and 4000 then raise exception 'Message must contain 1–4000 characters.'; end if;
  if d.delivery_id is null or d.response is not null then
   insert into public.bug_report_resolution_deliveries(report_id,recipient_user_id,sent_by,message) values(r.id,r.user_id,p_actor_id,btrim(p_body)) returning * into d;
  end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('delivery_id',x.delivery_id,'sent_at',x.sent_at,'response',x.response,'response_body',x.response_body,'responded_at',x.responded_at,'message',x.message) order by x.sent_at desc),'[]'::jsonb) into history from public.bug_report_resolution_deliveries x where x.report_id=r.id;
 return jsonb_build_object('eligible',eligible,'status',r.status,'sent_at',case when d.response is null then d.sent_at else null end,'history',history);
end; $function$;
