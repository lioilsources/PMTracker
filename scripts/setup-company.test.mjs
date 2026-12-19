// Tests for setup-company.mjs.
//   node --test scripts/setup-company.test.mjs                    unit tests only
//   node --env-file=.env --test scripts/setup-company.test.mjs    plus the run against a LOCAL Supabase
//
// The integration part creates accounts and data, so it only runs when
// SUPABASE_URL points at localhost (supabase start). It needs
// SUPABASE_SECRET_KEY and SUPABASE_PUBLISHABLE_KEY as well.

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { describe, test } from 'node:test';

import { buildPlan, generatePassword, parseCsv, schemaHeaders } from './setup-company.mjs';

const here = import.meta.dirname;
const script = path.join(here, 'setup-company.mjs');
const peopleTemplate = readFileSync(path.join(here, 'templates', 'people.csv'), 'utf8');
const jobsTemplate = readFileSync(path.join(here, 'templates', 'jobs.csv'), 'utf8');

describe('parseCsv', () => {
  test('reads semicolons, quotes, doubled quotes, CRLF and a BOM', () => {
    const rows = parseCsv('\uFEFFa;b;c\r\n1;"x;y";"say ""hi"""\r\n\r\n2;;\r\n');
    assert.deepEqual(rows, [['a', 'b', 'c'], ['1', 'x;y', 'say "hi"'], ['2', '', '']]);
  });

  test('falls back to commas when the header has no semicolon', () => {
    assert.deepEqual(parseCsv('a,b\n1,2'), [['a', 'b'], ['1', '2']]);
  });
});

describe('buildPlan', () => {
  test('the templates are valid: ten people, three jobs, no warnings', () => {
    const plan = buildPlan(peopleTemplate, jobsTemplate);
    assert.deepEqual(plan.errors, []);
    assert.deepEqual(plan.warnings, []);
    assert.equal(plan.people.length, 10);
    assert.equal(plan.jobs.length, 3);
    assert.equal(plan.people.reduce((n, p) => n + p.jobCodes.length, 0), 14);
    assert.deepEqual(plan.people.map((p) => p.role).sort(), [
      'admin', 'manager', ...Array(8).fill('member'),
    ]);
    assert.deepEqual(
      plan.jobs.map((j) => [j.code, j.lat, j.lon, j.radius, j.estimatedHours]),
      [['KARLIN', 50.0929, 14.4476, 150, 320], ['PLZEN', 49.7475, 13.3776, 200, 180], ['SKLAD', 50.103, 14.45, 250, null]],
    );
  });

  test('reports every problem with its line and writes no plan', () => {
    const people = [
      'full_name;email;role;manager_email;jobs',
      'Ada;ada@firma.test;manager;;',
      'Bob;bob@firma.test;boss;ada@firma.test;A',
      'Cyd;not-an-email;;nobody@firma.test;A|ZZZ',
      'Dan;ada@firma.test;member;bob@firma.test;',
    ].join('\n');
    const jobs = [
      'code;name;manager_email;lat;lon;geofence_radius_m',
      'A;Job A;ada@firma.test;50.1;;200',
      'B;Job B;bob@firma.test;95;14;0',
      'A;Job C;ghost@firma.test;;;',
    ].join('\n');
    const { errors } = buildPlan(people, jobs);
    const expected = [
      'lidé, řádek 3: role „boss“ není admin, manager ani member',
      'lidé, řádek 4: „not-an-email“ není e-mail',
      'lidé, řádek 5: e-mail ada@firma.test je v souboru dvakrát',
      'zakázky, řádek 2: lat a lon musí být vyplněné obě, nebo žádná',
      'zakázky, řádek 3: lat „95“ není šířka',
      'zakázky, řádek 3: geofence_radius_m „0“ není kladné celé číslo',
      'zakázky, řádek 4: code „A“ je v souboru dvakrát',
      'zakázky, řádek 4: vedoucí ghost@firma.test není v souboru lidí',
      'lidé, řádek 4: vedoucí nobody@firma.test není v souboru lidí',
      'lidé, řádek 4: zakázka „ZZZ“ není v souboru zakázek',
    ];
    for (const message of expected) {
      assert.ok(errors.includes(message), `missing: ${message}\ngot:\n${errors.join('\n')}`);
    }
  });

  test('a missing column is an error, a job without a place is a warning', () => {
    assert.deepEqual(buildPlan('full_name;role\nAda;admin', jobsTemplate).errors, ['lidé: chybí sloupec „email“']);
    const plan = buildPlan(
      'full_name;email;role\nAda;ada@firma.test;admin',
      'code;name;manager_email\nA;Job A;ada@firma.test',
    );
    assert.deepEqual(plan.errors, []);
    assert.equal(plan.warnings.length, 1);
    assert.match(plan.warnings[0], /nemá místo/);
  });
});

test('generatePassword gives three readable groups and does not repeat', () => {
  const a = generatePassword();
  assert.match(a, /^[a-hjkmnp-z2-9]{4}-[a-hjkmnp-z2-9]{4}-[a-hjkmnp-z2-9]{4}$/);
  assert.notEqual(a, generatePassword());
});

// ---------- against a local Supabase ----------

const url = process.env.SUPABASE_URL?.replace(/\/+$/, '');
const secret = process.env.SUPABASE_SECRET_KEY;
const publishable = process.env.SUPABASE_PUBLISHABLE_KEY;
const isLocal = Boolean(url) && ['127.0.0.1', 'localhost'].includes(new URL(url).hostname);
const skip = !isLocal || !secret || !publishable
  ? 'needs SUPABASE_URL on localhost, SUPABASE_SECRET_KEY and SUPABASE_PUBLISHABLE_KEY'
  : false;

const bearer = (key) => (key.startsWith('eyJ') ? { Authorization: `Bearer ${key}` } : {});
// The whole run can be pointed at another schema: SUPABASE_SCHEMA=pmtracker.
const profile = schemaHeaders(process.env.SUPABASE_SCHEMA);

async function admin(route) {
  const res = await fetch(`${url}${route}`, { headers: { apikey: secret, ...bearer(secret), ...profile } });
  assert.equal(res.status, 200, `${route}: ${await res.clone().text()}`);
  return res.json();
}

async function signIn(email, password) {
  const res = await fetch(`${url}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: { apikey: publishable, 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password }),
  });
  assert.equal(res.status, 200, `sign in ${email}: ${await res.clone().text()}`);
  return (await res.json()).access_token;
}

async function rpc(token, fn, params = {}) {
  const res = await fetch(`${url}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: publishable, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...profile },
    body: JSON.stringify(params),
  });
  const text = await res.text();
  return { status: res.status, body: text === '' ? null : JSON.parse(text) };
}

function run(args, env = process.env) {
  return spawnSync(process.execPath, [script, ...args], { env, encoding: 'utf8' });
}

// CI sets REQUIRE_LOCAL_SUPABASE, so a wrong variable name cannot turn the
// integration part into a silent skip.
if (skip && process.env.REQUIRE_LOCAL_SUPABASE) {
  test('a local Supabase is required here', () => assert.fail(skip));
}

describe('against a local Supabase', { skip }, () => {
  // A fresh company per test run, so the suite can be repeated on one database.
  const tag = randomBytes(4).toString('hex');
  const company = `Zkušební parta ${tag}`;
  const dir = mkdtempSync(path.join(tmpdir(), 'pmtracker-setup-'));
  const peopleFile = path.join(dir, 'people.csv');
  const jobsFile = path.join(dir, 'jobs.csv');
  const outFile = path.join(dir, 'ucty.csv');
  const domain = `@firma-${tag}.test`;
  const jobName = (name) => `${name} ${tag}`;
  writeFileSync(peopleFile, peopleTemplate.replaceAll('@firma.test', domain));
  const writeJobs = (edit = (s) => s) => writeFileSync(jobsFile, edit(
    jobsTemplate
      .replaceAll('@firma.test', domain)
      .replace('Rekonstrukce bytu Karlín', jobName('Rekonstrukce bytu Karlín'))
      .replace('Oprava fasády Plzeň', jobName('Oprava fasády Plzeň'))
      .replace('Sklad a dílna', jobName('Sklad a dílna')),
  ));
  writeJobs();
  const args = ['--company', company, '--people', peopleFile, '--jobs', jobsFile, '--out', outFile];

  const companyRows = () => admin(`/rest/v1/companies?select=id&name=eq.${encodeURIComponent(company)}`);
  async function counts() {
    const [{ id }] = await companyRows();
    const profiles = await admin(`/rest/v1/profiles?select=id,role,manager_id&company_id=eq.${id}`);
    const jobs = await admin(`/rest/v1/jobs?select=id,name,location,geofence_radius_m&company_id=eq.${id}`);
    const assignments = await admin(`/rest/v1/job_assignments?select=id,jobs!inner(company_id)&jobs.company_id=eq.${id}`);
    return { profiles, jobs, assignments };
  }
  const credentials = () => parseCsv(readFileSync(outFile, 'utf8')).slice(1)
    .map(([fullName, email, password]) => ({ fullName, email, password }));

  test('--dry-run writes nothing', async () => {
    const r = run([...args, '--dry-run']);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /\+ nových účtů: 10 \(nanečisto\)/);
    assert.match(r.stdout, /Nanečisto: nic se nezapsalo\./);
    assert.deepEqual(await companyRows(), []);
  });

  test('one command creates ten people, three jobs and the assignments', async () => {
    const r = run(args);
    assert.equal(r.status, 0, r.stdout + r.stderr);

    const { profiles, jobs, assignments } = await counts();
    assert.equal(profiles.length, 10);
    assert.equal(profiles.filter((p) => p.role === 'admin').length, 1);
    const managers = profiles.filter((p) => p.role === 'manager');
    assert.equal(managers.length, 1);
    const members = profiles.filter((p) => p.role === 'member');
    assert.equal(members.length, 8);
    assert.ok(members.every((m) => m.manager_id === managers[0].id), 'every member is on the manager\'s roster');
    assert.equal(jobs.length, 3);
    assert.ok(jobs.every((j) => j.location !== null), 'every job has a place');
    assert.equal(assignments.length, 14);

    const creds = credentials();
    assert.equal(creds.length, 10);
    assert.equal(statSync(outFile).mode & 0o777, 0o600);
    for (const c of creds) {
      assert.ok(!r.stdout.includes(c.password), 'a password was printed');
    }
  });

  test('a second run changes nothing and creates no accounts', async () => {
    const before = readFileSync(outFile, 'utf8');
    const r = run(args);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /\+ nových účtů: 0, = už existovalo: 10/);
    assert.match(r.stdout, /\+ nových zakázek: 0, = srovnáno podle souboru: 3/);
    assert.equal(readFileSync(outFile, 'utf8'), before);
    const { profiles, jobs, assignments } = await counts();
    assert.deepEqual([profiles.length, jobs.length, assignments.length], [10, 3, 14]);
  });

  test('an edited job is aligned with the file', async () => {
    writeJobs((s) => s.replace(';150;320;', ';175;320;'));
    const r = run(args);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const { jobs } = await counts();
    assert.equal(jobs.find((j) => j.name === jobName('Rekonstrukce bytu Karlín')).geofence_radius_m, 175);
  });

  test('a member tracks time on site, the manager exports it', async () => {
    const creds = credentials();
    const password = (email) => creds.find((c) => c.email === email + domain).password;
    const { jobs } = await counts();
    const karlin = jobs.find((j) => j.name === jobName('Rekonstrukce bytu Karlín'));

    const member = await signIn(`petr.zednik${domain}`, password('petr.zednik'));
    const onSite = await rpc(member, 'start_tracking', { p_job_id: karlin.id, p_lat: 50.0929, p_lon: 14.4476 });
    assert.equal(onSite.status, 200, JSON.stringify(onSite.body));
    const active = await rpc(member, 'get_active_entry');
    assert.equal(active.body[0].within_geofence, true);
    assert.ok([200, 204].includes((await rpc(member, 'stop_tracking', { p_entry_id: onSite.body })).status));

    // Brno is 185 km away.
    const away = await rpc(member, 'start_tracking', { p_job_id: karlin.id, p_lat: 49.1951, p_lon: 16.6068 });
    assert.equal(away.status, 400);
    assert.match(away.body.message, /Outside geofence/);
    const withReason = await rpc(member, 'start_tracking', {
      p_job_id: karlin.id, p_lat: 49.1951, p_lon: 16.6068, p_override_reason: 'Nákup materiálu',
    });
    assert.equal(withReason.status, 200, JSON.stringify(withReason.body));
    assert.ok([200, 204].includes((await rpc(member, 'stop_tracking', { p_entry_id: withReason.body })).status));

    // A job the member is not assigned to.
    const plzen = jobs.find((j) => j.name === jobName('Oprava fasády Plzeň'));
    const notAssigned = await rpc(member, 'start_tracking', { p_job_id: plzen.id, p_lat: 49.7475, p_lon: 13.3776 });
    assert.equal(notAssigned.status, 400);

    const day = (offset) => new Date(Date.now() + offset * 86400000).toISOString().slice(0, 10);
    const period = { p_from: day(-1), p_to: day(1) };
    const manager = await signIn(`karel.partak${domain}`, password('karel.partak'));
    const exported = await rpc(manager, 'get_timesheet_export', period);
    assert.equal(exported.status, 200, JSON.stringify(exported.body));
    assert.deepEqual(
      exported.body.map((e) => [e.member_name, e.job_name, e.within_geofence, e.override_reason]),
      [
        ['Petr Zedník', karlin.name, true, null],
        ['Petr Zedník', karlin.name, false, 'Nákup materiálu'],
      ],
    );

    const other = await signIn(`eva.malirova${domain}`, password('eva.malirova'));
    assert.deepEqual((await rpc(other, 'get_timesheet_export', period)).body, []);
  });

  test('--reset-password replaces a forgotten password', async () => {
    const email = `petr.zednik${domain}`;
    const old = credentials().find((c) => c.email === email).password;
    const file = path.join(dir, 'heslo.csv');

    const r = run(['--reset-password', email, '--out', file]);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const [[, , fresh]] = parseCsv(readFileSync(file, 'utf8')).slice(1);
    assert.notEqual(fresh, old);
    assert.ok(!r.stdout.includes(fresh), 'the password was printed');
    assert.equal(statSync(file).mode & 0o777, 0o600);

    await signIn(email, fresh);
    const stale = await fetch(`${url}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: { apikey: publishable, 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password: old }),
    });
    assert.equal(stale.status, 400);

    const unknown = run(['--reset-password', `nikdo${domain}`, '--out', file]);
    assert.equal(unknown.status, 1);
    assert.match(unknown.stderr, /neexistuje/);
  });

  test('a broken file stops the run before the first write', async () => {
    const broken = path.join(dir, 'broken.csv');
    writeFileSync(broken, `full_name;email;role;manager_email;jobs\nNový Člověk;novy${domain};member;;NENI\n`);
    const r = run(['--company', company, '--people', broken, '--jobs', jobsFile]);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /zakázka „NENI“ není v souboru zakázek/);
    assert.equal((await counts()).profiles.length, 10);
  });

  test('without the secret key nothing runs', () => {
    const { SUPABASE_SECRET_KEY: _, ...env } = process.env;
    const r = run(args, env);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /Chybí SUPABASE_URL nebo SUPABASE_SECRET_KEY/);
  });
});
