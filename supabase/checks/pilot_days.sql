-- Hours per person and day, to compare with the hand-written timesheet
-- during a pilot (docs/pilot-runbook.md). Read-only.
--   supabase db query --linked -o csv -f supabase/checks/pilot_days.sql > run/dny.csv
-- Covers the current week and the five before it. An entry belongs to the
-- day it started on (Europe/Prague). A running entry counts up to now and
-- is flagged in the bezi column.
-- Runs as the database owner, so it sees every company in the project: a
-- pilot project holds one.
WITH bounds AS (
  SELECT (date_trunc('week', NOW() AT TIME ZONE 'Europe/Prague') - INTERVAL '5 weeks')
           AT TIME ZONE 'Europe/Prague' AS since
),
entries AS (
  SELECT p.full_name,
         (te.started_at AT TIME ZONE 'Europe/Prague')::date AS day,
         EXTRACT(EPOCH FROM COALESCE(te.stopped_at, NOW()) - te.started_at) AS seconds,
         te.stopped_at IS NULL AS running,
         te.within_geofence IS FALSE AS off_site,
         te.auto_stopped
    FROM public.time_entries te
    JOIN public.profiles p ON p.id = te.member_id
   WHERE te.started_at >= (SELECT since FROM bounds)
)
SELECT full_name                                   AS clen,
       to_char(day, 'YYYY-MM-DD')                  AS den,
       to_char(day, 'IYYY-"W"IW')                  AS tyden,
       round((sum(seconds) / 3600)::numeric, 2)    AS hodiny,
       count(*)                                    AS zaznamu,
       count(*) FILTER (WHERE off_site)            AS mimo_misto,
       count(*) FILTER (WHERE auto_stopped)        AS ukonceno_automaticky,
       count(*) FILTER (WHERE running)             AS bezi
  FROM entries
 GROUP BY full_name, day
 ORDER BY full_name, day;
