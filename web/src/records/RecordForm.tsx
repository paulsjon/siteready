import { type FormEvent, useId, useState } from 'react';
import type { Study } from '../study/loadStudies';
import { type ExcursionState, type RecordType, saveRecord, type StudyRecord } from './loadRecords';

// What the form is for: a new record of one of `types`, or a new version of `previous`.
export type FormTask = {
  title: string;
  types: RecordType[];
  previous: StudyRecord | null;
  state: ExcursionState | null; // the state an excursion gets
  ownerId?: string; // the member a personal record belongs to
};

type Props = {
  study: Study;
  task: FormTask;
  protocols: StudyRecord[];
  onSaved: () => Promise<unknown>;
  onCancel: () => void;
};

export function RecordForm({ study, task, protocols, onSaved, onCancel }: Props) {
  const { previous, types, ownerId } = task;
  const id = useId();
  const [code, setCode] = useState(types[0]!.code);
  const [version, setVersion] = useState('');
  const [from, setFrom] = useState('');
  const [until, setUntil] = useState('');
  const [location, setLocation] = useState(previous?.storage_location ?? '');
  const [protocolId, setProtocolId] = useState(
    previous?.protocol_record_id ?? protocols.find((p) => p.is_current)?.id ?? '',
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const type = types.find((t) => t.code === code)!;
  const linksProtocol = code === 'ethics_approval' || code === 'protocol_training';
  const noProtocol = linksProtocol && protocols.length === 0;
  const linked = protocols.find((p) => p.id === protocolId);
  // Receipts, excursions, returns and destructions happen on a day; the others are valid for a time.
  const isEvent = type.multi_instance;

  async function save(event: FormEvent) {
    event.preventDefault();
    // The database refuses this too; here it is said before anything is sent.
    if (!isEvent && until && until < from) {
      setError('The end date is before the start date.');
      return;
    }
    if (!version.trim() || !location.trim()) {
      setError('Enter a version and a storage location.');
      return;
    }
    setBusy(true);
    const problem = await saveRecord(
      {
        study_id: study.id,
        record_type: code,
        version_label: version.trim(),
        effective_on: from,
        expires_on: isEvent ? null : until || null,
        storage_location: location.trim(),
        protocol_record_id: linksProtocol ? protocolId : null,
        state: code === 'ip_excursion' ? (task.state ?? 'open') : null,
        supersedes_id: previous?.id ?? null,
        ...(ownerId && { owner_id: ownerId }),
      },
      type.class,
    );
    if (problem) {
      setError(problem);
      setBusy(false);
      return;
    }
    await onSaved();
  }

  return (
    <form className="notice" aria-label={task.title} onSubmit={(e) => void save(e)}>
      <h3>{task.title}</h3>
      {!previous && (
        <>
          <label htmlFor={`${id}-type`}>Type</label>
          <select id={`${id}-type`} value={code} onChange={(e) => setCode(e.target.value)} autoFocus>
            {types.map((t) => <option key={t.code} value={t.code}>{t.name}</option>)}
          </select>
        </>
      )}

      <label htmlFor={`${id}-version`}>Version</label>
      <input id={`${id}-version`} value={version} onChange={(e) => setVersion(e.target.value)} required autoFocus={previous !== null} />

      {linksProtocol && (
        <>
          <label htmlFor={`${id}-protocol`}>Protocol version covered</label>
          <select id={`${id}-protocol`} value={protocolId} onChange={(e) => setProtocolId(e.target.value)} disabled={noProtocol}>
            {protocols.map((p) => (
              <option key={p.id} value={p.id}>{`${p.version_label}${p.is_current ? ' (current)' : ''}`}</option>
            ))}
          </select>
          {noProtocol && <p className="hint">Add the protocol on the Records screen first: this record covers one protocol version.</p>}
          {linked && !linked.is_current && (
            <p className="hint">This protocol version is no longer current, so this record will count as outdated.</p>
          )}
        </>
      )}

      <label htmlFor={`${id}-from`}>{isEvent ? 'Date' : 'Valid from'}</label>
      <input id={`${id}-from`} type="date" value={from} onChange={(e) => setFrom(e.target.value)} required />
      {!isEvent && (
        <>
          <label htmlFor={`${id}-until`}>Valid until (optional)</label>
          <input id={`${id}-until`} type="date" value={until} onChange={(e) => setUntil(e.target.value)} />
        </>
      )}

      <label htmlFor={`${id}-location`}>Storage location</label>
      <input id={`${id}-location`} value={location} onChange={(e) => setLocation(e.target.value)} required />

      <p className="hint">
        Saving makes a readiness signature of the PI invalid.
        {previous && ' The version so far moves to the history; a signature on it becomes invalid.'}
        {code === 'protocol' && previous && ' The ethics approval and the protocol trainings then count as outdated until they cover the new version.'}
      </p>
      {error && <p role="alert">{error}</p>}
      <div className="actions">
        <button type="submit" disabled={busy || noProtocol}>Save</button>
        <button type="button" className="secondary" disabled={busy} onClick={onCancel}>Cancel</button>
      </div>
    </form>
  );
}
