package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const sampleDump = `\restrict abc123

SET statement_timeout = 0;
SET check_function_bodies = false;
SELECT pg_catalog.set_config('search_path', '', false);

CREATE SCHEMA IF NOT EXISTS "public";
ALTER SCHEMA "public" OWNER TO "pg_database_owner";
COMMENT ON SCHEMA "public" IS 'standard public schema';

CREATE TYPE "public"."user_role" AS ENUM (
    'admin',
    'member'
);

CREATE OR REPLACE FUNCTION "public"."is_admin"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public', 'extensions'
    AS $$
  SELECT EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin');
$$;

CREATE TABLE IF NOT EXISTS "public"."jobs" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "location" "extensions"."geography"(Point,4326)
);
ALTER TABLE "public"."jobs" OWNER TO "postgres";

CREATE POLICY "jobs_admin" ON "public"."jobs" USING ("public"."is_admin"());
ALTER TABLE "public"."jobs" ENABLE ROW LEVEL SECURITY;

ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";

GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";

REVOKE ALL ON FUNCTION "public"."is_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_admin"() TO "anon";
GRANT ALL ON FUNCTION "public"."is_admin"() TO "authenticated";

GRANT ALL ON TABLE "public"."jobs" TO "anon";
GRANT ALL ON TABLE "public"."jobs" TO "authenticated";
GRANT ALL ON TABLE "public"."jobs" TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
-- ALTER DEFAULT PRIVILEGES FOR ROLE "supabase_admin" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";

RESET ALL;

\unrestrict abc123
`

func bundle(t *testing.T) string {
	t.Helper()
	out, err := Bundle(sampleDump, "pmtracker", []string{"20260618000000", "20261218020000"})
	if err != nil {
		t.Fatal(err)
	}
	return out
}

func TestBundleMovesEverythingToTheSchema(t *testing.T) {
	out := bundle(t)
	for _, want := range []string{
		`$CREATE SCHEMA "pmtracker"$`,
		`CREATE TYPE "pmtracker"."user_role" AS ENUM`,
		`CREATE TABLE IF NOT EXISTS "pmtracker"."jobs"`,
		`SET "search_path" TO 'pmtracker', 'extensions'`,
		`USING ("pmtracker"."is_admin"())`,
		`"extensions"."geography"(Point,4326)`,
		`GRANT ALL ON TABLE "pmtracker"."jobs" TO "authenticated"$`,
		`REVOKE ALL ON FUNCTION "pmtracker"."is_admin"() FROM PUBLIC$`,
		`migrations up to 20261218020000`,
	} {
		if !strings.Contains(out, want) {
			t.Errorf("bundle lacks %q", want)
		}
	}
	if strings.Contains(out, `"public"`) || strings.Contains(out, "public.") || strings.Contains(out, "'public'") {
		t.Errorf("bundle still names public:\n%s", out)
	}
}

func TestBundleGivesAnonNothing(t *testing.T) {
	out := bundle(t)
	for _, line := range strings.Split(out, "\n") {
		if strings.Contains(line, "GRANT") && strings.Contains(line, "anon") {
			t.Errorf("grant to anon survived: %s", line)
		}
	}
	for _, want := range []string{
		`REVOKE ALL ON SCHEMA "pmtracker" FROM PUBLIC, anon$`,
		`GRANT USAGE ON SCHEMA "pmtracker" TO authenticated, service_role$`,
		`REVOKE ALL ON ALL TABLES IN SCHEMA "pmtracker" FROM PUBLIC, anon$`,
		`REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "pmtracker" FROM PUBLIC, anon$`,
	} {
		if !strings.Contains(out, want) {
			t.Errorf("bundle lacks %q", want)
		}
	}
}

func TestBundleLeavesTheRestOfTheProjectAlone(t *testing.T) {
	out := bundle(t)
	for _, banned := range []string{
		"DROP ", "PUBLICATION", "ALTER DEFAULT PRIVILEGES", "RESET ALL", `\restrict`, `\unrestrict`,
		"ALTER SCHEMA", "CREATE SCHEMA IF NOT EXISTS", "auth.users ", "CREATE EXTENSION IF NOT EXISTS pg_cron",
		"BEGIN;", "COMMIT",
	} {
		if strings.Contains(out, banned) {
			t.Errorf("bundle contains %q", banned)
		}
	}
	// Session settings of the dump must not outlive the transaction.
	if strings.Contains(out, "$SET ") && !strings.Contains(out, "$SET LOCAL statement_timeout = 0$") {
		t.Error("a setting of the dump is session-wide")
	}
	for _, line := range strings.Split(out, "\n") {
		if strings.Contains(line, "$SET ") && !strings.Contains(line, "$SET LOCAL ") {
			t.Errorf("session-wide setting: %s", line)
		}
	}
	if !strings.Contains(out, "set_config('search_path', '', true)") {
		t.Error("the empty search_path is not limited to the transaction")
	}
}

func TestBundleIsOneGuardedStatement(t *testing.T) {
	out := bundle(t)
	// One DO block: supabase db query takes a single statement, and a single
	// statement is atomic.
	sts := SplitStatements(out)
	if len(sts) != 1 || !strings.HasPrefix(sts[0], "DO $schemabundle$") {
		t.Fatalf("the bundle is %d statements, want one DO block", len(sts))
	}
	guard := strings.Index(out, "schema pmtracker already exists")
	create := strings.Index(out, `CREATE SCHEMA "pmtracker"`)
	loop := strings.Index(out, "FOREACH stmt IN ARRAY")
	if guard < 0 || create < 0 || guard > loop || loop > create {
		t.Error("the already-exists guard does not come before the statements")
	}
	for _, want := range []string{"pg_cron is not enabled", "PMTracker expects it in extensions", "EXECUTE stmt;"} {
		if !strings.Contains(out, want) {
			t.Errorf("bundle lacks %q", want)
		}
	}
	// The function body travels whole, inside its own quoting.
	if !strings.Contains(out, "AS $$\n  SELECT EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin');\n$$$s") {
		t.Error("a function body was cut at its inner semicolon")
	}
}

func TestSplitStatements(t *testing.T) {
	in := `-- a comment; with a semicolon
SELECT 'a;b', "c;d" FROM t; /* block; comment */
CREATE FUNCTION f() RETURNS text LANGUAGE sql AS $body$ SELECT ';'; -- kept
$body$;
SELECT 'it''s; fine';

  ;
SELECT $$x;y$$`
	got := SplitStatements(in)
	want := []string{
		`SELECT 'a;b', "c;d" FROM t`,
		"CREATE FUNCTION f() RETURNS text LANGUAGE sql AS $body$ SELECT ';'; -- kept\n$body$",
		`SELECT 'it''s; fine'`,
		`SELECT $$x;y$$`,
	}
	if len(got) != len(want) {
		t.Fatalf("got %d statements: %q", len(got), got)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("statement %d:\n got %q\nwant %q", i, got[i], want[i])
		}
	}
}

func TestBundleSchedulesItsOwnCronJob(t *testing.T) {
	out := bundle(t)
	if !strings.Contains(out, "'pmtracker-auto-stop-pmtracker'") {
		t.Error("the cron job must not share its name with the job of public")
	}
	if !strings.Contains(out, `'SELECT "pmtracker".auto_stop_forgotten_entries()'`) {
		t.Error("the cron job does not call the function of the schema")
	}
}

func TestBundleRejectsBadInput(t *testing.T) {
	if _, err := Bundle("SELECT 1;", "pmtracker", nil); err == nil {
		t.Error("an input without tables was accepted")
	}
	for _, schema := range []string{"public", "auth", "Pm", "pm-tracker", `x"; DROP`, ""} {
		if _, err := Bundle(sampleDump, schema, nil); err == nil {
			t.Errorf("schema %q was accepted", schema)
		}
	}
}

func TestRewritePointsAQueryAtTheSchema(t *testing.T) {
	in := `SELECT to_regprocedure('public.start_tracking(uuid)'), count(*)
  FROM public.time_entries te JOIN pg_namespace n ON n.nspname = 'public'
 WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'pmtracker-auto-stop');
GRANT EXECUTE ON FUNCTION f() TO PUBLIC;`
	out := Rewrite(in, "pmtracker")
	want := `SELECT to_regprocedure('pmtracker.start_tracking(uuid)'), count(*)
  FROM pmtracker.time_entries te JOIN pg_namespace n ON n.nspname = 'pmtracker'
 WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'pmtracker-auto-stop-pmtracker');
GRANT EXECUTE ON FUNCTION f() TO PUBLIC;`
	if out != want {
		t.Errorf("got:\n%s\nwant:\n%s", out, want)
	}
}

func TestMigrationAppliesAFileToTheSchema(t *testing.T) {
	in := `CREATE FUNCTION f() RETURNS int LANGUAGE sql SET search_path = public, extensions AS $$ SELECT 1 $$;
SELECT cron.schedule('pmtracker-auto-stop', '*/5 * * * *', $$SELECT public.auto_stop_forgotten_entries()$$);`
	out, err := Migration(in, "pmtracker", "20270101000000")
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		`$SET LOCAL search_path = "pmtracker", extensions$`,
		"schema pmtracker does not exist",
		"SET search_path = pmtracker, extensions AS",
		"'pmtracker-auto-stop-pmtracker'",
		"SELECT pmtracker.auto_stop_forgotten_entries()",
		"migrations up to 20270101000000",
		`REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "pmtracker" FROM PUBLIC, anon$`,
	} {
		if !strings.Contains(out, want) {
			t.Errorf("migration lacks %q in:\n%s", want, out)
		}
	}
}

// The checks in supabase/checks must not reach public once rewritten.
func TestChecksLeavePublicWhenRewritten(t *testing.T) {
	files, err := filepath.Glob("../../supabase/checks/*.sql")
	if err != nil || len(files) == 0 {
		t.Fatalf("no check files: %v", err)
	}
	for _, f := range files {
		raw, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		out := Rewrite(string(raw), "pmtracker")
		for _, table := range []string{"time_entries", "profiles", "jobs", "companies", "job_assignments"} {
			for _, kw := range []string{"FROM ", "JOIN "} {
				if strings.Contains(out, kw+table) {
					t.Errorf("%s: %s%s is not schema-qualified", filepath.Base(f), kw, table)
				}
			}
		}
		if strings.Contains(out, "public.") || strings.Contains(out, "'public'") {
			t.Errorf("%s still names public after the rewrite", filepath.Base(f))
		}
	}
}

func TestRunBundleReadsMigrationVersions(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"20260101000000_a.sql", "20260301000000_c.sql", "20260201000000_b.sql", "notes.txt"} {
		if err := os.WriteFile(filepath.Join(dir, name), nil, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	var out bytes.Buffer
	err := run([]string{"bundle", "-schema", "pmtracker", "-migrations", dir}, strings.NewReader(sampleDump), &out)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out.String(), "migrations up to 20260301000000") {
		t.Error("the newest migration version is not recorded")
	}
}
