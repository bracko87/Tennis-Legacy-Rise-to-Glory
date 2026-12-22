begin;
-- Audited first-parent Git build ranges, not confirmed deployment versions.
update public.tl_blog_entries e set release_version = v.build_range
from (values
(1,'1.1.9–1.2.9'),(2,'1.2.14–1.4.9'),(3,'1.5.6–1.5.18'),
(4,'1.5.19–1.6.2'),(5,'1.6.4–1.6.13'),(6,'1.6.14–1.6.15'),
(7,'1.6.16–1.7.16'),(8,'1.7.17–1.8.17')
) as v(update_number,build_range) where e.update_number=v.update_number;
commit;
