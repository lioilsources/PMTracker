package main

import (
	"fmt"
	"os"
	"regexp"
	"strings"
	"testing"
)

// The bundle that gets installed in a real project, supabase/shared/pmtracker.sql.
// It goes into a database that already holds somebody's tables, so these
// tests read every statement of it and allow only what creates or configures
// objects of the schema pmtracker.

const committedBundle = "../../supabase/shared/pmtracker.sql"

func committedStatements(t *testing.T) []string {
	t.Helper()
	raw, err := os.ReadFile(committedBundle)
	if err != nil {
		t.Fatal(err)
	}
	text := string(raw)
	var out []string
	for i := 1; ; i++ {
		tag := fmt.Sprintf("$s%04d$", i)
		start := strings.Index(text, tag)
		if start < 0 {
			break
		}
		end := strings.Index(text[start+len(tag):], tag)
		if end < 0 {
			t.Fatalf("statement %d is not closed", i)
		}
		out = append(out, text[start+len(tag):start+len(tag)+end])
	}
	if len(out) < 100 {
		t.Fatalf("only %d statements found in %s", len(out), committedBundle)
	}
	return out
}

// Everything a statement of the bundle is allowed to be.
var allowedStatements = []*regexp.Regexp{
	regexp.MustCompile(`^CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions$`),
	regexp.MustCompile(`^CREATE SCHEMA "pmtracker"$`),
	regexp.MustCompile(`^SET LOCAL [a-z_]+ = [^;]+$`),
	regexp.MustCompile(`^SELECT pg_catalog\.set_config\('search_path', '', true\)$`),
	regexp.MustCompile(`^CREATE TYPE "pmtracker"\."`),
	regexp.MustCompile(`^CREATE OR REPLACE FUNCTION "pmtracker"\."`),
	regexp.MustCompile(`^CREATE TABLE IF NOT EXISTS "pmtracker"\."`),
	regexp.MustCompile(`^CREATE (UNIQUE )?INDEX "[a-z0-9_]+" ON "pmtracker"\."`),
	regexp.MustCompile(`^CREATE OR REPLACE TRIGGER "[a-z0-9_]+" (BEFORE|AFTER) [A-Z ]+ ON "pmtracker"\."`),
	regexp.MustCompile(`^CREATE POLICY "[a-z0-9_]+" ON "pmtracker"\."`),
	regexp.MustCompile(`^ALTER (TABLE( ONLY)?|FUNCTION|TYPE) "pmtracker"\."`),
	regexp.MustCompile(`^(GRANT|REVOKE) [A-Z, ]+ ON (SCHEMA|TABLE|FUNCTION|SEQUENCE) "pmtracker"`),
	regexp.MustCompile(`^REVOKE ALL ON ALL (TABLES|SEQUENCES|FUNCTIONS) IN SCHEMA "pmtracker" FROM PUBLIC, anon$`),
	regexp.MustCompile(`^COMMENT ON (SCHEMA|TABLE|COLUMN|FUNCTION|TYPE) "pmtracker"`),
	regexp.MustCompile(`^SELECT cron\.schedule\('pmtracker-auto-stop-pmtracker', '\*/5 \* \* \* \*', 'SELECT "pmtracker"\.auto_stop_forgotten_entries\(\)'\)$`),
	regexp.MustCompile(`^NOTIFY pgrst, 'reload schema'$`),
}

func TestCommittedBundleOnlyCreatesItsOwnObjects(t *testing.T) {
	for i, st := range committedStatements(t) {
		ok := false
		for _, re := range allowedStatements {
			if re.MatchString(st) {
				ok = true
				break
			}
		}
		if !ok {
			t.Errorf("statement %d is not on the allow list: %.120s", i+1, st)
		}
	}
}

var (
	dollarBody = regexp.MustCompile(`(?s)\$\$.*?\$\$|\$_\$.*?\$_\$`)
	qualified2 = regexp.MustCompile(`"([a-z_]+)"\."([a-z_0-9]+)"`)
	destroys   = regexp.MustCompile(`(?i)\b(DROP|TRUNCATE|DELETE FROM|ALTER ROLE|ALTER DATABASE|ALTER SYSTEM|ALTER EXTENSION|ALTER PUBLICATION|DISABLE ROW LEVEL)\b`)
)

// Outside function bodies a statement may name objects of three schemas:
// its own, extensions (PostGIS types) and auth (users as the target of a
// foreign key, uid() in policies). Never public, never another app's schema.
func TestCommittedBundleNamesNoForeignObjects(t *testing.T) {
	statements := committedStatements(t)
	// "table"."column" inside a policy is not a schema-qualified name.
	ownTables := map[string]bool{}
	tableDef := regexp.MustCompile(`^CREATE TABLE IF NOT EXISTS "pmtracker"\."([a-z_]+)"`)
	for _, st := range statements {
		if m := tableDef.FindStringSubmatch(st); m != nil {
			ownTables[m[1]] = true
		}
	}
	if len(ownTables) < 5 {
		t.Fatalf("only %d tables found in the bundle", len(ownTables))
	}
	authUses := map[string]int{}
	for i, st := range statements {
		if strings.Contains(st, "public") {
			t.Errorf("statement %d names public: %.120s", i+1, st)
		}
		outside := dollarBody.ReplaceAllString(st, "")
		if m := destroys.FindString(outside); m != "" {
			t.Errorf("statement %d contains %q: %.120s", i+1, m, st)
		}
		for _, m := range qualified2.FindAllStringSubmatch(outside, -1) {
			switch m[1] {
			case "pmtracker", "extensions":
			case "auth":
				authUses[m[2]]++
			default:
				if !ownTables[m[1]] {
					t.Errorf("statement %d names %s.%s: %.120s", i+1, m[1], m[2], st)
				}
			}
		}
	}
	// auth is only read: profiles point at auth.users, policies call auth.uid().
	for name := range authUses {
		if name != "users" && name != "uid" {
			t.Errorf("the bundle names auth.%s", name)
		}
	}
	if authUses["users"] == 0 {
		t.Error("expected the foreign key from profiles to auth.users")
	}
}

// The only statements that mention auth.users are foreign keys of the
// schema's own tables. None of them alters or writes the table.
func TestCommittedBundleOnlyReferencesAuthUsers(t *testing.T) {
	fk := regexp.MustCompile(`^ALTER TABLE ONLY "pmtracker"\."[a-z_]+"\s+ADD CONSTRAINT "[a-z_]+" FOREIGN KEY \("[a-z_]+"\) REFERENCES "auth"\."users"\("id"\)`)
	for i, st := range committedStatements(t) {
		outside := dollarBody.ReplaceAllString(st, "")
		if strings.Contains(outside, `"auth"."users"`) && !fk.MatchString(st) {
			t.Errorf("statement %d uses auth.users other than as a foreign key target: %.160s", i+1, st)
		}
	}
}

func TestCommittedBundleIsGuardedAndSingle(t *testing.T) {
	raw, err := os.ReadFile(committedBundle)
	if err != nil {
		t.Fatal(err)
	}
	sts := SplitStatements(string(raw))
	if len(sts) != 1 || !strings.HasPrefix(sts[0], "DO $schemabundle$") {
		t.Fatalf("the committed bundle is %d statements, want one DO block", len(sts))
	}
	for _, want := range []string{
		"IF to_regnamespace('pmtracker') IS NOT NULL THEN",
		"RAISE EXCEPTION 'schema pmtracker already exists",
	} {
		if !strings.Contains(sts[0], want) {
			t.Errorf("the committed bundle lacks %q", want)
		}
	}
}

// supabase/shared/export.sql is the data backup. A table added by a later
// migration must not be left out of it silently.
func TestExportCoversEveryTable(t *testing.T) {
	raw, err := os.ReadFile("../../supabase/shared/export.sql")
	if err != nil {
		t.Fatal(err)
	}
	export := string(raw)
	if got := len(SplitStatements(export)); got != 1 {
		t.Fatalf("export.sql is %d statements, supabase db query takes one", got)
	}
	tableDef := regexp.MustCompile(`^CREATE TABLE IF NOT EXISTS "pmtracker"\."([a-z_]+)"`)
	tables := 0
	for _, st := range committedStatements(t) {
		m := tableDef.FindStringSubmatch(st)
		if m == nil {
			continue
		}
		tables++
		if !strings.Contains(export, "'"+m[1]+"', (SELECT") || !strings.Contains(export, "FROM public."+m[1]+" t)") {
			t.Errorf("export.sql does not export the table %s", m[1])
		}
	}
	if tables < 8 {
		t.Fatalf("only %d tables found in the bundle", tables)
	}
	rewritten := Rewrite(export, "pmtracker")
	if strings.Contains(strings.SplitN(rewritten, "SELECT jsonb_build_object(", 2)[1], "public") {
		t.Error("the rewritten export still reads public")
	}
}

func TestCompareIsOneStatement(t *testing.T) {
	raw, err := os.ReadFile("../../supabase/shared/compare.sql")
	if err != nil {
		t.Fatal(err)
	}
	if got := len(SplitStatements(string(raw))); got != 1 {
		t.Fatalf("compare.sql is %d statements, supabase db query takes one", got)
	}
}
