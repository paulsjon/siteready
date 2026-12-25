// Keeps the hosted Supabase project awake: signs in as the read-only sponsor CRA and reads one
// record type through the normal API, so RLS applies. Run by .github/workflows/keepalive.yml;
// set-up: README.md, "Keep-alive".
const EMAIL = 'sponsor-cra@demo.northbridge.invalid';
const TIMEOUT_MS = 30_000;

// Messages never contain a value from the settings.
export function readSettings(env) {
  for (const name of ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY', 'KEEPALIVE_CRA_PASSWORD']) {
    if (!env[name]) throw new Error(`${name} is missing.`);
  }
  // A secret key would bypass RLS and has no place in this job.
  if (!env.SUPABASE_PUBLISHABLE_KEY.startsWith('sb_publishable_')) {
    throw new Error('SUPABASE_PUBLISHABLE_KEY is not a publishable key. It must start with sb_publishable_.');
  }
  if (!URL.canParse(env.SUPABASE_URL)) throw new Error('SUPABASE_URL is not a valid address.');
  const { protocol, hostname, origin } = new URL(env.SUPABASE_URL);
  const isLocal = ['127.0.0.1', 'localhost'].includes(hostname);
  if (protocol !== 'https:' && !(protocol === 'http:' && isLocal)) {
    throw new Error('SUPABASE_URL must start with https://. Plain http is for the local stack only.');
  }
  return { url: origin, key: env.SUPABASE_PUBLISHABLE_KEY, password: env.KEEPALIVE_CRA_PASSWORD };
}

// Errors name the step and the status only: an answer could repeat the password or the token.
async function request(fetch, step, address, init) {
  let response;
  let text;
  try {
    // No redirects: password and token must not travel to another address.
    response = await fetch(address, { ...init, redirect: 'error', signal: AbortSignal.timeout(TIMEOUT_MS) });
    text = await response.text();
  } catch (error) {
    // Without `cause`: Node would print it, unchecked.
    throw new Error(`${step}: no answer from the project (${error.name}).`);
  }
  if (!response.ok) throw new Error(`${step}: refused (HTTP ${response.status}).`);
  try {
    return JSON.parse(text);
  } catch {
    throw new Error(`${step}: unexpected answer (HTTP ${response.status}).`);
  }
}

export async function run({ env, fetch, print, mask }) {
  const { url, key, password } = readSettings(env);

  const session = await request(fetch, 'Sign in', `${url}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: { apikey: key, 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: EMAIL, password }),
  });
  const token = session?.access_token;
  if (typeof token !== 'string' || !token) throw new Error('Sign in: the answer has no access token.');
  mask(token);

  const rows = await request(fetch, 'Read', `${url}/rest/v1/record_types?select=code&limit=1`, {
    method: 'GET',
    headers: { apikey: key, Authorization: `Bearer ${token}` },
  });
  // RLS answers "no rows", not an error, if the user is not active.
  if (!Array.isArray(rows) || rows.length === 0) throw new Error('Read: no rows. Is the sponsor CRA still active?');

  print('Keep-alive done: signed in as the sponsor CRA and read one record type.');
}

// Only when started directly, not when the tests import it.
if (import.meta.main) {
  // The runner takes this command out of the log and hides the value from then on.
  const mask = (value) => {
    if (process.env.GITHUB_ACTIONS === 'true') console.log(`::add-mask::${value}`);
  };
  try {
    await run({ env: process.env, fetch: globalThis.fetch, print: console.log, mask });
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
