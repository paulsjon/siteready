// Tests of the keep-alive script. No network: every request goes to a fake fetch.
import assert from 'node:assert/strict';
import { test } from 'node:test';

// Loaded inside each test, so a missing export fails that test and not the whole file.
const load = () => import('./keepalive.mjs');

const url = 'https://demo.example.invalid';
// Invented, split so that no scanner takes them for real ones.
const key = 'sb_publishable_' + 'not-a-real-key';
const password = 'not-a-real' + '-password';
const token = 'not-a-real' + '-token';
const env = { SUPABASE_URL: url, SUPABASE_PUBLISHABLE_KEY: key, KEEPALIVE_CRA_PASSWORD: password };

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
const signedIn = () => json({ access_token: token });

// Runs the script against the given answers, one per request, and records what happens in order.
async function attempt({ answers = [], settings = env } = {}) {
  const { run } = await load();
  const requests = [];
  const printed = [];
  const events = [];
  const fetch = async (input, init = {}) => {
    const address = new URL(input);
    requests.push({ address, init });
    events.push(address.pathname);
    const answer = answers[requests.length - 1];
    assert.ok(answer, `unexpected request to ${address.pathname}`);
    return answer();
  };
  let error = null;
  try {
    await run({
      env: settings,
      fetch,
      print: (line) => printed.push(String(line)),
      mask: (value) => events.push(`mask ${value}`),
    });
  } catch (caught) {
    error = caught;
  }
  // `cause` and `stack` are printed too when Node reports an uncaught error.
  const shown = [error?.message, error?.stack, error?.cause?.message, error?.cause?.stack, ...printed].join('\n');
  return { error, requests, printed, events, shown };
}

function assertNothingSecret(shown) {
  assert.ok(!shown.includes(password), 'the password was shown');
  assert.ok(!shown.includes(token), 'the token was shown');
}

for (const name of Object.keys(env)) {
  test(`KEEPALIVE: stops before any request if ${name} is missing`, async () => {
    for (const value of [undefined, '']) {
      const { error, requests } = await attempt({ settings: { ...env, [name]: value } });
      assert.match(error?.message ?? '', new RegExp(`${name} is missing`));
      assert.equal(requests.length, 0);
    }
  });
}

test('KEEPALIVE: refuses a key that is not a publishable key, without repeating it', async () => {
  const wrong = 'sb_secret_' + 'not-a-real-key';
  const { error, requests, shown } = await attempt({ settings: { ...env, SUPABASE_PUBLISHABLE_KEY: wrong } });
  assert.match(error?.message ?? '', /sb_publishable_/);
  assert.ok(!shown.includes(wrong), 'the key was shown');
  assert.equal(requests.length, 0);
});

test('KEEPALIVE: refuses an invalid address, and plain http outside the local stack', async () => {
  const { readSettings } = await load();
  const withUrl = (value) => () => readSettings({ ...env, SUPABASE_URL: value });
  assert.throws(withUrl('not an address'), /not a valid address/);
  assert.throws(withUrl('http://demo.example.invalid'), /https/);
  assert.throws(withUrl('http://127.0.0.1.example.invalid'), /https/);
  assert.equal(withUrl('http://127.0.0.1:54321')().url, 'http://127.0.0.1:54321');
  assert.equal(withUrl(`${url}/`)().url, url);
});

test('KEEPALIVE: signs in as the sponsor CRA and reads one record type with the token of that user', async () => {
  const { error, requests, printed, shown } = await attempt({ answers: [signedIn, () => json([{ code: 'cv' }])] });
  assert.equal(error, null);
  assert.equal(requests.length, 2);

  const [signIn, read] = requests;
  assert.equal(signIn.address.href, `${url}/auth/v1/token?grant_type=password`);
  assert.equal(signIn.init.method, 'POST');
  assert.equal(signIn.init.headers.apikey, key);
  assert.deepEqual(JSON.parse(signIn.init.body), { email: 'sponsor-cra@demo.northbridge.invalid', password });

  assert.equal(read.address.href, `${url}/rest/v1/record_types?select=code&limit=1`);
  assert.equal(read.init.method, 'GET');
  assert.equal(read.init.headers.apikey, key);
  assert.equal(read.init.headers.Authorization, `Bearer ${token}`);

  for (const { init } of requests) {
    assert.equal(init.redirect, 'error');
    assert.ok(init.signal instanceof AbortSignal, 'the request has no time limit');
  }
  assert.equal(printed.length, 1);
  assertNothingSecret(shown);
});

test('KEEPALIVE: masks the token before it is used', async () => {
  const { events } = await attempt({ answers: [signedIn, () => json([{ code: 'cv' }])] });
  assert.deepEqual(events, ['/auth/v1/token', `mask ${token}`, '/rest/v1/record_types']);
});

test('KEEPALIVE: fails on a refused sign-in and reads nothing', async () => {
  const { error, requests } = await attempt({ answers: [() => json({ msg: 'Invalid login credentials' }, 400)] });
  assert.match(error?.message ?? '', /Sign in.*HTTP 400/);
  assert.equal(requests.length, 1);
});

test('KEEPALIVE: fails if the sign-in answer has no token', async () => {
  for (const answer of [() => json({}), () => json(null), () => new Response('not json')]) {
    const { error, requests } = await attempt({ answers: [answer] });
    assert.match(error?.message ?? '', /Sign in/);
    assert.equal(requests.length, 1);
  }
});

test('KEEPALIVE: fails if the read is refused', async () => {
  for (const status of [401, 500, 540]) {
    const { error } = await attempt({ answers: [signedIn, () => json({ message: 'no' }, status)] });
    assert.match(error?.message ?? '', new RegExp(`Read.*HTTP ${status}`));
  }
});

test('KEEPALIVE: fails if the read returns no rows', async () => {
  for (const body of [[], {}, null]) {
    const { error } = await attempt({ answers: [signedIn, () => json(body)] });
    assert.match(error?.message ?? '', /Read.*no rows/);
  }
});

test('KEEPALIVE: password and token never appear in an error or in the output', async () => {
  const echo = `${password} ${token}`;
  const failures = [
    () => json({ message: echo, msg: echo, code: echo }, 500),
    () => new Response(echo),
    () => { throw new Error(`could not connect with ${echo}`, { cause: new Error(echo) }); },
  ];
  for (const failure of failures) {
    for (const answers of [[failure], [signedIn, failure]]) {
      const { error, shown } = await attempt({ answers });
      assert.ok(error instanceof Error, 'the run should have failed');
      assert.match(error.message, /^(Sign in|Read)/);
      assertNothingSecret(shown);
    }
  }
});
