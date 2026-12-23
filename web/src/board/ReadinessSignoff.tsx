import { useState } from 'react';
import type { Study } from '../study/loadStudies';
import { dateLabel, gapsLabel, percentLabel } from './labels';
import { type BoardData, signReadiness } from './loadBoard';

type Props = { study: Study; board: BoardData; reload: () => Promise<boolean> };

export function ReadinessSignoff({ study, board, reload }: Props) {
  const [step, setStep] = useState<'idle' | 'confirm' | 'busy'>('idle');
  const [error, setError] = useState('');
  const { signoff, summary, role } = board;
  const signed = signoff !== null && signoff.voided_at === null;
  // Convenience only: the database accepts nobody but the PI of a study that is not archived.
  const canSign = role === 'pi' && !signed && study.status !== 'archived';

  // Reads the figures again, so that the PI confirms the current ones.
  async function prepare() {
    setError('');
    setStep('busy');
    setStep((await reload()) ? 'confirm' : 'idle');
  }

  async function confirm() {
    setStep('busy');
    const problem = await signReadiness(study.id);
    await reload();
    setError(problem ?? '');
    setStep('idle');
  }

  return (
    <section aria-labelledby="signoff-title">
      <h2 id="signoff-title">PI readiness sign-off</h2>
      {!signoff && <p>Not signed yet.</p>}
      {signoff && signed && <p>Signed by {signoff.signer} on {dateLabel(signoff.signed_at)}.</p>}
      {signoff?.voided_at && (
        <p>
          The signature by {signoff.signer} of {dateLabel(signoff.signed_at)} is no longer valid: something in the
          study changed on {dateLabel(signoff.voided_at)}.
        </p>
      )}
      {error && <p role="alert">{error}</p>}
      {canSign && step !== 'confirm' && (
        <button type="button" disabled={step === 'busy'} onClick={() => void prepare()}>Sign readiness</button>
      )}
      {canSign && step === 'confirm' && (
        <div className="notice">
          <p>
            {summary
              ? `You sign the readiness of ${study.code} at ${percentLabel(summary)} and ${gapsLabel(summary.gap_count)}${summary.critical_gap ? ', at least one of them critical' : ''}.`
              : `You sign the readiness of ${study.code}. Nothing is required at the moment.`}{' '}
            You cannot take the signature back. It becomes invalid when a record or a requirement changes.
          </p>
          <div className="actions">
            <button type="button" onClick={() => void confirm()}>Confirm signature</button>
            <button type="button" className="secondary" onClick={() => setStep('idle')}>Cancel</button>
          </div>
        </div>
      )}
    </section>
  );
}
