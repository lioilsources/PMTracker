#!/usr/bin/env node
// Sets up a company from two CSV files: people (account, role, manager,
// job assignments) and jobs (place, geofence). Safe to run again: what exists
// is kept or aligned with the files, nothing is ever deleted.
//
// Usage:
//   node --env-file=.env scripts/setup-company.mjs --company "Firma s.r.o." \
//        --people lide.csv --jobs zakazky.csv [--dry-run] [--out run/ucty.csv]
//   node --env-file=.env scripts/setup-company.mjs --reset-password <email>
//   node --env-file=.env scripts/setup-company.mjs --test-users
//
// Templates: scripts/templates/people.csv, scripts/templates/jobs.csv.
// SUPABASE_URL and SUPABASE_SECRET_KEY are read from the environment (.env)
// only, never from the command line. The secret key bypasses RLS.
// Passwords are never printed; they go to a file in run/ (gitignored).
// --reset-password is the way out of a forgotten password while the app has
// no reset screen and the project sends no e-mail.

import { randomInt } from 'node:crypto';
import { access, chmod, mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

export const ROLES = ['admin', 'manager', 'member'];

const PEOPLE_COLUMNS = ['full_name', 'email', 'role', 'manager_email', 'jobs'];
const PEOPLE_REQUIRED = ['full_name', 'email'];
const JOB_COLUMNS = [
  'code', 'name', 'manager_email', 'address', 'lat', 'lon',
  'geofence_radius_m', 'estimated_hours', 'description',
];
const JOB_REQUIRED = ['code', 'name', 'manager_email'];
const DEFAULT_RADIUS_M = 200;

// Accounts for supabase/seed.sql. The passwords are public: test data only.
const TEST_USERS = [
  { email: 'admin@pmtracker.test', password: 'Admin123!' },
  { email: 'manager.a@pmtracker.test', password: 'Manager123!' },
  { email: 'manager.b@pmtracker.test', password: 'Manager123!' },
  { email: 'member.a1@pmtracker.test', password: 'Member123!' },
  { email: 'member.a2@pmtracker.test', password: 'Member123!' },
  { email: 'member.b1@pmtracker.test', password: 'Member123!' },
];

// ---------- CSV ----------

/** Parses CSV text into rows of cells. Quotes, doubled quotes, CRLF, BOM. */
export function parseCsv(text, delimiter) {
  const src = text.replace(/^\uFEFF/, '');
  const sep = delimiter ?? (src.split(/\r?\n/, 1)[0].includes(';') ? ';' : ',');
  const rows = [];
  let row = [];
  let cell = '';
  let quoted = false;
  for (let i = 0; i < src.length; i++) {
    const ch = src[i];
    if (quoted) {
      if (ch === '"' && src[i + 1] === '"') { cell += '"'; i++; }
      else if (ch === '"') quoted = false;
      else cell += ch;
    } else if (ch === '"' && cell === '') quoted = true;
    else if (ch === sep) { row.push(cell); cell = ''; }
    else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && src[i + 1] === '\n') i++;
      row.push(cell); cell = '';
      rows.push(row); row = [];
    } else cell += ch;
  }
  if (cell !== '' || row.length > 0) { row.push(cell); rows.push(row); }
  return rows.filter((r) => r.some((c) => c.trim() !== ''));
}

/** First row is the header; returns objects with trimmed values and a line number. */
export function csvToRecords(text, known, required, label) {
  const rows = parseCsv(text);
  const errors = [];
  if (rows.length === 0) return { records: [], errors: [`${label}: soubor je prázdný`] };
  const header = rows[0].map((h) => h.trim().toLowerCase());
  for (const col of required) {
    if (!header.includes(col)) errors.push(`${label}: chybí sloupec „${col}“`);
  }
  for (const col of header) {
    if (!known.includes(col)) errors.push(`${label}: neznámý sloupec „${col}“`);
  }
  const records = rows.slice(1).map((cells, i) => {
    const rec = { line: i + 2 };
    for (const col of known) rec[col] = '';
    header.forEach((col, c) => { rec[col] = (cells[c] ?? '').trim(); });
    return rec;
  });
  return { records, errors };
}

// ---------- validation ----------

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function parseNumber(value) {
  if (value === '') return null;
  const n = Number(value.replace(',', '.'));
  return Number.isFinite(n) ? n : NaN;
}

/**
 * Checks both files together and returns the normalised plan.
 * Nothing is sent anywhere; errors stop the run before the first write.
 */
export function buildPlan(peopleText, jobsText) {
  const p = csvToRecords(peopleText, PEOPLE_COLUMNS, PEOPLE_REQUIRED, 'lidé');
  const j = csvToRecords(jobsText, JOB_COLUMNS, JOB_REQUIRED, 'zakázky');
  const errors = [...p.errors, ...j.errors];
  const warnings = [];
  if (errors.length > 0) return { people: [], jobs: [], errors, warnings };

  const people = [];
  const byEmail = new Map();
  for (const r of p.records) {
    const at = `lidé, řádek ${r.line}`;
    const email = r.email.toLowerCase();
    const role = r.role === '' ? 'member' : r.role.toLowerCase();
    if (r.full_name === '') errors.push(`${at}: chybí full_name`);
    if (!EMAIL_RE.test(email)) errors.push(`${at}: „${r.email}“ není e-mail`);
    if (!ROLES.includes(role)) errors.push(`${at}: role „${r.role}“ není admin, manager ani member`);
    if (byEmail.has(email)) errors.push(`${at}: e-mail ${email} je v souboru dvakrát`);
    const person = {
      line: r.line,
      fullName: r.full_name,
      email,
      role,
      managerEmail: r.manager_email.toLowerCase(),
      jobCodes: r.jobs === '' ? [] : r.jobs.split('|').map((c) => c.trim()).filter(Boolean),
    };
    people.push(person);
    if (!byEmail.has(email)) byEmail.set(email, person);
  }

  const jobs = [];
  const byCode = new Map();
  const jobNames = new Set();
  for (const r of j.records) {
    const at = `zakázky, řádek ${r.line}`;
    const lat = parseNumber(r.lat);
    const lon = parseNumber(r.lon);
    const radius = r.geofence_radius_m === '' ? DEFAULT_RADIUS_M : parseNumber(r.geofence_radius_m);
    const hours = parseNumber(r.estimated_hours);
    if (r.code === '') errors.push(`${at}: chybí code`);
    if (r.name === '') errors.push(`${at}: chybí name`);
    if (byCode.has(r.code)) errors.push(`${at}: code „${r.code}“ je v souboru dvakrát`);
    if (jobNames.has(r.name)) errors.push(`${at}: name „${r.name}“ je v souboru dvakrát`);
    if ((lat === null) !== (lon === null)) errors.push(`${at}: lat a lon musí být vyplněné obě, nebo žádná`);
    if (Number.isNaN(lat) || (lat !== null && Math.abs(lat) > 90)) errors.push(`${at}: lat „${r.lat}“ není šířka`);
    if (Number.isNaN(lon) || (lon !== null && Math.abs(lon) > 180)) errors.push(`${at}: lon „${r.lon}“ není délka`);
    if (!Number.isInteger(radius) || radius <= 0) errors.push(`${at}: geofence_radius_m „${r.geofence_radius_m}“ není kladné celé číslo`);
    if (Number.isNaN(hours) || (hours !== null && hours < 0)) errors.push(`${at}: estimated_hours „${r.estimated_hours}“ není číslo`);
    const manager = byEmail.get(r.manager_email.toLowerCase());
    if (!manager) errors.push(`${at}: vedoucí ${r.manager_email} není v souboru lidí`);
    else if (manager.role === 'member') errors.push(`${at}: vedoucí ${manager.email} má roli member, zakázku smí vlastnit manager nebo admin`);
    if (lat === null && lon === null) {
      warnings.push(`${at}: zakázka „${r.name}“ nemá místo, server u ní polohu neověří (každý start bude „na místě“)`);
    }
    const job = {
      line: r.line,
      code: r.code,
      name: r.name,
      managerEmail: r.manager_email.toLowerCase(),
      address: r.address || null,
      description: r.description || null,
      lat,
      lon,
      radius,
      estimatedHours: hours,
    };
    jobs.push(job);
    byCode.set(r.code, job);
    jobNames.add(r.name);
  }

  for (const person of people) {
    const at = `lidé, řádek ${person.line}`;
    if (person.managerEmail !== '') {
      const manager = byEmail.get(person.managerEmail);
      if (!manager) errors.push(`${at}: vedoucí ${person.managerEmail} není v souboru lidí`);
      else if (manager.role === 'member') errors.push(`${at}: vedoucí ${manager.email} má roli member`);
      else if (manager.email === person.email) errors.push(`${at}: člověk nemůže být vedoucím sám sobě`);
    }
    for (const code of person.jobCodes) {
      if (!byCode.has(code)) errors.push(`${at}: zakázka „${code}“ není v souboru zakázek`);
    }
    if (new Set(person.jobCodes).size !== person.jobCodes.length) {
      errors.push(`${at}: zakázka je ve sloupci jobs dvakrát`);
    }
  }
  if (!people.some((x) => x.role === 'admin')) {
    warnings.push('lidé: nikdo nemá roli admin, uživatele pak v appce nikdo nespraví');
  }
  return { people, jobs, errors, warnings };
}

// ---------- passwords ----------

// No look-alikes (0/O, 1/l/I), so a password can be read out over the phone.
const PASSWORD_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789';

export function generatePassword() {
  const group = () => Array.from({ length: 4 }, () => PASSWORD_ALPHABET[randomInt(PASSWORD_ALPHABET.length)]).join('');
  return `${group()}-${group()}-${group()}`;
}

// ---------- Supabase REST ----------

// PostgREST serves the first exposed schema unless these headers name another.
export const schemaHeaders = (schema) =>
  (schema && schema !== 'public' ? { 'Accept-Profile': schema, 'Content-Profile': schema } : {});

function createApi(url, key, schema) {
  // sb_secret_… is not a JWT and belongs in apikey only; the legacy
  // service_role JWT has to be sent as a Bearer token as well.
  const headers = {
    apikey: key,
    ...(key.startsWith('eyJ') ? { Authorization: `Bearer ${key}` } : {}),
    ...schemaHeaders(schema),
    'Content-Type': 'application/json',
  };
  async function call(method, route, { body, prefer } = {}) {
    const res = await fetch(`${url}${route}`, {
      method,
      headers: { ...headers, ...(prefer ? { Prefer: prefer } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    if (!res.ok) throw new Error(`${method} ${route.split('?')[0]} selhalo: ${res.status} ${text}`);
    return text === '' ? null : JSON.parse(text);
  }
  return {
    get: (route) => call('GET', route),
    post: (route, body, prefer) => call('POST', route, { body, prefer }),
    patch: (route, body) => call('PATCH', route, { body, prefer: 'return=minimal' }),
    async listUsers() {
      const users = new Map();
      for (let page = 1; ; page++) {
        const body = await call('GET', `/auth/v1/admin/users?page=${page}&per_page=200`);
        const batch = body?.users ?? [];
        for (const u of batch) users.set((u.email ?? '').toLowerCase(), u.id);
        if (batch.length < 200) return users;
      }
    },
    async createUser(email, password, fullName) {
      const body = await call('POST', '/auth/v1/admin/users', {
        body: {
          email,
          password,
          email_confirm: true,
          ...(fullName ? { user_metadata: { full_name: fullName } } : {}),
        },
      });
      return body.id;
    },
    setPassword: (id, password) => call('PUT', `/auth/v1/admin/users/${id}`, { body: { password } }),
  };
}

const chunks = (list, size) =>
  Array.from({ length: Math.ceil(list.length / size) }, (_, i) => list.slice(i * size, (i + 1) * size));
const ewkt = (job) => (job.lat === null ? null : `SRID=4326;POINT(${job.lon} ${job.lat})`);

// ---------- run ----------

function parseArgs(argv) {
  const args = { dryRun: false, testUsers: false };
  const takesValue = {
    '--company': 'company', '--people': 'people', '--jobs': 'jobs', '--out': 'out',
    '--reset-password': 'resetPassword',
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--dry-run') args.dryRun = true;
    else if (a === '--test-users') args.testUsers = true;
    else if (a === '--help' || a === '-h') args.help = true;
    else if (takesValue[a]) {
      if (argv[i + 1] === undefined) throw new Error(`Za ${a} chybí hodnota`);
      args[takesValue[a]] = argv[++i];
    } else throw new Error(`Neznámý argument: ${a}`);
  }
  return args;
}

const USAGE = `Použití:
  node --env-file=.env scripts/setup-company.mjs --company "Firma s.r.o." \\
       --people lide.csv --jobs zakazky.csv [--dry-run] [--out run/ucty.csv]
  node --env-file=.env scripts/setup-company.mjs --reset-password clovek@firma.test
  node --env-file=.env scripts/setup-company.mjs --test-users

Šablony CSV: scripts/templates/people.csv, scripts/templates/jobs.csv`;

async function createTestUsers(api, log) {
  const existing = await api.listUsers();
  let created = 0;
  for (const u of TEST_USERS) {
    if (existing.has(u.email)) {
      log(`= ${u.email.padEnd(28)} už existuje  ${existing.get(u.email)}`);
      continue;
    }
    const id = await api.createUser(u.email, u.password);
    log(`+ ${u.email.padEnd(28)} vytvořen     ${id}`);
    created++;
  }
  log(`\nHotovo — ${created} nových, ${TEST_USERS.length - created} už existovalo.`);
  log('Další krok: spusť supabase/seed.sql (dohledá si UUID podle e-mailu).');
}

function slug(name) {
  return name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'firma';
}

const stamp = () => new Date().toISOString().replace(/[-:]/g, '').slice(0, 15);
const runDir = () => path.resolve(import.meta.dirname, '..', 'run');

// Never overwrites: an older file may hold passwords nobody has handed over yet.
async function writeCredentials(wanted, rows) {
  let file = wanted;
  if (await access(file).then(() => true, () => false)) {
    const ext = path.extname(wanted);
    file = `${wanted.slice(0, wanted.length - ext.length)}-${stamp()}${ext}`;
  }
  await mkdir(path.dirname(file), { recursive: true });
  const cell = (v) => (/[;"\r\n]/.test(v) ? `"${v.replaceAll('"', '""')}"` : v);
  const lines = ['full_name;email;password', ...rows.map((r) => [r.fullName, r.email, r.password].map(cell).join(';'))];
  await writeFile(file, `\uFEFF${lines.join('\r\n')}\r\n`, { mode: 0o600 });
  await chmod(file, 0o600);
  return file;
}

async function resetPassword(api, email, out, log) {
  const id = (await api.listUsers()).get(email.trim().toLowerCase());
  if (!id) throw new Error(`Účet ${email} neexistuje`);
  const password = generatePassword();
  await api.setPassword(id, password);
  const file = await writeCredentials(
    out ? path.resolve(out) : path.join(runDir(), `heslo-${stamp()}.csv`),
    [{ fullName: '', email: email.trim().toLowerCase(), password }],
  );
  log(`Nové heslo je v souboru: ${file}`);
  log('Předej ho a soubor smaž. Staré heslo už neplatí.');
}

export async function main(argv, env = process.env, log = console.log) {
  const args = parseArgs(argv);
  if (args.help) { log(USAGE); return 0; }

  const url = env.SUPABASE_URL?.replace(/\/+$/, '');
  const key = env.SUPABASE_SECRET_KEY;
  // Set only when the backend lives in its own schema of a shared project.
  const schema = env.SUPABASE_SCHEMA || 'public';
  const haveEnv = Boolean(url && key);

  if (args.testUsers) {
    if (!haveEnv) throw new Error('Chybí SUPABASE_URL nebo SUPABASE_SECRET_KEY');
    await createTestUsers(createApi(url, key, schema), log);
    return 0;
  }
  if (args.resetPassword) {
    if (!haveEnv) throw new Error('Chybí SUPABASE_URL nebo SUPABASE_SECRET_KEY');
    await resetPassword(createApi(url, key, schema), args.resetPassword, args.out, log);
    return 0;
  }

  if (!args.company || !args.people || !args.jobs) {
    log(USAGE);
    return 1;
  }
  if (!haveEnv && !args.dryRun) throw new Error('Chybí SUPABASE_URL nebo SUPABASE_SECRET_KEY');

  const plan = buildPlan(await readFile(args.people, 'utf8'), await readFile(args.jobs, 'utf8'));
  for (const w of plan.warnings) log(`! ${w}`);
  if (plan.errors.length > 0) {
    for (const e of plan.errors) log(`✗ ${e}`);
    log(`\nSoubory mají ${plan.errors.length} chyb, nic se nezapsalo.`);
    return 1;
  }
  const assignments = plan.people.reduce((n, p) => n + p.jobCodes.length, 0);
  log(`Firma „${args.company}“ — lidí: ${plan.people.length}, zakázek: ${plan.jobs.length}, přiřazení: ${assignments}.`);

  if (!haveEnv) {
    log('Soubory jsou v pořádku. Bez SUPABASE_URL a SUPABASE_SECRET_KEY se stav v databázi neporovnal.');
    return 0;
  }
  const api = createApi(url, key, schema);
  const dry = args.dryRun;
  const note = dry ? ' (nanečisto)' : '';

  // What is already there.
  const companies = await api.get(`/rest/v1/companies?select=id&name=eq.${encodeURIComponent(args.company)}`);
  if (companies.length > 1) throw new Error(`Firem s názvem „${args.company}“ je víc, nevím, kterou myslíš`);
  let companyId = companies[0]?.id ?? null;
  const users = await api.listUsers();
  const knownIds = plan.people.map((p) => users.get(p.email)).filter(Boolean);
  const profiles = [];
  for (const ids of chunks(knownIds, 50)) {
    profiles.push(...await api.get(`/rest/v1/profiles?select=id,company_id&id=in.(${ids.join(',')})`));
  }
  const foreign = profiles.filter((p) => p.company_id !== companyId);
  if (foreign.length > 0) {
    const emails = plan.people.filter((p) => foreign.some((f) => f.id === users.get(p.email))).map((p) => p.email);
    throw new Error(`Tyto účty už patří jiné firmě, nepřesouvám je: ${emails.join(', ')}`);
  }
  const existingJobs = companyId === null ? []
    : await api.get(`/rest/v1/jobs?select=id,name&company_id=eq.${companyId}`);
  const jobIdByName = new Map(existingJobs.map((x) => [x.name, x.id]));

  // Company
  if (companyId === null) {
    log(`+ firma${note}`);
    if (!dry) companyId = (await api.post('/rest/v1/companies', { name: args.company }, 'return=representation'))[0].id;
  } else log('= firma už existuje');

  // Accounts. The passwords are written out even when a later account fails:
  // a second run would find those accounts existing and their passwords lost.
  const credentials = [];
  try {
    for (const p of plan.people) {
      if (users.has(p.email)) { p.id = users.get(p.email); continue; }
      if (dry) continue;
      const password = generatePassword();
      p.id = await api.createUser(p.email, password, p.fullName);
      credentials.push({ fullName: p.fullName, email: p.email, password });
    }
  } finally {
    if (credentials.length > 0) {
      const file = await writeCredentials(
        args.out ? path.resolve(args.out) : path.join(runDir(), `${slug(args.company)}-ucty-${stamp()}.csv`),
        credentials,
      );
      log(`Hesla nových účtů (${credentials.length}): ${file}`);
      log('Soubor obsahuje hesla. Předej je lidem a potom ho smaž.');
    }
  }
  const newPeople = plan.people.filter((p) => !users.has(p.email)).length;
  log(`+ nových účtů: ${newPeople}${note}, = už existovalo: ${plan.people.length - newPeople}`);

  // Jobs: how many are new is known without writing anything.
  const newJobs = plan.jobs.filter((x) => !jobIdByName.has(x.name)).length;

  if (!dry) {
    const idByEmail = new Map(plan.people.map((p) => [p.email, p.id]));

    // Profiles first without the roster, then the roster, so a manager row
    // exists before anyone points at it.
    await api.post('/rest/v1/profiles?on_conflict=id', plan.people.map((p) => ({
      id: p.id, company_id: companyId, full_name: p.fullName, role: p.role,
    })), 'resolution=merge-duplicates,return=minimal');
    for (const p of plan.people) {
      await api.patch(`/rest/v1/profiles?id=eq.${p.id}`, {
        manager_id: p.managerEmail === '' ? null : idByEmail.get(p.managerEmail),
      });
    }

    for (const job of plan.jobs) {
      const row = {
        company_id: companyId,
        manager_id: idByEmail.get(job.managerEmail),
        name: job.name,
        description: job.description,
        address: job.address,
        geofence_radius_m: job.radius,
        estimated_hours: job.estimatedHours,
        location: ewkt(job),
      };
      if (jobIdByName.has(job.name)) {
        job.id = jobIdByName.get(job.name);
        await api.patch(`/rest/v1/jobs?id=eq.${job.id}`, row);
      } else {
        job.id = (await api.post('/rest/v1/jobs', row, 'return=representation'))[0].id;
      }
    }

    const jobByCode = new Map(plan.jobs.map((x) => [x.code, x]));
    const rows = plan.people.flatMap((p) => p.jobCodes.map((code) => ({
      job_id: jobByCode.get(code).id,
      member_id: p.id,
      assigned_by: idByEmail.get(jobByCode.get(code).managerEmail),
    })));
    if (rows.length > 0) {
      await api.post('/rest/v1/job_assignments?on_conflict=job_id,member_id', rows,
        'resolution=ignore-duplicates,return=minimal');
    }
  }
  log(`+ nových zakázek: ${newJobs}${note}, = srovnáno podle souboru: ${plan.jobs.length - newJobs}`);
  log(`  přiřazení ze souboru: ${assignments}${note}; co v souboru není, zůstává`);

  log(dry ? '\nNanečisto: nic se nezapsalo.' : '\nHotovo.');
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    process.exitCode = await main(process.argv.slice(2));
  } catch (e) {
    console.error(`✗ ${e.message}`);
    process.exitCode = 1;
  }
}
