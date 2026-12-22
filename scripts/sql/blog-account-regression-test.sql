begin;
insert into auth.users(id,email) values ('b1000000-0000-4000-8000-000000000001','blog-test-a@example.invalid'),('b1000000-0000-4000-8000-000000000002','blog-test-b@example.invalid');
set local role authenticated;
select set_config('request.jwt.claim.sub','b1000000-0000-4000-8000-000000000001',true);
do $$
begin
 if public.tl_blog_unread_count_v1() <> 9 then raise exception 'Initial count incorrect'; end if;
 perform public.tl_blog_mark_read_v1(array[0,1,999999]);
 perform public.tl_blog_mark_read_v1(array[0,1]);
 if public.tl_blog_unread_count_v1() <> 7 then raise exception 'Mark read or retry failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','b1000000-0000-4000-8000-000000000002',true);
do $$
begin
 if public.tl_blog_unread_count_v1() <> 9 then raise exception 'Account isolation failed'; end if;
 if exists(select 1 from public.tl_blog_reads) then raise exception 'Read records leaked'; end if;
 begin
  insert into public.tl_blog_reads(user_id,update_number) values ('b1000000-0000-4000-8000-000000000001',2);
  raise exception 'Cross-account insert allowed';
 exception when insufficient_privilege then null;
 end;
 perform public.tl_blog_mark_read_v1(array(select update_number from public.tl_blog_entries));
 if public.tl_blog_unread_count_v1() <> 0 then raise exception 'Mark all failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','b1000000-0000-4000-8000-000000000001',true);
do $$ begin if public.tl_blog_unread_count_v1() <> 7 then raise exception 'Account A count changed'; end if; end $$;
reset role;
select 'Unread tracking, retries and account isolation passed' as result;
rollback;
