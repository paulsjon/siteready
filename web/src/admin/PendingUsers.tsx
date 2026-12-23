import { useState } from 'react';
import { dateLabel } from '../board/labels';
import { ConfirmBox } from '../lib/ConfirmBox';
import { approveUser, type PendingUser } from './loadAdmin';

type Props = { pending: PendingUser[]; reload: () => Promise<boolean> };

export function PendingUsers({ pending, reload }: Props) {
  const [chosen, setChosen] = useState<PendingUser | null>(null);

  return (
    <section aria-labelledby="pending-title">
      <h2 id="pending-title">Pending users</h2>
      {chosen && (
        <ConfirmBox
          key={chosen.id}
          confirmLabel="Confirm approval"
          action={() => approveUser(chosen.id)}
          onDone={async () => {
            await reload();
            setChosen(null);
          }}
          onCancel={() => setChosen(null)}
        >
          <p>You approve {chosen.display_name} ({chosen.email}).</p>
          <p>
            Name and address were typed in at sign-up. Check with the person, through a contact you already know, that
            this is their account. They see no study until a CRC adds them.
          </p>
        </ConfirmBox>
      )}
      {pending.length === 0 ? (
        <p>Nobody is waiting for approval.</p>
      ) : (
        <div className="scroll">
          <table>
            <thead>
              <tr><th>Name</th><th>Email</th><th>Signed up</th><th>Actions</th></tr>
            </thead>
            <tbody>
              {pending.map((user) => (
                <tr key={user.id}>
                  <td>{user.display_name}</td>
                  <td>{user.email}</td>
                  <td>{dateLabel(user.created_at)}</td>
                  <td>
                    <button
                      type="button"
                      className="small"
                      aria-label={`Approve ${user.display_name}, ${user.email}`}
                      onClick={() => setChosen(user)}
                    >
                      Approve
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
