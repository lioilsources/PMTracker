-- Read-only health check of a PMTracker backend before and during a pilot.
--   supabase db query --linked -f supabase/checks/pilot_backend.sql
--   supabase db query --local  -f supabase/checks/pilot_backend.sql
-- One row per check. stav is ok, pozor (look at it) or CHYBA (fix it before
-- people start using the project). Nothing is written.
WITH
rpc(signature) AS (
  VALUES ('public.start_tracking(uuid,double precision,double precision,text)'),
         ('public.stop_tracking(uuid,double precision,double precision)'),
         ('public.get_active_entry()'),
         ('public.get_today_seconds()'),
         ('public.get_member_utilization(date,date)'),
         ('public.get_timesheet_export(date,date,text)'),
         ('public.auto_stop_forgotten_entries()')
),
missing_rpc AS (
  SELECT string_agg(signature, ', ') AS list FROM rpc WHERE to_regprocedure(signature) IS NULL
),
anon_rpc AS (
  SELECT string_agg(signature, ', ') AS list FROM rpc
   WHERE to_regprocedure(signature) IS NOT NULL
     AND has_function_privilege('anon', to_regprocedure(signature), 'EXECUTE')
),
no_rls AS (
  SELECT string_agg(c.relname, ', ') AS list
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity
),
cron_job AS (
  SELECT jobid, schedule, active FROM cron.job WHERE jobname = 'pmtracker-auto-stop'
),
cron_last AS (
  SELECT d.status, d.end_time
    FROM cron.job_run_details d JOIN cron_job j ON j.jobid = d.jobid
   ORDER BY d.start_time DESC LIMIT 1
),
checks(ord, kontrola, stav, detail) AS (
  SELECT 1, 'migrace',
         'ok',
         'poslední: ' || COALESCE((SELECT max(version) FROM supabase_migrations.schema_migrations), 'žádná')
  UNION ALL
  SELECT 2, 'PostGIS ve schématu extensions',
         CASE WHEN n.nspname = 'extensions' THEN 'ok' ELSE 'CHYBA' END,
         'schéma: ' || COALESCE(n.nspname, 'rozšíření chybí')
    FROM (SELECT 1) one
    LEFT JOIN pg_extension e ON e.extname = 'postgis'
    LEFT JOIN pg_namespace n ON n.oid = e.extnamespace
  UNION ALL
  SELECT 3, 'funkce pro appku existují',
         CASE WHEN list IS NULL THEN 'ok' ELSE 'CHYBA' END,
         COALESCE('chybí: ' || list, 'všech 7')
    FROM missing_rpc
  UNION ALL
  SELECT 4, 'nepřihlášený nezavolá žádnou funkci',
         CASE WHEN list IS NULL THEN 'ok' ELSE 'CHYBA' END,
         COALESCE('anon smí: ' || list, 'anon nesmí nic')
    FROM anon_rpc
  UNION ALL
  SELECT 5, 'RLS na všech tabulkách v public',
         CASE WHEN list IS NULL THEN 'ok' ELSE 'CHYBA' END,
         COALESCE('bez RLS: ' || list, 'zapnuté všude')
    FROM no_rls
  UNION ALL
  SELECT 6, 'roli a vedoucího mění jen správce',
         CASE WHEN EXISTS (SELECT 1 FROM pg_trigger
                            WHERE tgname = 'trg_profiles_protect_columns'
                              AND tgrelid = 'public.profiles'::regclass AND tgenabled <> 'D')
              THEN 'ok' ELSE 'CHYBA' END,
         'trigger trg_profiles_protect_columns na tabulce profiles'
  UNION ALL
  SELECT 7, 'auto-stop je naplánovaný (pg_cron)',
         CASE WHEN (SELECT bool_and(active) FROM cron_job) THEN 'ok' ELSE 'CHYBA' END,
         COALESCE((SELECT 'rozvrh ' || schedule || CASE WHEN active THEN '' ELSE ', vypnutý' END FROM cron_job),
                  'job pmtracker-auto-stop neexistuje')
  UNION ALL
  SELECT 8, 'auto-stop naposledy doběhl',
         CASE WHEN NOT EXISTS (SELECT 1 FROM cron_last) THEN 'pozor'
              WHEN (SELECT status FROM cron_last) = 'succeeded' THEN 'ok'
              ELSE 'CHYBA' END,
         COALESCE((SELECT status || ' ' || to_char(end_time AT TIME ZONE 'Europe/Prague', 'YYYY-MM-DD HH24:MI') FROM cron_last),
                  'ještě neběžel (první běh do 5 minut po nasazení)')
  UNION ALL
  SELECT 9, 'žádné měření neběží déle než 12 hodin',
         CASE WHEN count(*) = 0 THEN 'ok' ELSE 'CHYBA' END,
         'běžících přes 12 h 10 min: ' || count(*)
    FROM public.time_entries
   WHERE stopped_at IS NULL AND started_at < NOW() - INTERVAL '12 hours 10 minutes'
  UNION ALL
  SELECT 10, 'aktivní zakázky mají místo',
         CASE WHEN count(*) FILTER (WHERE location IS NULL) = 0 THEN 'ok' ELSE 'pozor' END,
         'bez místa (poloha se u nich neověřuje): ' || count(*) FILTER (WHERE location IS NULL)
           || ' z ' || count(*)
    FROM public.jobs WHERE status = 'active'
  UNION ALL
  SELECT 11, 'každý účet má profil',
         CASE WHEN count(*) = 0 THEN 'ok' ELSE 'pozor' END,
         'účtů bez profilu (přihlásí se, ale nic neuvidí): ' || count(*)
    FROM auth.users u WHERE NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = u.id)
  UNION ALL
  SELECT 12, 'žádné testovací účty s veřejným heslem',
         CASE WHEN count(*) = 0 THEN 'ok' ELSE 'CHYBA' END,
         'účtů @pmtracker.test: ' || count(*)
    FROM auth.users WHERE email LIKE '%@pmtracker.test'
  UNION ALL
  SELECT 13, 'firma a lidé',
         CASE WHEN (SELECT count(*) FROM public.profiles WHERE role = 'admin') = 0 THEN 'pozor' ELSE 'ok' END,
         'firem: ' || (SELECT count(*) FROM public.companies)
           || ', admin: ' || (SELECT count(*) FROM public.profiles WHERE role = 'admin')
           || ', manager: ' || (SELECT count(*) FROM public.profiles WHERE role = 'manager')
           || ', member: ' || (SELECT count(*) FROM public.profiles WHERE role = 'member')
           || ', zakázek: ' || (SELECT count(*) FROM public.jobs)
           || ', záznamů času: ' || (SELECT count(*) FROM public.time_entries)
)
SELECT kontrola, stav, detail FROM checks ORDER BY ord;
