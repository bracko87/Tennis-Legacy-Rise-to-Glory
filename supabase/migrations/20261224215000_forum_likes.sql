begin;
create table public.tl_forum_likes (
 id uuid primary key default gen_random_uuid(),
 thread_id uuid references public.tl_forum_threads(id) on delete cascade,
 reply_id uuid references public.tl_forum_replies(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 check ((thread_id is null) <> (reply_id is null)),
 unique(thread_id,user_id), unique(reply_id,user_id)
);
alter table public.tl_forum_likes enable row level security;
revoke all on public.tl_forum_likes from public,anon,authenticated;
create function public.tl_forum_likes_v1(p_thread_id uuid)
returns table(post_id uuid,likes bigint,liked boolean)
language sql stable security definer set search_path='' as $likes$
 select coalesce(l.thread_id,l.reply_id),count(*),coalesce(bool_or(l.user_id=auth.uid()),false)
 from public.tl_forum_likes l
 where l.thread_id=p_thread_id or l.reply_id in (select r.id from public.tl_forum_replies r where r.thread_id=p_thread_id)
 group by coalesce(l.thread_id,l.reply_id)
$likes$;
create function public.tl_forum_like_set_v1(p_post_id uuid,p_reply boolean,p_liked boolean)
returns void language plpgsql security definer set search_path='' as $like$
declare uid uuid:=auth.uid(); author uuid;
begin
 if uid is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,true) or not exists(select 1 from public.players p where p.owner_user_id=uid) then raise exception 'Registered player required'; end if;
 if p_reply then select author_id into author from public.tl_forum_replies where id=p_post_id;
 else select author_id into author from public.tl_forum_threads where id=p_post_id; end if;
 if author is null or author=uid then raise exception 'Action not allowed'; end if;
 if p_liked then
 insert into public.tl_forum_likes(thread_id,reply_id,user_id) values(case when not p_reply then p_post_id end,case when p_reply then p_post_id end,uid) on conflict do nothing;
 else delete from public.tl_forum_likes where user_id=uid and ((p_reply and reply_id=p_post_id) or (not p_reply and thread_id=p_post_id)); end if;
end;
$like$;
revoke all on function public.tl_forum_likes_v1(uuid),public.tl_forum_like_set_v1(uuid,boolean,boolean) from public,anon,authenticated;
grant execute on function public.tl_forum_likes_v1(uuid) to anon,authenticated;
grant execute on function public.tl_forum_like_set_v1(uuid,boolean,boolean) to authenticated;
commit;
