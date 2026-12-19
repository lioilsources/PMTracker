-- Describes everything PMTracker owns in one schema, one line per fact, so
-- that two schemas can be compared with diff:
--   psql "$DB_URL" -At -v schema=public    -f supabase/shared/catalog.sql
--   psql "$DB_URL" -At -v schema=pmtracker -f supabase/shared/catalog.sql
-- Read-only. Grants to anon and PUBLIC are left out on purpose: the schema of
-- a shared project gives them nothing (checked separately in CI).
\set QUIET on
SET search_path = '';

SELECT 'column ' || table_name || '.' || column_name || ' ' || udt_schema || '.' || udt_name
       || ' null=' || is_nullable || ' default=' || COALESCE(column_default, '')
  FROM information_schema.columns WHERE table_schema = :'schema' ORDER BY 1;

SELECT 'constraint ' || conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid)
  FROM pg_constraint WHERE connamespace = :'schema'::regnamespace ORDER BY 1;

SELECT 'index ' || indexdef FROM pg_indexes WHERE schemaname = :'schema' ORDER BY 1;

SELECT 'rls ' || oid::regclass || ' enabled=' || relrowsecurity || ' forced=' || relforcerowsecurity
  FROM pg_class WHERE relnamespace = :'schema'::regnamespace AND relkind = 'r' ORDER BY 1;

SELECT 'policy ' || tablename || ' ' || policyname || ' ' || permissive || ' ' || roles::text || ' ' || cmd
       || ' USING ' || COALESCE(qual, '-') || ' CHECK ' || COALESCE(with_check, '-')
  FROM pg_policies WHERE schemaname = :'schema' ORDER BY 1;

SELECT 'function ' || pg_get_functiondef(oid)
  FROM pg_proc WHERE pronamespace = :'schema'::regnamespace AND prokind = 'f' ORDER BY 1;

SELECT 'trigger ' || pg_get_triggerdef(t.oid)
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
 WHERE c.relnamespace = :'schema'::regnamespace AND NOT t.tgisinternal ORDER BY 1;

SELECT 'enum ' || t.typname || ' ' || string_agg(e.enumlabel, ',' ORDER BY e.enumsortorder)
  FROM pg_type t JOIN pg_enum e ON e.enumtypid = t.oid
 WHERE t.typnamespace = :'schema'::regnamespace GROUP BY t.typname ORDER BY 1;

SELECT 'view ' || viewname || ' ' || definition FROM pg_views WHERE schemaname = :'schema' ORDER BY 1;

SELECT 'sequence ' || sequencename FROM pg_sequences WHERE schemaname = :'schema' ORDER BY 1;

SELECT 'table grant ' || table_name || ' ' || grantee || ' ' || string_agg(privilege_type, ',' ORDER BY privilege_type)
  FROM information_schema.role_table_grants
 WHERE table_schema = :'schema' AND grantee IN ('authenticated', 'service_role')
 GROUP BY table_name, grantee ORDER BY 1;

SELECT 'execute ' || p.oid::regprocedure || ' ' || r.rolname || ' '
       || has_function_privilege(r.oid, p.oid, 'EXECUTE')
  FROM pg_proc p CROSS JOIN pg_roles r
 WHERE p.pronamespace = :'schema'::regnamespace AND r.rolname IN ('authenticated', 'service_role')
 ORDER BY 1;
