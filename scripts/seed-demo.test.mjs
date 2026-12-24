// Guards of the demo data script. No network: every request goes to a fake fetch.
// What the script builds is proven by the dry run against the local stack (README.md).
import assert from 'node:assert/strict';
import { test } from 'node:test';

// Loaded inside each test, so a missing export fails that test and not the whole file.
const load = () => import('./seed-demo.mjs');

const url = 'http://127.0.0.1:54321';
const key = 'sb_secret_' + 'not-a-real-key'; // invented, split so that no scanner takes it for a key
const env = { SUPABASE_URL: url, SUPABASE_SECRET_KEY: key };

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

// An Auth server that already has these accounts, served in pages. Everything else is empty.
function fakeProject(emails) {
  const requests = [];
  const users = emails.map((email, i) => ({ id: `id-${i}`, email }));
  async function fetch(input, init = {}) {
    const address = new URL(input);
    requests.push({ method: init.method ?? 'GET', path: address.pathname });
    if (address.pathname !== '/auth/v1/admin/users') return json([]);
    const page = Number(address.searchParams.get('page') ?? 1);
    const perPage = Number(address.searchParams.get('per_page') ?? 50);
    return json({ users: users.slice((page - 1) * perPage, page * perPage) });
  }
  return { fetch, requests };
}

const assertOnlyReads = (requests) => {
  assert.ok(requests.length > 0, 'the script should have looked at the existing users');
  assert.deepEqual(requests.filter((r) => r.method !== 'GET'), []);
};

test('SEED: refuses to run without SUPABASE_URL or SUPABASE_SECRET_KEY', async () => {
  const { readSettings } = await load();
  assert.throws(() => readSettings({ SUPABASE_SECRET_KEY: key }), /SUPABASE_URL/);
  assert.throws(() => readSettings({ SUPABASE_URL: url }), /SUPABASE_SECRET_KEY/);
  assert.deepEqual(readSettings(env), { url, key });
});

test('SEED: refuses a key that is not a secret key, without repeating it', async () => {
  const { readSettings } = await load();
  const wrong = 'sb_publishable_' + 'not-a-real-key';
  assert.throws(
    () => readSettings({ ...env, SUPABASE_SECRET_KEY: wrong }),
    (error) => /sb_secret_/.test(error.message) && !error.message.includes(wrong),
  );
});

test('SEED: accepts plain http for the local stack only', async () => {
  const { readSettings } = await load();
  assert.throws(() => readSettings({ ...env, SUPABASE_URL: 'http://demo.example.invalid' }), /https/);
  assert.throws(() => readSettings({ ...env, SUPABASE_URL: 'http://127.0.0.1.example.invalid' }), /https/);
  assert.equal(readSettings({ ...env, SUPABASE_URL: 'https://demo.example.invalid' }).url, 'https://demo.example.invalid');
});

test('SEED: creates ten users, all with .invalid addresses, and refuses any other address', async () => {
  const { checkDemoEmails, demoUsers } = await load();
  const emails = demoUsers.map((user) => user.email);
  assert.equal(new Set(emails).size, 10);
  assert.doesNotThrow(() => checkDemoEmails(emails));
  assert.throws(() => checkDemoEmails([...emails, 'someone@northbridge.example']), /\.invalid/);
  assert.throws(() => checkDemoEmails(['someone@demo.invalid.example']), /\.invalid/);
});

test('SEED: refuses if a demo user exists, and changes nothing', async () => {
  const { run } = await load();
  const project = fakeProject(['nurse@demo.northbridge.invalid']);
  await assert.rejects(run({ env, fetch: project.fetch, print: () => {} }), /already exist/);
  assertOnlyReads(project.requests);
});

test('SEED: finds an existing demo user beyond the first page of accounts', async () => {
  const { run } = await load();
  const others = Array.from({ length: 1000 }, (_, i) => `user-${i}@other.invalid`);
  const project = fakeProject([...others, 'nurse@demo.northbridge.invalid']);
  await assert.rejects(run({ env, fetch: project.fetch, print: () => {} }), /already exist/);
  assertOnlyReads(project.requests);
});

test('SEED: refuses if any account outside .invalid exists, and changes nothing', async () => {
  const { run } = await load();
  const project = fakeProject(['someone@northbridge.example']);
  await assert.rejects(run({ env, fetch: project.fetch, print: () => {} }), /not end in \.invalid/);
  assertOnlyReads(project.requests);
});

test('SEED: the secret key never appears in an error or in the output', async () => {
  const { run } = await load();
  const failures = [
    async () => json({ message: `refused for ${key}` }, 500),
    async () => { throw new Error(`could not connect with ${key}`); },
  ];
  for (const fetch of failures) {
    const printed = [];
    await assert.rejects(run({ env, fetch, print: (line) => printed.push(String(line)) }), (error) => {
      // `cause` and `stack` are printed too when Node reports an uncaught error.
      const shown = [error.message, error.stack, error.cause?.message, error.cause?.stack, ...printed].join('\n');
      assert.ok(!shown.includes(key), 'the key was shown');
      return true;
    });
  }
});
