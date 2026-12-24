begin;
create or replace function public.tl_forum_write_v1(p_action text,p_id uuid default null,p_category text default null,p_title text default null,p_body text default null,p_reply_id uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); nm text; adm boolean; tid uuid; target public.tl_forum_threads%rowtype;
begin
 if uid is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,true) then raise exception 'Permanent account required'; end if;
 select trim(concat_ws(' ',first_name,last_name)) into nm from public.players where owner_user_id=uid limit 1;
 adm := coalesce(public.is_app_admin_v1(auth.uid()),false);
 if nm is null or nm='' then
  if not adm then raise exception 'Player required'; end if;
  nm := 'Administrator';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,0));
 if p_action in ('create','reply') and (exists(select 1 from public.tl_forum_threads where author_id=uid and created_at>now()-interval '10 seconds') or exists(select 1 from public.tl_forum_replies where author_id=uid and created_at>now()-interval '10 seconds')) then raise exception 'Please wait before posting again'; end if;
 if adm and p_action='category_save' then
  if p_category is null then raise exception 'Invalid category'; end if;
  if p_category !~ '^[a-z0-9-]{1,60}$' then raise exception 'Invalid category ID'; end if;
  if length(btrim(coalesce(p_title,''))) < 1 or length(btrim(coalesce(p_title,''))) > 100 then raise exception 'Invalid title'; end if;
  if length(btrim(coalesce(p_body,''))) < 1 or length(btrim(coalesce(p_body,''))) > 500 then raise exception 'Invalid description'; end if;
  insert into public.tl_forum_categories(id,title,description,sort_order) values(p_category,trim(p_title),trim(p_body),100)
  on conflict(id) do update set title=excluded.title,description=excluded.description;
  return null;
 end if;
 if adm and p_action='report_resolve' then
  delete from public.tl_forum_reports where id=p_id;
  return p_id;
 end if;
 if p_action='create' then
  if not exists(select 1 from public.tl_forum_categories where id=p_category and (not admin_only or adm)) then raise exception 'Category unavailable'; end if;
  insert into public.tl_forum_threads(category_id,author_id,author_name,title,body) values(p_category,uid,nm,trim(p_title),trim(p_body)) returning id into tid; return tid;
 end if;
 select * into target from public.tl_forum_threads where id=p_id for update;
 if not found then raise exception 'Thread unavailable'; end if;
 if p_action='reply' then
  if target.locked and not adm then raise exception 'Thread locked'; end if;
  insert into public.tl_forum_replies(thread_id,author_id,author_name,body) values(p_id,uid,nm,trim(p_body)) returning id into tid;
  update public.tl_forum_threads set updated_at=now() where id=p_id;
 elsif p_action='edit' then
  if p_reply_id is null then
   update public.tl_forum_threads set body=trim(p_body) where id=p_id and (adm or (author_id=uid and not locked));
  else
   update public.tl_forum_replies set body=trim(p_body) where id=p_reply_id and thread_id=p_id and (adm or (author_id=uid and not target.locked));
  end if;
  if not found then raise exception 'Edit not allowed'; end if;
 elsif p_action='report' then
  if p_reply_id is not null and not exists(select 1 from public.tl_forum_replies where id=p_reply_id and thread_id=p_id) then raise exception 'Reply unavailable'; end if;
  if exists(select 1 from public.tl_forum_reports where reporter_id=uid and created_at>now()-interval '30 seconds') then raise exception 'Please wait before reporting again'; end if;
  insert into public.tl_forum_reports(thread_id,reply_id,reporter_id,reason) values(p_id,p_reply_id,uid,trim(p_body));
 elsif adm and p_action='pin' then update public.tl_forum_threads set pinned=not pinned where id=p_id;
 elsif adm and p_action='lock' then update public.tl_forum_threads set locked=not locked where id=p_id;
 elsif p_action='delete' then
  if p_reply_id is null then
   if not adm then raise exception 'Action not allowed'; end if;
   delete from public.tl_forum_threads where id=p_id;
  else
   delete from public.tl_forum_replies where id=p_reply_id and thread_id=p_id and (adm or author_id=uid);
   if not found then raise exception 'Action not allowed'; end if;
  end if;
 else raise exception 'Action not allowed';
 end if;
 return coalesce(tid,p_id);
end $$;
revoke all on function public.tl_forum_write_v1(text,uuid,text,text,text,uuid) from public,anon,authenticated;
grant execute on function public.tl_forum_write_v1(text,uuid,text,text,text,uuid) to authenticated;

commit;
