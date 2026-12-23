import { type FormEvent, useState } from 'react';
import { Link } from 'react-router';
import { supabase } from '../lib/supabase';

export function SignUp() {
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [confirmEmail, setConfirmEmail] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setError('');
    // Mandatory: nobody can change a name later, and signatures show it.
    const displayName = name.trim();
    if (!displayName) {
      setError('Enter your name. Your colleagues see it next to your records and signatures.');
      return;
    }
    setBusy(true);
    const { data, error } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: { data: { display_name: displayName } },
    });
    setBusy(false);
    if (error) {
      setError(
        error.code === 'weak_password'
          ? 'This password is too weak. Use a longer one.'
          : 'The account could not be created. Check your email address, or sign in if you already have an account.',
      );
      return;
    }
    // With a session, useAccount takes over; without one, the email must be confirmed first.
    if (!data.session) setConfirmEmail(true);
  }

  if (confirmEmail) {
    return (
      <main className="card">
        <h1>Check your email</h1>
        <p>Open the link we sent you to confirm your address. Then the CRC lead has to approve your account.</p>
        <p><Link to="/sign-in">Back to sign-in</Link></p>
      </main>
    );
  }

  return (
    <main className="card">
      <h1>Create an account</h1>
      <form onSubmit={submit}>
        <label htmlFor="name">Your name</label>
        <input id="name" autoComplete="name" required aria-describedby="name-hint" value={name} onChange={(e) => setName(e.target.value)} />
        <p id="name-hint" className="hint">Your full name, as it should appear on signatures. You can't change it later.</p>
        <label htmlFor="email">Email</label>
        <input id="email" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        <label htmlFor="password">Password</label>
        <input id="password" type="password" autoComplete="new-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        {error && <p role="alert">{error}</p>}
        <button type="submit" disabled={busy}>Create account</button>
      </form>
      <p>Already have an account? <Link to="/sign-in">Sign in</Link></p>
    </main>
  );
}
