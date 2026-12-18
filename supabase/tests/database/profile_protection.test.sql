-- Nobody promotes themselves and an admin stays inside their own company.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(16);

-- ---------- fixtures (as the owner, RLS does not apply) ----------
INSERT INTO auth.users (id, email) VALUES
  ('40000000-0000-0000-0000-000000000001', 'admin@protect.test'),
  ('40000000-0000-0000-0000-00000000000a', 'mgr@protect.test'),
  ('40000000-0000-0000-0000-00000000000b', 'mgr2@protect.test'),
  ('40000000-0000-0000-0000-0000000000a1', 'a1@protect.test'),
  ('50000000-0000-0000-0000-000000000001', 'admin@elsewhere.test'),
  ('50000000-0000-0000-0000-0000000000a1', 'x1@elsewhere.test');
INSERT INTO companies (id, name) VALUES
  ('c4000000-0000-0000-0000-000000000000', 'Protect Test s.r.o.'),
  ('c5000000-0000-0000-0000-000000000000', 'Elsewhere a.s.');
INSERT INTO profiles (id, company_id, full_name, role, manager_id) VALUES
  ('40000000-0000-0000-0000-000000000001', 'c4000000-0000-0000-0000-000000000000', 'Adam Admin',  'admin',   NULL),
  ('40000000-0000-0000-0000-00000000000a', 'c4000000-0000-0000-0000-000000000000', 'Marta Mala',  'manager', NULL),
  ('40000000-0000-0000-0000-00000000000b', 'c4000000-0000-0000-0000-000000000000', 'Milan Maly',  'manager', NULL),
  ('50000000-0000-0000-0000-000000000001', 'c5000000-0000-0000-0000-000000000000', 'Eva Jina',    'admin',   NULL),
  ('50000000-0000-0000-0000-0000000000a1', 'c5000000-0000-0000-0000-000000000000', 'Xaver Cizi',  'member',  NULL);
INSERT INTO profiles (id, company_id, full_name, role, manager_id) VALUES
  ('40000000-0000-0000-0000-0000000000a1', 'c4000000-0000-0000-0000-000000000000', 'Alois Prvni', 'member',
   '40000000-0000-0000-0000-00000000000a');

-- ============================================================
-- Member
-- ============================================================
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-0000000000a1', TRUE),
       set_config('request.jwt.claims', '{"sub":"40000000-0000-0000-0000-0000000000a1","role":"authenticated"}', TRUE);

SELECT throws_ok(
  $$ UPDATE profiles SET role = 'admin' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  '42501', NULL, 'a member cannot make themselves an admin'
);
SELECT throws_ok(
  $$ UPDATE profiles SET role = 'manager' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  '42501', NULL, 'a member cannot make themselves a manager'
);
SELECT throws_ok(
  $$ UPDATE profiles SET manager_id = '40000000-0000-0000-0000-00000000000b' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  '42501', NULL, 'a member cannot pick another manager'
);
SELECT throws_ok(
  $$ UPDATE profiles SET manager_id = NULL WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  '42501', NULL, 'a member cannot leave the roster'
);
SELECT throws_ok(
  $$ UPDATE profiles SET company_id = 'c5000000-0000-0000-0000-000000000000' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  '42501', NULL, 'a member cannot move to another company'
);
SELECT lives_ok(
  $$ UPDATE profiles SET full_name = 'Alois Prvni ml.' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  'a member can still correct their own name'
);
SELECT is(
  (SELECT full_name || ' / ' || role || ' / ' || manager_id FROM profiles WHERE id = '40000000-0000-0000-0000-0000000000a1'),
  'Alois Prvni ml. / member / 40000000-0000-0000-0000-00000000000a',
  'only the name changed'
);

-- ============================================================
-- Manager
-- ============================================================
SELECT set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-00000000000a', TRUE),
       set_config('request.jwt.claims', '{"sub":"40000000-0000-0000-0000-00000000000a","role":"authenticated"}', TRUE);

SELECT throws_ok(
  $$ UPDATE profiles SET role = 'admin' WHERE id = '40000000-0000-0000-0000-00000000000a' $$,
  '42501', NULL, 'a manager cannot make themselves an admin'
);

-- ============================================================
-- Admin of company 1
-- ============================================================
SELECT set_config('request.jwt.claim.sub', '40000000-0000-0000-0000-000000000001', TRUE),
       set_config('request.jwt.claims', '{"sub":"40000000-0000-0000-0000-000000000001","role":"authenticated"}', TRUE);

SELECT lives_ok(
  $$ UPDATE profiles SET role = 'manager' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  'an admin can change a role in their company'
);
SELECT lives_ok(
  $$ UPDATE profiles SET manager_id = '40000000-0000-0000-0000-00000000000b' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  'an admin can change a manager in their company'
);
SELECT is(
  (SELECT role || ' / ' || manager_id FROM profiles WHERE id = '40000000-0000-0000-0000-0000000000a1'),
  'manager / 40000000-0000-0000-0000-00000000000b',
  'the admin''s changes are stored'
);
SELECT throws_ok(
  $$ UPDATE profiles SET company_id = 'c5000000-0000-0000-0000-000000000000' WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  '42501', NULL, 'not even an admin moves a profile to another company'
);
SELECT is(
  (SELECT count(*)::int FROM profiles WHERE company_id = 'c5000000-0000-0000-0000-000000000000'),
  0,
  'an admin does not see profiles of another company'
);
SELECT lives_ok(
  $$ UPDATE profiles SET role = 'admin' WHERE id = '50000000-0000-0000-0000-0000000000a1' $$,
  'an update aimed at another company matches no row'
);

-- ============================================================
-- No signed-in user: the secret key, migrations
-- ============================================================
RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', TRUE), set_config('request.jwt.claims', '', TRUE);

SELECT is(
  (SELECT role::text FROM profiles WHERE id = '50000000-0000-0000-0000-0000000000a1'),
  'member',
  'the profile in the other company is unchanged'
);
SELECT lives_ok(
  $$ UPDATE profiles SET role = 'admin', manager_id = NULL WHERE id = '40000000-0000-0000-0000-0000000000a1' $$,
  'the setup script (no signed-in user) is not limited'
);

SELECT * FROM finish();
ROLLBACK;
