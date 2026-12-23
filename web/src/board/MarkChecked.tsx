import { type FormEvent, useState } from 'react';
import type { StudyRole } from '../study/loadStudies';
import { type Check, markChecked } from './loadBoard';

type Props = { check: Check; role: StudyRole | null; reload: () => Promise<boolean> };

export function MarkChecked({ check, role, reload }: Props) {
  const [step, setStep] = useState<'idle' | 'note' | 'busy'>('idle');
  const [note, setNote] = useState('');
  const [error, setError] = useState('');

  async function save(event: FormEvent) {
    event.preventDefault();
    setStep('busy');
    const problem = await markChecked(check.record_id, note, role);
    setError(problem ?? '');
    if (problem) {
      setStep('note');
      return;
    }
    await reload();
    setNote('');
    setStep('idle');
  }

  if (step === 'idle') {
    return (
      <button
        type="button"
        className="secondary small"
        aria-label={`Mark checked: ${[check.record, check.person, check.version_label].filter(Boolean).join(', ')}`}
        onClick={() => setStep('note')}
      >
        Mark checked
      </button>
    );
  }

  const noteId = `note-${check.record_id}`;
  return (
    <form onSubmit={(e) => void save(e)}>
      <label htmlFor={noteId}>Note (optional)</label>
      <input id={noteId} value={note} onChange={(e) => setNote(e.target.value)} autoFocus />
      {error && <p role="alert">{error}</p>}
      <div className="actions">
        <button type="submit" className="small" disabled={step === 'busy'}>Save check</button>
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
    </form>
  );
}
