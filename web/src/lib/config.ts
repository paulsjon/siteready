// Reads the two settings the app needs. Accepts a publishable key only: a secret key pasted
// by mistake must stop the app. Messages never contain the value.
export function readConfig(env: Record<string, string | undefined>) {
  const url = env.VITE_SUPABASE_URL;
  const key = env.VITE_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) {
    throw new Error('VITE_SUPABASE_URL or VITE_SUPABASE_PUBLISHABLE_KEY is missing. See web/.env.example.');
  }
  if (!key.startsWith('sb_publishable_')) {
    throw new Error('VITE_SUPABASE_PUBLISHABLE_KEY is not a publishable key. It must start with sb_publishable_.');
  }
  return { url, key };
}

// Whether the app offers sign-up. It only hides the form: whether Supabase Auth accepts new
// accounts is a setting of the project, and new accounts stay pending until approved.
export function signUpAllowed() {
  return import.meta.env.VITE_ALLOW_SIGNUP === 'true';
}
