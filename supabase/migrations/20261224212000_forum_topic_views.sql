begin;
create table public.tl_forum_topic_views (
 thread_id uuid not null references public.tl_forum_threads(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 primary key(thread_id,user_id)
);
alter table public.tl_forum_topic_views enable row level security;
revoke all on public.tl_forum_topic_views from public,anon,authenticated;
create function public.tl_forum_record_view_v1(p_thread_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,true) then return; end if;
 insert into public.tl_forum_topic_views(thread_id,user_id) values(p_thread_id,auth.uid()) on conflict do nothing;
end $$;
create function public.tl_forum_view_count_v1(p_thread_id uuid) returns bigint language sql stable security definer set search_path='' as $$
 select count(*) from public.tl_forum_topic_views where thread_id=p_thread_id
$$;
revoke all on function public.tl_forum_record_view_v1(uuid),public.tl_forum_view_count_v1(uuid) from public,anon,authenticated;
grant execute on function public.tl_forum_record_view_v1(uuid) to authenticated;
grant execute on function public.tl_forum_view_count_v1(uuid) to anon,authenticated;
commit;
