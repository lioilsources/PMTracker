-- get_timesheet_export(): who sees what, the period in local time and sums
-- that match a plain SQL query (docs/PLAN.md §8, step 10).
-- Run with: supabase test db
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(20);

-- ---------- fixtures (as the owner, RLS does not apply) ----------
-- Company 1: admin, manager A (roster a1, a2, owns the Praha job),
--            manager B (roster b1, owns the Brno job); a1 is lent to Brno.
-- Company 2: one manager and one member, to prove tenant isolation.
INSERT INTO auth.users (id, email) VALUES
  ('10000000-0000-0000-0000-000000000001', 'admin@export.test'),
  ('10000000-0000-0000-0000-00000000000a', 'mgr.a@export.test'),
  ('10000000-0000-0000-0000-00000000000b', 'mgr.b@export.test'),
  ('10000000-0000-0000-0000-0000000000a1', 'a1@export.test'),
  ('10000000-0000-0000-0000-0000000000a2', 'a2@export.test'),
  ('10000000-0000-0000-0000-0000000000b1', 'b1@export.test'),
  ('20000000-0000-0000-0000-00000000000a', 'mgr@other.test'),
  ('20000000-0000-0000-0000-0000000000a1', 'x1@other.test');

INSERT INTO companies (id, name) VALUES
  ('c1000000-0000-0000-0000-000000000000', 'Export Test s.r.o.'),
  ('c2000000-0000-0000-0000-000000000000', 'Other Company a.s.');

INSERT INTO profiles (id, company_id, full_name, role) VALUES
  ('10000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000000', 'Adam Admin',  'admin'),
  ('10000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-000000000000', 'Marta Mala',  'manager'),
  ('10000000-0000-0000-0000-00000000000b', 'c1000000-0000-0000-0000-000000000000', 'Milan Maly',  'manager'),
  ('10000000-0000-0000-0000-0000000000a1', 'c1000000-0000-0000-0000-000000000000', 'Alois Prvni', 'member'),
  ('10000000-0000-0000-0000-0000000000a2', 'c1000000-0000-0000-0000-000000000000', 'Alena Druha', 'member'),
  ('10000000-0000-0000-0000-0000000000b1', 'c1000000-0000-0000-0000-000000000000', 'Bedrich Bily', 'member'),
  ('20000000-0000-0000-0000-00000000000a', 'c2000000-0000-0000-0000-000000000000', 'Xenie Cizi',  'manager'),
  ('20000000-0000-0000-0000-0000000000a1', 'c2000000-0000-0000-0000-000000000000', 'Xaver Cizi',  'member');

UPDATE profiles SET manager_id = '10000000-0000-0000-0000-00000000000a'
 WHERE id IN ('10000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a2');
UPDATE profiles SET manager_id = '10000000-0000-0000-0000-00000000000b'
 WHERE id = '10000000-0000-0000-0000-0000000000b1';
UPDATE profiles SET manager_id = '20000000-0000-0000-0000-00000000000a'
 WHERE id = '20000000-0000-0000-0000-0000000000a1';

INSERT INTO jobs (id, company_id, manager_id, name) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000000', '10000000-0000-0000-0000-00000000000a', 'Praha'),
  ('b0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000000', '10000000-0000-0000-0000-00000000000b', 'Brno'),
  ('e0000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000000', '20000000-0000-0000-0000-00000000000a', 'Other job');

-- Times are written with the Prague winter offset (+01).
INSERT INTO time_entries (id, company_id, job_id, member_id, started_at, stopped_at, within_geofence, override_reason, auto_stopped) VALUES
  -- 1: a1 on Praha, 8.5 h
  ('e1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a1',
   '2026-12-01 07:00+01', '2026-12-01 15:30+01', TRUE, NULL, FALSE),
  -- 2: a1 lent to Brno, 4 h, outside the geofence with a reason
  ('e1000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000000', 'b0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a1',
   '2026-12-02 08:00+01', '2026-12-02 12:00+01', FALSE, 'Sklad; prevoz materialu', FALSE),
  -- 3: a2 on Praha, 4 h
  ('e1000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a2',
   '2026-12-01 07:15+01', '2026-12-01 11:15+01', TRUE, NULL, FALSE),
  -- 4: b1 on Brno, 1 h
  ('e1000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-000000000000', 'b0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000b1',
   '2026-12-01 09:00+01', '2026-12-01 10:00+01', TRUE, NULL, FALSE),
  -- 5: a1 on Praha, night shift over midnight, 6 h, belongs to 3 Dec
  ('e1000000-0000-0000-0000-000000000005', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a1',
   '2026-12-03 23:30+01', '2026-12-04 05:30+01', TRUE, NULL, FALSE),
  -- 6: a2 on Praha, 2 h, starts 00:30 Prague time on 1 Dec = 30 Nov in UTC
  ('e1000000-0000-0000-0000-000000000006', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a2',
   '2026-12-01 00:30+01', '2026-12-01 02:30+01', TRUE, NULL, FALSE),
  -- 7: a1 on Praha, still running
  ('e1000000-0000-0000-0000-000000000007', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a1',
   '2026-12-04 07:00+01', NULL, TRUE, NULL, FALSE),
  -- 8: a2 on Praha, 1 h on 30 Nov, outside the period
  ('e1000000-0000-0000-0000-000000000008', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a2',
   '2026-11-30 22:00+01', '2026-11-30 23:00+01', TRUE, NULL, FALSE),
  -- 9: a2 on Praha, forgotten timer stopped by the server after 12 h
  ('e1000000-0000-0000-0000-000000000009', 'c1000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a2',
   '2026-12-05 06:00+01', '2026-12-05 18:00+01', TRUE, NULL, TRUE),
  -- 10: the other company
  ('e1000000-0000-0000-0000-000000000010', 'c2000000-0000-0000-0000-000000000000', 'e0000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-0000000000a1',
   '2026-12-01 08:00+01', '2026-12-01 09:00+01', TRUE, NULL, FALSE);

-- Rows of the export for the test period, as a record set.
CREATE FUNCTION pg_temp.export_rows()
RETURNS TABLE(entry_id UUID, member_name TEXT, job_name TEXT, started_local TEXT,
              stopped_local TEXT, duration_seconds INTEGER, within_geofence BOOLEAN,
              override_reason TEXT, auto_stopped BOOLEAN)
LANGUAGE sql AS $$
  SELECT * FROM jsonb_to_recordset(public.get_timesheet_export('2026-12-01', '2026-12-07'))
    AS x(entry_id UUID, member_name TEXT, job_name TEXT, started_local TEXT,
         stopped_local TEXT, duration_seconds INTEGER, within_geofence BOOLEAN,
         override_reason TEXT, auto_stopped BOOLEAN)
$$;

-- ============================================================
-- Not signed in
-- ============================================================
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$ SELECT public.get_timesheet_export('2026-12-01', '2026-12-07') $$,
  '42501', NULL,
  'anon may not call the export'
);

-- ============================================================
-- Manager B: owns Brno, roster b1
-- ============================================================
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-00000000000b', TRUE),
       set_config('request.jwt.claims', '{"sub":"10000000-0000-0000-0000-00000000000b","role":"authenticated"}', TRUE);

SELECT is(
  (SELECT count(*)::int FROM pg_temp.export_rows()),
  2,
  'manager B gets two entries'
);
SELECT is(
  (SELECT count(*)::int FROM pg_temp.export_rows() WHERE job_name <> 'Brno'),
  0,
  'manager B sees only entries on their own job'
);
SELECT is(
  (SELECT count(*)::int FROM pg_temp.export_rows() WHERE entry_id = 'e1000000-0000-0000-0000-000000000001'),
  0,
  'manager B does not see a lent member''s entry on manager A''s job'
);
SELECT is(
  (SELECT sum(duration_seconds)::int FROM pg_temp.export_rows()),
  18000,
  'manager B: total is 4 h + 1 h'
);

-- ============================================================
-- Manager A: owns Praha, roster a1 + a2
-- ============================================================
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-00000000000a', TRUE),
       set_config('request.jwt.claims', '{"sub":"10000000-0000-0000-0000-00000000000a","role":"authenticated"}', TRUE);

SELECT is(
  (SELECT count(*)::int FROM pg_temp.export_rows()),
  7,
  'manager A gets own job + whole roster (incl. the entry on Brno), not b1 and not 30 Nov'
);
SELECT is(
  (SELECT count(*)::int FROM pg_temp.export_rows() WHERE member_name = 'Bedrich Bily'),
  0,
  'manager A does not see a foreign roster member on a foreign job'
);
SELECT results_eq(
  $$ SELECT member_name, job_name, sum(duration_seconds)::int
       FROM pg_temp.export_rows() GROUP BY 1, 2 ORDER BY 1, 2 $$,
  $$ VALUES ('Alena Druha', 'Praha', 64800),
            ('Alois Prvni', 'Brno',  14400),
            ('Alois Prvni', 'Praha', 52200) $$,
  'manager A: member x job sums are the expected ones'
);
SELECT results_eq(
  $$ SELECT member_name, job_name, sum(duration_seconds)::int
       FROM pg_temp.export_rows() GROUP BY 1, 2 ORDER BY 1, 2 $$,
  $$ SELECT p.full_name, j.name, sum(te.duration_seconds)::int
       FROM time_entries te
       JOIN profiles p ON p.id = te.member_id
       JOIN jobs j ON j.id = te.job_id
      WHERE te.started_at >= '2026-12-01 00:00+01' AND te.started_at < '2026-12-08 00:00+01'
      GROUP BY 1, 2 ORDER BY 1, 2 $$,
  'manager A: member x job sums match a plain SQL query over time_entries'
);
SELECT is(
  (SELECT started_local FROM pg_temp.export_rows() WHERE entry_id = 'e1000000-0000-0000-0000-000000000006'),
  '2026-12-01 00:30:00',
  'an entry started 00:30 Prague time is in the period and shown in local time'
);
SELECT is(
  (SELECT count(*)::int FROM pg_temp.export_rows() WHERE entry_id = 'e1000000-0000-0000-0000-000000000008'),
  0,
  'an entry from the day before the period is left out'
);
SELECT is(
  (SELECT started_local || ' -> ' || stopped_local FROM pg_temp.export_rows()
    WHERE entry_id = 'e1000000-0000-0000-0000-000000000005'),
  '2026-12-03 23:30:00 -> 2026-12-04 05:30:00',
  'a night shift is one row and belongs to the day it started'
);
SELECT ok(
  (SELECT stopped_local IS NULL AND duration_seconds IS NULL FROM pg_temp.export_rows()
    WHERE entry_id = 'e1000000-0000-0000-0000-000000000007'),
  'a running entry is listed without stop and duration'
);
SELECT ok(
  (SELECT auto_stopped FROM pg_temp.export_rows() WHERE entry_id = 'e1000000-0000-0000-0000-000000000009'),
  'an entry stopped by the server is flagged'
);
SELECT is(
  (SELECT string_agg(member_name, ',' ORDER BY ord)
     FROM (SELECT member_name, row_number() OVER () AS ord FROM pg_temp.export_rows()) t),
  'Alena Druha,Alena Druha,Alena Druha,Alois Prvni,Alois Prvni,Alois Prvni,Alois Prvni',
  'rows come sorted by member and start'
);
SELECT is(
  (SELECT array_agg(k ORDER BY k COLLATE "C")
     FROM jsonb_object_keys(public.get_timesheet_export('2026-12-01', '2026-12-07') -> 0) AS k),
  ARRAY['auto_stopped', 'duration_seconds', 'entry_id', 'job_id', 'job_name', 'member_id',
        'member_name', 'override_reason', 'started_at', 'started_local', 'stopped_at',
        'stopped_local', 'within_geofence'],
  'each JSON object has the keys the app reads'
);
SELECT is(
  public.get_timesheet_export('2027-01-01', '2027-01-31'),
  '[]'::jsonb,
  'a period without entries gives an empty array, not NULL'
);

-- ============================================================
-- Member a2
-- ============================================================
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-0000000000a2', TRUE),
       set_config('request.jwt.claims', '{"sub":"10000000-0000-0000-0000-0000000000a2","role":"authenticated"}', TRUE);

SELECT is(
  (SELECT count(*)::int || '/' || sum(duration_seconds)::int FROM pg_temp.export_rows()),
  '3/64800',
  'a member gets only their own entries'
);

-- ============================================================
-- Admin of company 1: no job, no roster
-- ============================================================
SELECT set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000001', TRUE),
       set_config('request.jwt.claims', '{"sub":"10000000-0000-0000-0000-000000000001","role":"authenticated"}', TRUE);

SELECT is(
  (SELECT count(*)::int || '/' || sum(duration_seconds)::int FROM pg_temp.export_rows()),
  '8/135000',
  'an admin gets every entry of their company and nothing from another one'
);

-- ============================================================
-- Manager of company 2
-- ============================================================
SELECT set_config('request.jwt.claim.sub', '20000000-0000-0000-0000-00000000000a', TRUE),
       set_config('request.jwt.claims', '{"sub":"20000000-0000-0000-0000-00000000000a","role":"authenticated"}', TRUE);

SELECT is(
  (SELECT string_agg(member_name, ',') FROM pg_temp.export_rows()),
  'Xaver Cizi',
  'another company sees only its own entry'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
