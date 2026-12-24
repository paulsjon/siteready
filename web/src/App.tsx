import { Navigate, Route, Routes } from 'react-router';
import { signOut, useAccount } from './auth/useAccount';
import { signUpAllowed } from './lib/config';
import { Admin } from './screens/Admin';
import { Board } from './screens/Board';
import { Pending } from './screens/Pending';
import { Records } from './screens/Records';
import { Shell } from './screens/Shell';
import { SignIn } from './screens/SignIn';
import { SignUp } from './screens/SignUp';
import { Team } from './screens/Team';

// Chooses what to show for the account. This is not access control: the database decides
// what each user can read and change.
export function App() {
  const { account, reload } = useAccount();

  if (account.state === 'loading') {
    return <main className="card"><p role="status">Loading…</p></main>;
  }

  if (account.state === 'error') {
    return (
      <main className="card">
        <h1>Your account could not be loaded</h1>
        <p>Check your connection and try again. If it keeps happening, sign out and sign in again.</p>
        <div className="actions">
          <button type="button" onClick={reload}>Try again</button>
          <button type="button" className="secondary" onClick={() => void signOut()}>Sign out</button>
        </div>
      </main>
    );
  }

  if (account.state === 'signed-out') {
    return (
      <Routes>
        <Route path="/sign-in" element={<SignIn />} />
        {signUpAllowed() && <Route path="/sign-up" element={<SignUp />} />}
        <Route path="*" element={<Navigate to="/sign-in" replace />} />
      </Routes>
    );
  }

  const { profile } = account;
  if (profile.status !== 'active') {
    return <Pending name={profile.display_name} onCheckAgain={reload} />;
  }

  return (
    <Routes>
      <Route element={<Shell profile={profile} />}>
        <Route path="/board" element={<Board userId={profile.id} />} />
        <Route path="/records" element={<Records userId={profile.id} />} />
        <Route path="/team" element={<Team userId={profile.id} />} />
        {profile.is_crc_lead && <Route path="/admin" element={<Admin userId={profile.id} />} />}
        <Route path="*" element={<Navigate to="/board" replace />} />
      </Route>
    </Routes>
  );
}
