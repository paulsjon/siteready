import { useState } from 'react';
import { dateLabel } from '../board/labels';
import { signIpRecord, type StudyRecord } from './loadRecords';

type Props = { record: StudyRecord; name: string; canSign: boolean; reload: () => Promise<boolean> };

// The signature on an IP record that needs one: who signed, or the button for the pharmacist.
export function SignRecord({ record, name, canSign, reload }: Props) {
  const [step, setStep] = useState<'idle' | 'confirm' | 'busy'>('idle');
  const [error, setError] = useState('');

  if (record.signoff) {
    return <p>Signed by {record.signoff.signer} on {dateLabel(record.signoff.signed_at)}</p>;
  }

  async function confirm() {
    setStep('busy');
    const problem = await signIpRecord(record.id);
    setError(problem ?? '');
    if (problem) {
      setStep('confirm');
      return;
    }
    await reload();
    setStep('idle');
  }

  return (
    <>
      <p>Not signed yet</p>
      {canSign && step === 'idle' && (
        <button
          type="button"
          className="small"
          aria-label={`Sign ${name} ${record.version_label ?? ''}`}
          onClick={() => setStep('confirm')}
        >
          Sign
        </button>
      )}
      {canSign && step !== 'idle' && (
        <div>
          <p className="hint">You sign this version as pharmacist. You cannot take the signature back; a new version makes it invalid.</p>
          {error && <p role="alert">{error}</p>}
          <div className="actions">
            <button type="button" className="small" disabled={step === 'busy'} onClick={() => void confirm()}>Confirm signature</button>
            <button
              type="button"
              className="secondary small"
              disabled={step === 'busy'}
              onClick={() => {
                setError('');
                setStep('idle');
              }}
            >
              Cancel
            </button>
          </div>
        </div>
      )}
    </>
  );
}
