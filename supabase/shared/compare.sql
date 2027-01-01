-- Compares everything PMTracker owns in public with what it owns in the
-- schema pmtracker of the same database. Read-only, one statement:
--   supabase db query --linked --project-ref <ref> -f supabase/shared/compare.sql
--   supabase db query --local -f supabase/shared/compare.sql
-- The first row is the summary ("rozdílů: 0" means the two are the same);
-- each further row is a fact found in only one of them.
--
-- A line is normalised by dropping the name of its own schema only, so a
-- table of pmtracker that used a type or function of public would show up.
-- Grants to anon and PUBLIC are left out on purpose: pmtracker gives them
-- nothing (checked separately in CI). Policy roles are printed in upper case
-- so that the role PUBLIC is not taken for the schema public.
WITH target(nsp) AS (VALUES ('public'), ('pmtracker')),
ns AS (
  SELECT t.nsp, n.oid FROM target t JOIN pg_namespace n ON n.nspname = t.nsp
),
raw(nsp, line) AS (
  SELECT c.table_schema::text,
         'column ' || c.table_name || '.' || c.column_name || ' ' || c.udt_schema || '.' || c.udt_name
         || ' null=' || c.is_nullable || ' default=' || COALESCE(c.column_default, '')
    FROM information_schema.columns c JOIN target t ON t.nsp = c.table_schema
  UNION ALL
  SELECT ns.nsp, 'constraint ' || cl.relname || ' ' || co.conname || ' ' || pg_get_constraintdef(co.oid)
    FROM pg_constraint co JOIN ns ON ns.oid = co.connamespace JOIN pg_class cl ON cl.oid = co.conrelid
  UNION ALL
  SELECT i.schemaname::text, 'index ' || i.indexdef
    FROM pg_indexes i JOIN target t ON t.nsp = i.schemaname
  UNION ALL
  SELECT ns.nsp, 'rls ' || c.relname || ' enabled=' || c.relrowsecurity || ' forced=' || c.relforcerowsecurity
    FROM pg_class c JOIN ns ON ns.oid = c.relnamespace WHERE c.relkind = 'r'
  UNION ALL
  SELECT p.schemaname::text,
         'policy ' || p.tablename || ' ' || p.policyname || ' ' || p.permissive || ' ' || upper(p.roles::text) || ' ' || p.cmd
         || ' USING ' || COALESCE(p.qual, '-') || ' CHECK ' || COALESCE(p.with_check, '-')
    FROM pg_policies p JOIN target t ON t.nsp = p.schemaname
  UNION ALL
  SELECT ns.nsp, 'function ' || pg_get_functiondef(p.oid)
    FROM pg_proc p JOIN ns ON ns.oid = p.pronamespace WHERE p.prokind = 'f'
  UNION ALL
  SELECT ns.nsp, 'trigger ' || pg_get_triggerdef(tg.oid)
    FROM pg_trigger tg JOIN pg_class c ON c.oid = tg.tgrelid JOIN ns ON ns.oid = c.relnamespace
   WHERE NOT tg.tgisinternal
  UNION ALL
  SELECT ns.nsp, 'enum ' || ty.typname || ' ' || string_agg(e.enumlabel, ',' ORDER BY e.enumsortorder)
    FROM pg_type ty JOIN pg_enum e ON e.enumtypid = ty.oid JOIN ns ON ns.oid = ty.typnamespace
   GROUP BY ns.nsp, ty.typname
  UNION ALL
  SELECT v.schemaname::text, 'view ' || v.viewname || ' ' || v.definition
    FROM pg_views v JOIN target t ON t.nsp = v.schemaname
  UNION ALL
  SELECT s.schemaname::text, 'sequence ' || s.sequencename
    FROM pg_sequences s JOIN target t ON t.nsp = s.schemaname
  UNION ALL
  SELECT g.table_schema::text,
         'table grant ' || g.table_name || ' ' || g.grantee || ' ' || string_agg(g.privilege_type, ',' ORDER BY g.privilege_type)
    FROM information_schema.role_table_grants g JOIN target t ON t.nsp = g.table_schema
   WHERE g.grantee IN ('authenticated', 'service_role')
   GROUP BY g.table_schema, g.table_name, g.grantee
  UNION ALL
  SELECT ns.nsp,
         'execute ' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ') ' || r.rolname || ' '
         || has_function_privilege(r.oid, p.oid, 'EXECUTE')
    FROM pg_proc p JOIN ns ON ns.oid = p.pronamespace
   CROSS JOIN pg_roles r
   WHERE r.rolname IN ('authenticated', 'service_role')
),
norm AS (
  SELECT nsp,
         regexp_replace(
           regexp_replace(line, '"?\m' || nsp || '\M"?\.', '', 'g'),
           '\m' || nsp || '\M', '@', 'g') AS line
    FROM raw
),
counted AS (
  SELECT nsp, line, count(*) AS n FROM norm GROUP BY nsp, line
),
diff AS (
  SELECT COALESCE(a.line, b.line) AS line, COALESCE(a.n, 0) AS in_public, COALESCE(b.n, 0) AS in_pmtracker
    FROM (SELECT line, n FROM counted WHERE nsp = 'public') a
    FULL JOIN (SELECT line, n FROM counted WHERE nsp = 'pmtracker') b USING (line)
   WHERE COALESCE(a.n, 0) <> COALESCE(b.n, 0)
),
report(ord, kde, radek) AS (
  SELECT 0, 'souhrn',
         'public: ' || (SELECT count(*) FROM norm WHERE nsp = 'public')
         || ' řádků, pmtracker: ' || (SELECT count(*) FROM norm WHERE nsp = 'pmtracker')
         || ' řádků, rozdílů: ' || (SELECT count(*) FROM diff)
  UNION ALL
  SELECT 1, CASE WHEN in_public > in_pmtracker THEN 'jen public' ELSE 'jen pmtracker' END, left(line, 400)
    FROM diff
)
SELECT kde, radek FROM report ORDER BY ord, kde, radek;
