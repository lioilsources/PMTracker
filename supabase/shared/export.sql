-- Logical copy of PMTracker's data as one JSON document. Read-only, one
-- statement, needs neither Docker nor the database password:
--   supabase db query --linked --project-ref <ref> -o json -f supabase/shared/export.sql
-- Written for public. For the schema of a shared project:
--   go run ./tools/schemabundle rewrite -schema pmtracker < supabase/shared/export.sql
-- docs/pilot-backend.md, "Zálohy", says where the file belongs, what it
-- does not cover and how to restore from it.
--
-- auth_users holds only the accounts that have a profile here, so in a
-- project shared with another app its users stay out. The rows include
-- password hashes: treat the file as a secret.
SELECT jsonb_build_object(
  'format', 'pmtracker-export-1',
  'schema', 'public',
  'taken_at', now(),
  'note', obj_description('public'::regnamespace, 'pg_namespace'),
  'all_tables', (SELECT jsonb_agg(tablename::text ORDER BY tablename) FROM pg_tables WHERE schemaname = 'public'),
  'tables', jsonb_build_object(
    'companies', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.companies t),
    'profiles', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.profiles t),
    'projects', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.projects t),
    'jobs', (SELECT COALESCE(jsonb_agg(to_jsonb(t) - 'location'
                                       || jsonb_build_object('location', extensions.ST_AsEWKT(t.location))
                                       ORDER BY t.id), '[]'::jsonb) FROM public.jobs t),
    'job_assignments', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.job_assignments t),
    'tasks', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.tasks t),
    'time_entries', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.time_entries t),
    'audit_log', (SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.audit_log t)
  ),
  'auth_users', (SELECT COALESCE(jsonb_agg(to_jsonb(u) ORDER BY u.id), '[]'::jsonb)
                   FROM auth.users u WHERE u.id IN (SELECT id FROM public.profiles)),
  'auth_identities', (SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.id), '[]'::jsonb)
                        FROM auth.identities i WHERE i.user_id IN (SELECT id FROM public.profiles))
) AS doc;
