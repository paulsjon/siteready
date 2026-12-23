import { type ReactNode, useState } from 'react';

type Props = {
  children: ReactNode; // what the action does
  confirmLabel: string;
  action: () => Promise<string | null>; // returns a message if it did not work
  onDone: () => Promise<unknown>;
  onCancel: () => void;
};

// Second click for actions that cannot be taken back. A refusal is shown and can be retried.
export function ConfirmBox({ children, confirmLabel, action, onDone, onCancel }: Props) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  async function confirm() {
    setBusy(true);
    const problem = await action();
    setError(problem ?? '');
    if (!problem) await onDone();
    setBusy(false);
  }

  return (
    <div className="notice">
      {children}
      {error && <p role="alert">{error}</p>}
      <div className="actions">
        <button type="button" className="small" disabled={busy} onClick={() => void confirm()}>{confirmLabel}</button>
        <button type="button" className="secondary small" disabled={busy} onClick={onCancel}>Cancel</button>
      </div>
    </div>
  );
}
