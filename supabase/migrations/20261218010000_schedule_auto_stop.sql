-- ============================================================
-- PMTracker — Schedule the auto-stop of forgotten timers
-- 20261218010000_schedule_auto_stop.sql
-- ============================================================
-- auto_stop_forgotten_entries() has existed since the first migration, but
-- nothing called it: scheduling was left as a manual step in the dashboard
-- and never happened. A forgotten timer kept running for days.
--
-- With the schedule in a migration every project gets it from
-- `supabase db push`. cron.schedule() with a job name replaces the job of
-- that name, so applying this twice does not create a second job.

SELECT cron.schedule(
  'pmtracker-auto-stop',
  '*/5 * * * *',
  $$SELECT public.auto_stop_forgotten_entries()$$
);
