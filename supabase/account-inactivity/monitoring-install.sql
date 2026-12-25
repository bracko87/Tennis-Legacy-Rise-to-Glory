-- Review before installation. Independent of retirement execution and guest jobs.
BEGIN;
CREATE TABLE IF NOT EXISTS private.tennis_inactivity_daily_audit_v1 (
 audit_date date PRIMARY KEY, checked_at timestamptz NOT NULL,
 protected_count bigint NOT NULL, approaching_count bigint NOT NULL, eligible_count bigint NOT NULL
);
ALTER TABLE private.tennis_inactivity_daily_audit_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.tennis_inactivity_daily_audit_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION private.record_tennis_inactivity_daily_audit_v1()
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$
 INSERT INTO private.tennis_inactivity_daily_audit_v1
 SELECT (now() AT TIME ZONE 'UTC')::date,now(),
 count(*) FILTER(WHERE auto_manager_protected),
 count(*) FILTER(WHERE NOT auto_manager_protected AND inactivity_days>=45 AND inactivity_days<60),
 count(*) FILTER(WHERE NOT auto_manager_protected AND inactivity_days>=60)
 FROM private.tennis_account_inactivity_v1
 ON CONFLICT(audit_date) DO UPDATE SET checked_at=excluded.checked_at,protected_count=excluded.protected_count,approaching_count=excluded.approaching_count,eligible_count=excluded.eligible_count;
$$;
REVOKE ALL ON FUNCTION private.record_tennis_inactivity_daily_audit_v1() FROM PUBLIC,anon,authenticated,service_role;
SELECT private.record_tennis_inactivity_daily_audit_v1();
SELECT cron.schedule('tennis-registered-inactivity-audit-v1','15 3 * * *','SELECT private.record_tennis_inactivity_daily_audit_v1();');
COMMIT;
