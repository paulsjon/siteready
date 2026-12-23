import { signOut } from '../auth/useAccount';

// For every account that is not active: new ones and those set back to pending.
export function Pending({ name, onCheckAgain }: { name: string; onCheckAgain: () => void }) {
  return (
    <main className="card">
      <h1>Waiting for approval</h1>
      <p>You are signed in as {name}. Your account is not active: the CRC lead has to approve it before you can see any study.</p>
      <div className="actions">
        <button type="button" onClick={onCheckAgain}>Check again</button>
        <button type="button" className="secondary" onClick={() => void signOut()}>Sign out</button>
      </div>
    </main>
  );
}
