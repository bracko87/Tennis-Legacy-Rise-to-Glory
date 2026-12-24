begin;
create or replace function public.tl_forum_author_avatars_v1(p_author_ids uuid[])
returns table(author_id uuid,image_path text)
language sql stable security definer set search_path='' as $avatars$
 select distinct on (p.owner_user_id) p.owner_user_id,p.image_path
 from public.players p
 where p.owner_user_id=any(p_author_ids)
 and cardinality(p_author_ids)<=21
 and (exists(select 1 from public.tl_forum_threads t where t.author_id=p.owner_user_id)
 or exists(select 1 from public.tl_forum_replies r where r.author_id=p.owner_user_id))
 order by p.owner_user_id,p.id
$avatars$;
revoke all on function public.tl_forum_author_avatars_v1(uuid[]) from public,anon,authenticated;
grant execute on function public.tl_forum_author_avatars_v1(uuid[]) to anon,authenticated;
commit;
