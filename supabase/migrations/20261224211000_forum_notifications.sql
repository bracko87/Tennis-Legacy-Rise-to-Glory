begin;
create table public.tl_forum_notification_preferences (
 user_id uuid primary key references auth.users(id) on delete cascade,
 enabled boolean not null default true,
 since_at timestamptz not null default now()
);
create table public.tl_forum_thread_reads (
 user_id uuid not null references auth.users(id) on delete cascade,
 thread_id uuid not null references public.tl_forum_threads(id) on delete cascade,
 read_at timestamptz not null,
 primary key(user_id,thread_id)
);
alter table public.tl_forum_notification_preferences enable row level security;
alter table public.tl_forum_thread_reads enable row level security;
revoke all on public.tl_forum_notification_preferences,public.tl_forum_thread_reads from public,anon,authenticated;
create function public.tl_forum_notification_enabled_v1() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select enabled from public.tl_forum_notification_preferences where user_id=auth.uid()),true)
$$;
create function public.tl_forum_notification_set_v1(p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,true) then raise exception 'Permanent account required'; end if;
 insert into public.tl_forum_notification_preferences(user_id,enabled,since_at) values(auth.uid(),p_enabled,now())
 on conflict(user_id) do update set enabled=excluded.enabled,since_at=case when tl_forum_notification_preferences.enabled is distinct from excluded.enabled then now() else tl_forum_notification_preferences.since_at end;
end $$;
create function public.tl_forum_mark_read_v1(p_thread_id uuid,p_read_at timestamptz) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,true) then return; end if;
 insert into public.tl_forum_thread_reads values(auth.uid(),p_thread_id,least(p_read_at,now()))
 on conflict(user_id,thread_id) do update set read_at=greatest(tl_forum_thread_reads.read_at,excluded.read_at);
end $$;
create function public.tl_forum_unread_count_v1() returns bigint language sql stable security definer set search_path='' as $$
 with prefs as (select u.id, greatest(u.created_at,coalesce(p.since_at,'2026-12-24 21:00:00+00'::timestamptz)) as cutoff from auth.users u left join public.tl_forum_notification_preferences p on p.user_id=u.id where u.id=auth.uid() and coalesce(p.enabled,true) and not coalesce((auth.jwt()->>'is_anonymous')::boolean,true))
 select count(*) from prefs p join (
 select id as thread_id,author_id,created_at from public.tl_forum_threads union all select thread_id,author_id,created_at from public.tl_forum_replies
 ) m on m.author_id<>p.id left join public.tl_forum_thread_reads r on r.user_id=p.id and r.thread_id=m.thread_id
 where m.created_at>greatest(p.cutoff,coalesce(r.read_at,p.cutoff))
$$;
revoke all on function public.tl_forum_notification_enabled_v1(),public.tl_forum_notification_set_v1(boolean),public.tl_forum_mark_read_v1(uuid,timestamptz),public.tl_forum_unread_count_v1() from public,anon;
grant execute on function public.tl_forum_notification_enabled_v1(),public.tl_forum_notification_set_v1(boolean),public.tl_forum_mark_read_v1(uuid,timestamptz),public.tl_forum_unread_count_v1() to authenticated;
create function public.tl_blog_notification_count_v2() returns integer
language sql stable security definer set search_path='' as $blog$
 select count(*)::integer
 from public.tl_blog_entries e
 join auth.users u on u.id=auth.uid()
 where e.published_at <= now()
 and e.published_at >= greatest(u.created_at,'2026-12-24 21:00:00+00'::timestamptz)
 and not exists(select 1 from public.tl_blog_reads r where r.update_number=e.update_number and r.user_id=u.id)
$blog$;
revoke all on function public.tl_blog_notification_count_v2() from public,anon;
grant execute on function public.tl_blog_notification_count_v2() to authenticated;
commit;
