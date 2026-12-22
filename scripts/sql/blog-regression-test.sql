begin;
-- Run only after all four blog installation scripts, preferably in a disposable database.
do $$
begin
 if (select count(*) from public.tl_blog_entries where update_number between 0 and 8) <> 9 then raise exception 'Missing historical entries'; end if;
 if exists (select 1 from public.tl_blog_entries e cross join unnest(array['de','fr','es','it','pt','ru','sr']) l(lang) where e.update_number between 0 and 8 and (coalesce(e.translations->l.lang->>'title','')='' or coalesce(e.translations->l.lang->>'body','')='')) then raise exception 'Missing translation'; end if;
 if exists (select 1 from public.tl_blog_entries where update_number between 1 and 8 and release_version is null) then raise exception 'Missing audited build range'; end if;
 if has_table_privilege('anon','public.tl_blog_entries','SELECT') or has_table_privilege('authenticated','public.tl_blog_entries','INSERT') or has_table_privilege('authenticated','public.tl_blog_entries','UPDATE') or has_table_privilege('authenticated','public.tl_blog_entries','DELETE') then raise exception 'Unexpected blog permissions'; end if;
 if has_function_privilege('anon','public.tl_blog_mark_read_v1(integer[])','EXECUTE') then raise exception 'Anonymous read tracking allowed'; end if;
 if (select count(*) from pg_class where oid in ('public.tl_blog_entries'::regclass,'public.tl_blog_reads'::regclass) and relrowsecurity) <> 2 then raise exception 'RLS missing'; end if;
end $$;
select 'Blog schema, historical content, translations and privileges passed' as result;
rollback;
