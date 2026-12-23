import { useState } from 'react';
import { dateLabel } from '../board/labels';
import { ConfirmBox } from '../lib/ConfirmBox';
import { type SignoffKind, signRecord, type StudyRecord } from './loadRecords';

type ButtonProps = {
  record: StudyRecord;
  name: string; // of the record type
  kind: SignoffKind;
  label: string;
  reload: () => Promise<boolean>;
};

// Signs after a second click.
export function SignButton({ record, name, kind, label, reload }: ButtonProps) {
  const [confirming, setConfirming] = useState(false);

  if (!confirming) {
    return (
      <button
        type="button"
        className="small"
        aria-label={`${label} ${name} ${record.version_label ?? ''}`}
        onClick={() => setConfirming(true)}
      >
        {label}
      </button>
    );
  }
  return (
    <ConfirmBox
      confirmLabel="Confirm signature"
      action={() => signRecord(record.id, kind)}
      onDone={async () => {
        await reload();
        setConfirming(false);
      }}
      onCancel={() => setConfirming(false)}
    >
      <p className="hint">You sign this version. You cannot take the signature back; a new version makes it invalid.</p>
    </ConfirmBox>
  );
}

type Props = {
  record: StudyRecord;
  name: string;
  kind: 'owner' | 'ip_closure';
  canSign: boolean;
  reload: () => Promise<boolean>;
};

// The one signature a record needs: who signed, or the button for the person who can.
export function SignRecord({ record, name, kind, canSign, reload }: Props) {
  const signoff = record.signoffs.find((s) => s.kind === kind);
  if (signoff) return <p>Signed by {signoff.signer} on {dateLabel(signoff.signed_at)}</p>;
  return (
    <>
      <p>Not signed yet</p>
      {canSign && <SignButton record={record} name={name} kind={kind} label="Sign" reload={reload} />}
    </>
  );
}
