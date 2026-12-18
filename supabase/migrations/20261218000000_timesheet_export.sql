-- ============================================================
-- PMTracker — Timesheet export (docs/PLAN.md §8, step 10)
-- 20261218000000_timesheet_export.sql
-- ============================================================
-- 1) Admin sees every time entry of their own company. Until now the SELECT
--    policy only knew "own entry / my job / my roster", so an admin who owns
--    no job and has no roster saw nothing, while get_member_utilization()
--    returned everything to them. Additive policy, company-scoped.
-- 2) get_timesheet_export(): one JSON object per time entry in a period.
--    The app turns it into a CSV file.

-- 1) Admin visibility
DROP POLICY IF EXISTS "time_entries_admin_company" ON time_entries;
CREATE POLICY "time_entries_admin_company" ON time_entries FOR SELECT
  USING (is_admin() AND company_id = get_my_company_id());

-- 2) Export
-- SECURITY INVOKER on purpose: who sees which entry is decided by the RLS
-- policies on time_entries, not by a second copy of those rules in here.
--
-- The period is a range of local calendar days in p_tz and an entry belongs
-- to the day it started on (a night shift is not split at midnight).
--
-- Returns a single JSONB array instead of a row set: PostgREST caps row sets
-- at max_rows (1000 by default) without telling the caller, which would
-- silently shorten a month of entries.
--
-- started_local / stopped_local are wall-clock times in p_tz, so the file
-- shows the same times no matter which time zone the phone is in.
CREATE OR REPLACE FUNCTION get_timesheet_export(
  p_from DATE,
  p_to   DATE,
  p_tz   TEXT DEFAULT 'Europe/Prague'
) RETURNS JSONB
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path = public, extensions
AS $$
  SELECT COALESCE(
    jsonb_agg(to_jsonb(r) ORDER BY r.member_name, r.started_at, r.entry_id),
    '[]'::jsonb
  )
  FROM (
    SELECT
      te.id                          AS entry_id,
      te.member_id,
      COALESCE(p.full_name, '')      AS member_name,
      te.job_id,
      COALESCE(j.name, '')           AS job_name,
      te.started_at,
      te.stopped_at,
      to_char(te.started_at AT TIME ZONE p_tz, 'YYYY-MM-DD HH24:MI:SS') AS started_local,
      to_char(te.stopped_at AT TIME ZONE p_tz, 'YYYY-MM-DD HH24:MI:SS') AS stopped_local,
      te.duration_seconds,
      te.within_geofence,
      te.override_reason,
      te.auto_stopped
    FROM time_entries te
    LEFT JOIN profiles p ON p.id = te.member_id
    LEFT JOIN jobs j ON j.id = te.job_id
    WHERE te.started_at >= (p_from::timestamp AT TIME ZONE p_tz)
      AND te.started_at <  ((p_to + 1)::timestamp AT TIME ZONE p_tz)
  ) r
$$;

REVOKE EXECUTE ON FUNCTION get_timesheet_export(DATE, DATE, TEXT) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION get_timesheet_export(DATE, DATE, TEXT) TO authenticated;
