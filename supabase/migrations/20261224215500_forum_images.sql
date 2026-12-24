begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('forum-images','forum-images',true,1048576,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
create policy forum_image_insert on storage.objects for insert to authenticated
with check (bucket_id='forum-images' and (storage.foldername(name))[1]=auth.uid()::text and not coalesce((auth.jwt()->>'is_anonymous')::boolean,true));
create policy forum_image_delete on storage.objects for delete to authenticated
using (bucket_id='forum-images' and (storage.foldername(name))[1]=auth.uid()::text);
commit;
