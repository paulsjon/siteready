import { type FormEvent, useState } from 'react';
import { Link } from 'react-router';
import { signUpAllowed } from '../lib/config';
import { supabase } from '../lib/supabase';

export function SignIn() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setError('');
    setBusy(true);
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    // On success useAccount notices the new session and App shows the next page.
    if (error) {
      setError(
        error.code === 'invalid_credentials'
          ? 'Email or password is wrong.'
          : 'Sign-in did not work. Try again in a moment.',
      );
    }
  }

  return (
    <main className="card">
      <h1>Sign in to SiteReady</h1>
      <form onSubmit={submit}>
        <label htmlFor="email">Email</label>
        <input id="email" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        <label htmlFor="password">Password</label>
        <input id="password" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        {error && <p role="alert">{error}</p>}
        <button type="submit" disabled={busy}>Sign in</button>
      </form>
      {signUpAllowed() && <p>No account yet? <Link to="/sign-up">Create an account</Link></p>}
    </main>
  );
}
