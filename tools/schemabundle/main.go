// Command schemabundle prepares PMTracker's database for a Supabase project
// that is shared with another app, where PMTracker lives in its own schema
// instead of public.
//
//	schemabundle bundle    -schema pmtracker -migrations supabase/migrations < dump.sql > bundle.sql
//	schemabundle rewrite   -schema pmtracker < check.sql > check-pmtracker.sql
//	schemabundle migration -schema pmtracker supabase/migrations/<file>.sql > step.sql
//
// bundle turns a schema-only dump of public (supabase db dump --schema public)
// into one transaction that creates the same tables, functions and policies
// in another schema. rewrite points a query written for public at that
// schema. migration wraps a later migration file so that it applies there.
//
// See docs/pilot-backend.md, "Sdílený projekt".
package main

import (
	"bufio"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// CronJob is the pg_cron job name the migrations use for public.
const CronJob = "pmtracker-auto-stop"

var schemaName = regexp.MustCompile(`^[a-z][a-z0-9_]{0,30}$`)

func validSchema(s string) error {
	if !schemaName.MatchString(s) {
		return fmt.Errorf("schema %q: use lower-case letters, digits and _", s)
	}
	switch s {
	case "public", "auth", "extensions", "storage", "realtime", "cron", "vault", "graphql", "graphql_public", "pg_catalog", "information_schema":
		return fmt.Errorf("schema %q is taken by Supabase or Postgres", s)
	}
	return nil
}

// CronJobFor is the job name used for a schema other than public, so that
// both can live in one project without replacing each other's job.
func CronJobFor(schema string) string { return CronJob + "-" + schema }

var (
	qualified       = regexp.MustCompile(`\bpublic\.`)
	quotedQualified = regexp.MustCompile(`"public"\.`)
	quotedIdent     = regexp.MustCompile(`(SCHEMA|schema) "public"`)
	literal         = regexp.MustCompile(`'public'`)
	searchPath      = regexp.MustCompile(`(search_path\s*(?:=|TO)\s*)public\b`)
)

// Rewrite points SQL written for the public schema at schema: qualified
// names, the 'public' literal, search_path settings and the cron job name.
// GRANT ... TO PUBLIC (the pseudo-role, upper case) is left alone.
func Rewrite(sql, schema string) string {
	sql = quotedQualified.ReplaceAllString(sql, `"`+schema+`".`)
	sql = qualified.ReplaceAllString(sql, schema+".")
	sql = quotedIdent.ReplaceAllString(sql, `$1 "`+schema+`"`)
	sql = literal.ReplaceAllString(sql, "'"+schema+"'")
	sql = searchPath.ReplaceAllString(sql, "${1}"+schema)
	sql = strings.ReplaceAll(sql, CronJob, CronJobFor(schema))
	return sql
}

var (
	setLine       = regexp.MustCompile(`^SET (\w+) = `)
	anonGrant     = regexp.MustCompile(`(?i)\bTO "?anon"?;\s*$`)
	schemaDDL     = regexp.MustCompile(`(?i)^(CREATE SCHEMA|ALTER SCHEMA|COMMENT ON SCHEMA)\b`)
	defaultPrivs  = regexp.MustCompile(`(?i)^(-- )?ALTER DEFAULT PRIVILEGES\b`)
	publication   = regexp.MustCompile(`(?i)\bPUBLICATION\b`)
	psqlMeta      = regexp.MustCompile(`^\\`)
	searchPathCfg = regexp.MustCompile(`^SELECT pg_catalog\.set_config\('search_path', '', false\);`)
)

// Bundle turns a schema-only dump of public into an install script for
// schema. versions are the migration versions the dump was taken at.
func Bundle(dump, schema string, versions []string) (string, error) {
	if err := validSchema(schema); err != nil {
		return "", err
	}
	if !strings.Contains(dump, "CREATE TABLE") {
		return "", fmt.Errorf("the input has no CREATE TABLE: expected a schema-only dump of public")
	}

	var body strings.Builder
	sc := bufio.NewScanner(strings.NewReader(dump))
	sc.Buffer(make([]byte, 1024*1024), 16*1024*1024)
	for sc.Scan() {
		line := sc.Text()
		switch {
		case psqlMeta.MatchString(line), // \restrict, \connect
			schemaDDL.MatchString(line),    // the schema is created by the header
			defaultPrivs.MatchString(line), // set once in the footer
			publication.MatchString(line),  // realtime is not used
			anonGrant.MatchString(line),    // nobody reaches this schema without signing in
			strings.TrimSpace(line) == "RESET ALL;":
			continue
		case searchPathCfg.MatchString(line):
			// Keep the dump's empty search_path, but only for this transaction.
			line = "SELECT pg_catalog.set_config('search_path', '', true);"
		case setLine.MatchString(line):
			line = "SET LOCAL " + strings.TrimPrefix(line, "SET ")
		}
		body.WriteString(line)
		body.WriteByte('\n')
	}
	if err := sc.Err(); err != nil {
		return "", err
	}

	last := "none"
	if len(versions) > 0 {
		last = versions[len(versions)-1]
	}
	q := func(format string) string { return strings.ReplaceAll(format, "@", schema) }

	statements := []string{
		q(`CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions`),
		q(`CREATE SCHEMA "@"`),
		q(`COMMENT ON SCHEMA "@" IS 'PMTracker, migrations up to ` + last + `'`),
	}
	statements = append(statements, SplitStatements(Rewrite(body.String(), schema))...)
	statements = append(statements,
		// Access: signed-in users and the service role. Nothing for anon.
		q(`REVOKE ALL ON SCHEMA "@" FROM PUBLIC, anon`),
		q(`GRANT USAGE ON SCHEMA "@" TO authenticated, service_role`),
		q(`REVOKE ALL ON ALL TABLES IN SCHEMA "@" FROM PUBLIC, anon`),
		q(`REVOKE ALL ON ALL SEQUENCES IN SCHEMA "@" FROM PUBLIC, anon`),
		q(`REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "@" FROM PUBLIC, anon`),
		// The auto-stop of forgotten timers. cron.schedule() is not part of a dump.
		q(`SELECT cron.schedule('`+CronJobFor(schema)+`', '*/5 * * * *', 'SELECT "@".auto_stop_forgotten_entries()')`),
		`NOTIFY pgrst, 'reload schema'`,
	)

	header := q(`-- GENERATED by tools/schemabundle from the migrations. Do not edit.
-- PMTracker in the schema "@", for a Supabase project shared with another
-- app. Migrations up to ` + last + `. See docs/pilot-backend.md.
--
-- One statement, so it is one transaction: it either installs everything or
-- changes nothing. It refuses to run when the schema already exists.
`)
	guard := q(`  IF to_regnamespace('@') IS NOT NULL THEN
    RAISE EXCEPTION 'schema @ already exists: this script only installs from scratch';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    RAISE EXCEPTION 'pg_cron is not enabled: turn it on in Dashboard, Database, Extensions';
  END IF;
  SELECT n.nspname INTO postgis_schema
    FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace
   WHERE e.extname = 'postgis';
  IF postgis_schema IS NOT NULL AND postgis_schema <> 'extensions' THEN
    RAISE EXCEPTION 'postgis is installed in schema %, PMTracker expects it in extensions', postgis_schema;
  END IF;
`)
	return wrap(header, "  postgis_schema TEXT;\n", guard, statements)
}

// wrap puts the statements into a single DO block that runs them in order.
// One statement is what supabase db query accepts, and it makes the whole
// script atomic without BEGIN and COMMIT.
func wrap(header, declarations, guard string, statements []string) (string, error) {
	const outer = "$schemabundle$"
	var out strings.Builder
	out.WriteString(header)
	out.WriteString("DO " + outer + "\nDECLARE\n" + declarations + "  stmt TEXT;\nBEGIN\n" + guard)
	out.WriteString("  FOREACH stmt IN ARRAY ARRAY[\n")
	for i, st := range statements {
		tag := fmt.Sprintf("$s%04d$", i+1)
		if strings.Contains(st, tag) || strings.Contains(st, outer) {
			return "", fmt.Errorf("statement %d contains the quoting tag %s", i+1, tag)
		}
		out.WriteString(tag + st + tag)
		if i < len(statements)-1 {
			out.WriteString(",")
		}
		out.WriteString("\n")
	}
	out.WriteString("  ]::TEXT[] LOOP\n    EXECUTE stmt;\n  END LOOP;\nEND\n" + outer + ";\n")
	return out.String(), nil
}

// SplitStatements cuts SQL at the semicolons that end statements: not those
// inside strings, quoted identifiers, dollar-quoted bodies or comments.
// Comments and blank chunks between statements are dropped.
func SplitStatements(sql string) []string {
	var out []string
	var cur strings.Builder
	flush := func() {
		if st := strings.TrimSpace(cur.String()); st != "" {
			out = append(out, st)
		}
		cur.Reset()
	}
	for i := 0; i < len(sql); {
		c := sql[i]
		switch {
		case c == '-' && strings.HasPrefix(sql[i:], "--"):
			end := strings.IndexByte(sql[i:], '\n')
			if end < 0 {
				end = len(sql) - i
			}
			i += end // the comment is dropped, its newline is kept
		case c == '/' && strings.HasPrefix(sql[i:], "/*"):
			end := strings.Index(sql[i+2:], "*/")
			if end < 0 {
				i = len(sql)
			} else {
				i += end + 4
			}
		case c == '\'' || c == '"':
			j := i + 1
			for j < len(sql) {
				if sql[j] == c {
					if j+1 < len(sql) && sql[j+1] == c { // doubled quote
						j += 2
						continue
					}
					break
				}
				j++
			}
			if j >= len(sql) {
				j = len(sql) - 1
			}
			cur.WriteString(sql[i : j+1])
			i = j + 1
		case c == '$':
			if tag := dollarTag.FindString(sql[i:]); tag != "" {
				end := strings.Index(sql[i+len(tag):], tag)
				if end < 0 {
					cur.WriteString(sql[i:])
					i = len(sql)
				} else {
					stop := i + len(tag) + end + len(tag)
					cur.WriteString(sql[i:stop])
					i = stop
				}
			} else {
				cur.WriteByte(c)
				i++
			}
		case c == ';':
			flush()
			i++
		default:
			cur.WriteByte(c)
			i++
		}
	}
	flush()
	return out
}

var dollarTag = regexp.MustCompile(`^\$[A-Za-z_]*\$`)

// Migration wraps one migration file, written for public, so that it applies
// to schema: unqualified names resolve there for the transaction.
func Migration(sql, schema, version string) (string, error) {
	if err := validSchema(schema); err != nil {
		return "", err
	}
	q := func(format string) string { return strings.ReplaceAll(format, "@", schema) }
	statements := []string{q(`SET LOCAL search_path = "@", extensions`)}
	statements = append(statements, SplitStatements(Rewrite(sql, schema))...)
	statements = append(statements,
		q(`REVOKE ALL ON ALL TABLES IN SCHEMA "@" FROM PUBLIC, anon`),
		q(`REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "@" FROM PUBLIC, anon`),
		q(`COMMENT ON SCHEMA "@" IS 'PMTracker, migrations up to `+version+`'`),
		`NOTIFY pgrst, 'reload schema'`,
	)
	header := "-- GENERATED by tools/schemabundle from migration " + version + ". Do not edit.\n"
	guard := q(`  IF to_regnamespace('@') IS NULL THEN
    RAISE EXCEPTION 'schema @ does not exist: install supabase/shared/@.sql first';
  END IF;
`)
	return wrap(header, "", guard, statements)
}

var versionPrefix = regexp.MustCompile(`^(\d{14})_.*\.sql$`)

// Versions lists the migration versions in dir, oldest first.
func Versions(dir string) ([]string, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	var versions []string
	for _, e := range entries {
		if m := versionPrefix.FindStringSubmatch(e.Name()); m != nil {
			versions = append(versions, m[1])
		}
	}
	sort.Strings(versions)
	return versions, nil
}

func run(args []string, stdin io.Reader, stdout io.Writer) error {
	if len(args) == 0 {
		return fmt.Errorf("usage: schemabundle bundle|rewrite|migration -schema <name> ...")
	}
	fs := flag.NewFlagSet(args[0], flag.ContinueOnError)
	schema := fs.String("schema", "pmtracker", "target schema")
	migrations := fs.String("migrations", "supabase/migrations", "migration directory (bundle)")
	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	if err := validSchema(*schema); err != nil {
		return err
	}

	switch args[0] {
	case "bundle":
		dump, err := io.ReadAll(stdin)
		if err != nil {
			return err
		}
		versions, err := Versions(*migrations)
		if err != nil {
			return err
		}
		out, err := Bundle(string(dump), *schema, versions)
		if err != nil {
			return err
		}
		_, err = io.WriteString(stdout, out)
		return err
	case "rewrite":
		in, err := io.ReadAll(stdin)
		if err != nil {
			return err
		}
		_, err = io.WriteString(stdout, Rewrite(string(in), *schema))
		return err
	case "migration":
		if fs.NArg() != 1 {
			return fmt.Errorf("usage: schemabundle migration -schema <name> <file.sql>")
		}
		m := versionPrefix.FindStringSubmatch(filepath.Base(fs.Arg(0)))
		if m == nil {
			return fmt.Errorf("%s: not a migration file name", fs.Arg(0))
		}
		in, err := os.ReadFile(fs.Arg(0))
		if err != nil {
			return err
		}
		out, err := Migration(string(in), *schema, m[1])
		if err != nil {
			return err
		}
		_, err = io.WriteString(stdout, out)
		return err
	}
	return fmt.Errorf("unknown command %q", args[0])
}

func main() {
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "schemabundle:", err)
		os.Exit(1)
	}
}
