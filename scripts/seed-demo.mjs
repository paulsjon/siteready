// Builds the invented demo world of supabase/seed.sql in a Supabase project, through the
// normal API. How to run it, and what to do if it fails halfway: README.md, "Demo data in a
// hosted project". Keep the data in step with seed.sql: scripts/demo-snapshot.sql compares.
//
// The secret key does two things only: it creates the users, and it makes the first CRC lead,
// because only an existing CRC lead can approve anyone. Everything else is done by the demo
// users themselves with their own token, so RLS, triggers and signatures work as in real use.
import { randomBytes } from 'node:crypto';
import { createInterface } from 'node:readline/promises';

const DOMAIN = 'demo.northbridge.invalid';
const RECORD_TYPES = 18;
const NOBODY = '00000000-0000-0000-0000-000000000000';

export const demoUsers = [
  ['crc-lead', 'Mara Lindqvist'],
  ['crc', 'Tobias Renner'],
  ['pi', 'Dr Helena Voss'],
  ['nurse', 'Ines Calder'],
  ['pharmacist', 'Rupert Haldane'],
  ['site-monitor', 'Lena Ostrowski'],
  ['site-qm', 'Felix Amberg'],
  ['sponsor-cra', 'Priya Talwar'],
  ['crc-b', 'Odile Marchetti'],
  ['pending', 'Sam Okafor'],
].map(([handle, name]) => ({ handle, name, email: `${handle}@${DOMAIN}` }));

const expectedBoard = {
  readiness_pct: 86.7,
  gap_count: 4,
  critical_gap: true,
  // record type, owner, state: everything on the NB-601 board that is not "ok".
  items: [
    'cv pi unsigned',
    'ethics_approval - missing',
    'gcp_training pharmacist expiring',
    'ip_excursion - open',
    'protocol_training nurse outdated',
  ],
};

// ---------------------------------------------------------------------------
// Settings and guards. Messages never contain the key or a refused address.
// ---------------------------------------------------------------------------

const isLocal = (url) => ['127.0.0.1', 'localhost'].includes(new URL(url).hostname);

export function readSettings(env) {
  const key = env.SUPABASE_SECRET_KEY;
  if (!env.SUPABASE_URL) throw new Error('SUPABASE_URL is missing.');
  if (!key) throw new Error('SUPABASE_SECRET_KEY is missing.');
  if (!key.startsWith('sb_secret_')) {
    throw new Error('SUPABASE_SECRET_KEY is not a secret key. It must start with sb_secret_.');
  }
  if (!URL.canParse(env.SUPABASE_URL)) throw new Error('SUPABASE_URL is not a valid address.');
  const { protocol, origin } = new URL(env.SUPABASE_URL);
  if (protocol !== 'https:' && !(protocol === 'http:' && isLocal(origin))) {
    throw new Error('SUPABASE_URL must start with https://. Plain http is for the local stack only.');
  }
  return { url: origin, key };
}

export function checkDemoEmails(emails) {
  if (!emails.every((email) => email.endsWith('.invalid'))) {
    throw new Error('Every demo address must end in .invalid.');
  }
}

// ---------------------------------------------------------------------------
// Requests. `token` is the signed-in user's; without it the request runs with the secret key.
// ---------------------------------------------------------------------------

function connect({ url, key }, fetch) {
  const clean = (text) => String(text).replaceAll(key, '[secret key]');

  return async function request(step, method, path, { token, body, returnRows = false } = {}) {
    const headers = { apikey: key };
    if (token) headers.Authorization = `Bearer ${token}`;
    if (body) headers['Content-Type'] = 'application/json';
    if (returnRows) headers.Prefer = 'return=representation';

    let status;
    let text;
    try {
      // No redirects: the key must not travel to another address.
      const response = await fetch(url + path, { method, headers, body: body && JSON.stringify(body), redirect: 'error' });
      status = response.status;
      text = await response.text();
    } catch (error) {
      // Without `cause`: Node would print it, unchecked.
      throw new Error(`${step}: no answer from the project (${clean(error.message)})`);
    }

    let data = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch {
      throw new Error(`${step}: unexpected answer (HTTP ${status})`);
    }
    if (status < 200 || status > 299) {
      const reason = data?.message ?? data?.msg ?? data?.error_description ?? 'no reason given';
      const code = data?.code ?? data?.error_code;
      throw new Error(clean(`${step}: refused (HTTP ${status}${code ? `, ${code}` : ''}): ${reason}`));
    }
    return data;
  };
}

// ---------------------------------------------------------------------------
// Before the first write
// ---------------------------------------------------------------------------

async function checkTarget(request) {
  const accounts = [];
  // Until a page is empty: the server may serve smaller pages than asked for.
  for (let page = 1; ; page += 1) {
    const { users } = await request('Look for existing accounts', 'GET', `/auth/v1/admin/users?page=${page}&per_page=500`);
    if (!users?.length) break;
    accounts.push(...users);
  }
  if (!accounts.every((user) => user.email?.endsWith('.invalid'))) {
    throw new Error('Stopped, nothing was changed: the project has an account whose address does not end in .invalid.');
  }
  const demoEmails = new Set(demoUsers.map((user) => user.email));
  if (accounts.some((user) => demoEmails.has(user.email))) {
    throw new Error('Stopped, nothing was changed: demo users already exist in this project.');
  }

  const studies = await request('Look for existing studies', 'GET', '/rest/v1/studies?select=code&code=in.(NB-601,NB-602)');
  if (studies.length) throw new Error('Stopped, nothing was changed: NB-601 or NB-602 already exists.');

  const types = await request('Look for the record types', 'GET', '/rest/v1/record_types?select=code');
  if (types.length !== RECORD_TYPES) {
    throw new Error(`Stopped, nothing was changed: expected ${RECORD_TYPES} record types. Are all migrations applied?`);
  }

  // Matches no row: only tests that the key may make the first CRC lead later on.
  await request('Test the right to change profiles', 'PATCH', `/rest/v1/profiles?id=eq.${NOBODY}`, { body: { status: 'pending' } });
}

async function askForHost(host) {
  const terminal = createInterface({ input: process.stdin, output: process.stdout });
  try {
    return await terminal.question(`This writes demo data to ${host}. Type the host name to go on: `);
  } finally {
    terminal.close();
  }
}

// ---------------------------------------------------------------------------
// Users
// ---------------------------------------------------------------------------

async function createUsers(request, print) {
  const created = [];
  try {
    for (const user of demoUsers) {
      const password = randomBytes(24).toString('base64url');
      const { id } = await request(`Create ${user.handle}`, 'POST', '/auth/v1/admin/users', {
        body: { email: user.email, password, email_confirm: true, user_metadata: { display_name: user.name } },
      });
      created.push({ ...user, id, password });
    }
  } finally {
    // Also if a later user fails: the passwords are shown here and nowhere else.
    if (created.length) {
      const width = Math.max(...created.map((user) => user.email.length));
      print(`\n${'Email'.padEnd(width)}  Password (shown once)`);
      for (const user of created) print(`${user.email.padEnd(width)}  ${user.password}`);
      print('');
    }
  }
  return created;
}

// ---------------------------------------------------------------------------
// The demo world
// ---------------------------------------------------------------------------

async function build(request, users, print) {
  const people = Object.fromEntries(users.map((user) => [user.handle, user]));
  const idOf = (handle) => people[handle].id;
  const handleOf = new Map(users.map((user) => [user.id, user.handle]));

  for (const user of users) {
    const session = await request(`Sign in ${user.handle}`, 'POST', '/auth/v1/token?grant_type=password', {
      body: { email: user.email, password: user.password },
    });
    user.token = session.access_token;
  }

  // Requests as one of the users.
  const as = (handle) => {
    const { token } = people[handle];
    return {
      read: (path) => request(`${handle} reads`, 'GET', `/rest/v1/${path}`, { token }),
      insert: (table, body) => request(`${handle} adds to ${table}`, 'POST', `/rest/v1/${table}`, { token, body }),
      insertAndGetId: async (table, body) => {
        const step = `${handle} adds to ${table}`;
        const [row] = await request(step, 'POST', `/rest/v1/${table}?select=id`, { token, body, returnRows: true });
        return row.id;
      },
      update: (table, id, body) => updateOne(`${handle} changes ${table}`, table, id, body, token),
    };
  };

  // RLS turns a forbidden update into "0 rows", so the changed row is asked for.
  async function updateOne(step, table, id, body, token) {
    const rows = await request(step, 'PATCH', `/rest/v1/${table}?id=eq.${id}&select=id`, { token, body, returnRows: true });
    if (rows.length !== 1) throw new Error(`${step}: ${rows.length} rows changed instead of 1`);
  }

  // Proof that the user's token counts and not the secret key, which would read all types.
  if ((await as('pending').read('record_types?select=code')).length !== 0) {
    throw new Error('A pending user can read data: requests do not run with the rights of the user.');
  }

  // The one step the normal API cannot do: only a CRC lead can make a CRC lead.
  await updateOne('Make the first CRC lead', 'profiles', idOf('crc-lead'), { status: 'active', is_crc_lead: true });

  const lead = as('crc-lead');
  const crc = as('crc');
  for (const { handle, id } of users) {
    if (!['crc-lead', 'pending'].includes(handle)) await lead.update('profiles', id, { status: 'active' });
  }
  print('Users approved.');

  const study = await lead.insertAndGetId('studies', {
    code: 'NB-601', title: 'Northbridge CRU: heart-failure device pilot (fictional)',
  });
  const studyB = await lead.insertAndGetId('studies', {
    code: 'NB-602', title: 'Northbridge CRU: asthma inhaler dosing study (fictional)',
  });
  await lead.insert('memberships', { study_id: study, user_id: idOf('crc'), role: 'crc' });
  await lead.insert('memberships', { study_id: studyB, user_id: idOf('crc-b'), role: 'crc' });
  await crc.update('studies', study, { status: 'start_up' });
  await crc.update('studies', study, { status: 'active' });
  await as('crc-b').update('studies', studyB, { status: 'start_up' });
  for (const [handle, role] of [
    ['pi', 'pi'],
    ['nurse', 'study_staff'],
    ['pharmacist', 'pharmacist'],
    ['site-monitor', 'site_monitor'],
    ['site-qm', 'site_qm'],
    ['sponsor-cra', 'sponsor_cra'],
  ]) {
    await crc.insert('memberships', { study_id: study, user_id: idOf(handle), role });
  }
  print('Studies and members added.');

  // Days from today, in UTC like `current_date` in the database.
  const now = Date.now();
  const day = (offset) => new Date(now + offset * 86_400_000).toISOString().slice(0, 10);
  const records = {};
  const addRecord = async (user, type, label, effective, place, more = {}) => {
    records[label] = await user.insertAndGetId('records', {
      study_id: study,
      record_type: type,
      version_label: `demo-${label}`,
      effective_on: day(effective),
      storage_location: `${place} (fictional)`,
      ...more,
    });
  };

  await addRecord(crc, 'protocol', 'v2', -200, 'ISF binder 1, tab 2');
  await addRecord(crc, 'protocol', 'v3', -14, 'ISF binder 1, tab 2', { supersedes_id: records.v2 });
  await addRecord(crc, 'confidentiality_agreement', 'nda', -300, 'ISF binder 1, tab 1');
  await addRecord(crc, 'feasibility', 'feasibility', -290, 'ISF binder 1, tab 1');
  await addRecord(crc, 'contract', 'contract', -220, 'ISF binder 1, tab 5');
  await addRecord(crc, 'source_template', 'source', -180, 'ISF binder 1, tab 6');

  const pharmacist = as('pharmacist');
  await addRecord(pharmacist, 'ip_handling_instructions', 'ip-handling', -170, 'Pharmacy file, tab 1');
  await addRecord(pharmacist, 'ip_shipment_receipt', 'shipment-1', -150, 'Pharmacy file, tab 2');
  await addRecord(pharmacist, 'ip_accountability_log', 'accountability', -150, 'Pharmacy file, tab 3');
  await addRecord(pharmacist, 'ip_storage_log', 'storage', -150, 'Pharmacy file, tab 4');
  await addRecord(pharmacist, 'ip_excursion', 'excursion-1', -3, 'Pharmacy file, tab 5', { state: 'open' });

  const owners = ['crc', 'pi', 'nurse', 'pharmacist', 'site-monitor'];
  for (const handle of owners) {
    const owner_id = idOf(handle);
    await addRecord(crc, 'cv', `${handle}-cv`, -160, 'ISF binder 2, tab 1', { owner_id });
    await addRecord(crc, 'gcp_training', `${handle}-gcp`, -160, 'ISF binder 2, tab 3', {
      owner_id,
      expires_on: day(handle === 'pharmacist' ? 20 : 500),
    });
    await addRecord(crc, 'protocol_training', `${handle}-training`, -10, 'ISF binder 2, tab 5', {
      owner_id,
      protocol_record_id: handle === 'nurse' ? records.v2 : records.v3,
    });
    await addRecord(crc, 'delegation_entry', `${handle}-delegation`, -150, 'ISF binder 2, tab 7', { owner_id });
  }
  print('Records added.');

  const sign = (handle, label, kind) => as(handle).insert('signoffs', { record_id: records[label], kind });
  for (const handle of owners) {
    // The PI's CV stays unsigned: one of the gaps on the board.
    if (handle !== 'pi') await sign(handle, `${handle}-cv`, 'owner');
    await sign(handle, `${handle}-gcp`, 'owner');
    await sign(handle, `${handle}-training`, 'owner');
    await sign('crc', `${handle}-delegation`, 'delegation_creator');
    await sign(handle, `${handle}-delegation`, 'delegation_member');
    await sign('pi', `${handle}-delegation`, 'delegation_approver');
  }

  const check = (handle, label, note) => as(handle).insert('internal_checks', { record_id: records[label], note });
  await check('site-monitor', 'v3', 'Version and date match the binder (fictional)');
  await check('site-monitor', 'nurse-cv', null);
  await check('site-qm', 'site-monitor-cv', 'Complete (fictional)');
  print('Sign-offs and internal checks added.');

  await checkBoard(lead, study, handleOf, print);
}

async function checkBoard(lead, study, handleOf, print) {
  const [summary] = await lead.read(`readiness_summary?study_id=eq.${study}`);
  const items = await lead.read(`readiness_items?study_id=eq.${study}&state=neq.ok&select=record_type,owner_id,state`);
  const actual = {
    readiness_pct: Number(summary?.readiness_pct),
    gap_count: summary?.gap_count,
    critical_gap: summary?.critical_gap,
    items: items.map((i) => `${i.record_type} ${handleOf.get(i.owner_id) ?? '-'} ${i.state}`).sort(),
  };
  if (JSON.stringify(actual) !== JSON.stringify(expectedBoard)) {
    throw new Error(`The NB-601 board is not as expected: ${JSON.stringify(actual)}`);
  }
  print(`NB-601 board as expected: ${actual.readiness_pct} %, ${actual.gap_count} gaps, critical-gap flag on.`);
  for (const item of actual.items) print(`  ${item}`);
}

// ---------------------------------------------------------------------------

export async function run({ env, fetch, print, confirm = askForHost }) {
  const settings = readSettings(env);
  checkDemoEmails(demoUsers.map((user) => user.email));
  const request = connect(settings, fetch);
  const { host } = new URL(settings.url);

  await checkTarget(request);
  if (!isLocal(settings.url) && (await confirm(host)).trim() !== host) {
    throw new Error('Stopped, nothing was changed: the host name does not match.');
  }

  print(`Creating demo users in ${host}.`);
  try {
    await build(request, await createUsers(request, print), print);
  } catch (error) {
    throw new Error(`${error.message}\nThe demo data is incomplete. See "If the run fails halfway" in README.md.`);
  }
  print('Done.');
}

// Only when started directly, not when the tests import it.
if (import.meta.main) {
  try {
    await run({ env: process.env, fetch: globalThis.fetch, print: console.log });
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
