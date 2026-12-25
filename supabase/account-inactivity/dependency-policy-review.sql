-- Review only: no deletes, no production changes.
-- Classify direct account foreign keys. Unlisted relationships block removal.
SELECT n.nspname AS schema_name,r.relname AS table_name,a.attname AS column_name,
CASE
 WHEN n.nspname='public' AND r.relname='players' AND a.attname='owner_user_id' THEN 'detach_preserve_player'
 WHEN n.nspname='public' AND r.relname IN ('notification_preferences','user_interface_preferences_v1','user_language_preferences','user_notifications','tl_forum_notification_preferences','tl_forum_thread_reads','tl_forum_topic_views','tl_blog_reads') AND c.confdeltype='c' THEN 'allow_account_cascade_after_review'
 WHEN n.nspname='control_center_private' AND r.relname='tennis_active_player_presence_v1' AND c.confdeltype='c' THEN 'allow_presence_cascade_after_final_eligibility_check'
 WHEN n.nspname='auth' THEN 'managed_auth_review'
 ELSE 'block_until_reviewed'
END AS proposed_policy
FROM pg_constraint c
JOIN pg_class r ON r.oid=c.conrelid
JOIN pg_namespace n ON n.oid=r.relnamespace
JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=c.conkey[1]
WHERE c.contype='f' AND c.confrelid='auth.users'::regclass
ORDER BY 1,2,3;
-- This classification is not sufficient to authorize deletion:
-- indirect cascades, non-FK references, sessions, storage and concurrent writes
-- require independent validation. Existing email workflows remain out of scope.
