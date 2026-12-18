-- The forgotten-timer auto-stop is scheduled and does what it says
-- (docs/PLAN.md §8, step 3).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

-- ---------- the schedule ----------
SELECT is(
  (SELECT count(*)::int FROM cron.job WHERE jobname = 'pmtracker-auto-stop'),
  1,
  'exactly one cron job is scheduled'
);
SELECT is(
  (SELECT schedule || ' / ' || active FROM cron.job WHERE jobname = 'pmtracker-auto-stop'),
  '*/5 * * * * / true',
  'it runs every five minutes and is active'
);
SELECT matches(
  (SELECT command FROM cron.job WHERE jobname = 'pmtracker-auto-stop'),
  'auto_stop_forgotten_entries\(\)',
  'it calls auto_stop_forgotten_entries()'
);

-- ---------- what the function does ----------
INSERT INTO auth.users (id, email) VALUES
  ('30000000-0000-0000-0000-00000000000a', 'mgr@autostop.test'),
  ('30000000-0000-0000-0000-0000000000a1', 'a1@autostop.test');
INSERT INTO companies (id, name) VALUES
  ('c3000000-0000-0000-0000-000000000000', 'Auto Stop Test s.r.o.');
INSERT INTO profiles (id, company_id, full_name, role) VALUES
  ('30000000-0000-0000-0000-00000000000a', 'c3000000-0000-0000-0000-000000000000', 'Marta Mala',  'manager'),
  ('30000000-0000-0000-0000-0000000000a1', 'c3000000-0000-0000-0000-000000000000', 'Alois Prvni', 'member');
INSERT INTO jobs (id, company_id, manager_id, name) VALUES
  ('a3000000-0000-0000-0000-000000000001', 'c3000000-0000-0000-0000-000000000000', '30000000-0000-0000-0000-00000000000a', 'Praha');

INSERT INTO time_entries (id, company_id, job_id, member_id, started_at, stopped_at, within_geofence) VALUES
  -- forgotten: running for 13 hours
  ('e3000000-0000-0000-0000-000000000001', 'c3000000-0000-0000-0000-000000000000', 'a3000000-0000-0000-0000-000000000001',
   '30000000-0000-0000-0000-0000000000a1', NOW() - INTERVAL '13 hours', NULL, TRUE),
  -- a long shift that is still fine: running for 11 hours
  ('e3000000-0000-0000-0000-000000000002', 'c3000000-0000-0000-0000-000000000000', 'a3000000-0000-0000-0000-000000000001',
   '30000000-0000-0000-0000-00000000000a', NOW() - INTERVAL '11 hours', NULL, TRUE),
  -- stopped by hand long ago
  ('e3000000-0000-0000-0000-000000000003', 'c3000000-0000-0000-0000-000000000000', 'a3000000-0000-0000-0000-000000000001',
   '30000000-0000-0000-0000-0000000000a1', NOW() - INTERVAL '3 days', NOW() - INTERVAL '3 days' + INTERVAL '8 hours', TRUE);

SELECT ok(public.auto_stop_forgotten_entries() >= 1, 'the function reports that it stopped something');
SELECT ok(
  (SELECT stopped_at IS NOT NULL AND auto_stopped FROM time_entries WHERE id = 'e3000000-0000-0000-0000-000000000001'),
  'the 13-hour entry is stopped and flagged'
);
SELECT ok(
  (SELECT stopped_at IS NULL AND NOT auto_stopped FROM time_entries WHERE id = 'e3000000-0000-0000-0000-000000000002'),
  'the 11-hour entry keeps running'
);
SELECT ok(
  (SELECT NOT auto_stopped FROM time_entries WHERE id = 'e3000000-0000-0000-0000-000000000003'),
  'an entry stopped by hand is not touched'
);
SELECT is(
  (SELECT count(*)::int FROM audit_log
    WHERE action = 'auto_stopped' AND entity_id = 'e3000000-0000-0000-0000-000000000001'),
  1,
  'the stop is written to the audit log'
);

-- ---------- nobody but the scheduler may call it ----------
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '30000000-0000-0000-0000-00000000000a', TRUE),
       set_config('request.jwt.claims', '{"sub":"30000000-0000-0000-0000-00000000000a","role":"authenticated"}', TRUE);
SELECT throws_ok(
  $$ SELECT public.auto_stop_forgotten_entries() $$,
  '42501', NULL,
  'a signed-in user may not stop other people''s timers'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
