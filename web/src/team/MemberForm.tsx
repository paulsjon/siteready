import { type FormEvent, useId, useState } from 'react';
import { roleLabels } from '../board/labels';
import { ConfirmBox } from '../lib/ConfirmBox';
import type { Study, StudyRole } from '../study/loadStudies';
import { addMember, changeRole, type Member, type Person } from './loadTeam';

// Every role but CRC: only the CRC lead assigns a CRC.
const roles = (Object.keys(roleLabels) as StudyRole[]).filter((role) => role !== 'crc');

type RoleProps = { label: string; role: StudyRole; onChange: (role: StudyRole) => void };

function RoleSelect({ label, role, onChange }: RoleProps) {
  const id = useId();
  return (
    <>
      <label htmlFor={id}>{label}</label>
      <select id={id} value={role} onChange={(e) => onChange(e.target.value as StudyRole)}>
        {roles.map((r) => <option key={r} value={r}>{roleLabels[r]}</option>)}
      </select>
      {role === 'sponsor_cra' && (
        <p className="hint">The sponsor CRA is external and reads all study, IP and personal records of this study.</p>
      )}
    </>
  );
}

type Props = { study: Study; onDone: () => Promise<unknown>; onCancel: () => void };

export function AddMember({ study, directory, onDone, onCancel }: Props & { directory: Person[] }) {
  const [userId, setUserId] = useState(directory[0]?.id ?? '');
  const [role, setRole] = useState<StudyRole>('study_staff');
  const [confirming, setConfirming] = useState(false);
  const id = useId();
  const person = directory.find((p) => p.id === userId);

  if (!person) {
    return (
      <div className="notice">
        <p>All active users are already in this study. The CRC lead approves new users first.</p>
        <div className="actions">
          <button type="button" className="secondary small" onClick={onCancel}>Close</button>
        </div>
      </div>
    );
  }

  if (confirming) {
    return (
      <ConfirmBox
        confirmLabel="Confirm"
        action={() => addMember(study.id, userId, role)}
        onDone={onDone}
        onCancel={() => setConfirming(false)}
      >
        <p>
          {person.name} joins {study.code} as {roleLabels[role]}. A member cannot be removed later; only the role can
          be changed. {role !== 'sponsor_cra' && role !== 'site_qm' && 'Their personal records become required, and a readiness signature of the PI becomes invalid.'}
          {role === 'sponsor_cra' && 'They read all records of this study from then on.'}
        </p>
      </ConfirmBox>
    );
  }

  return (
    <form
      className="notice"
      aria-label="Add member"
      onSubmit={(event: FormEvent) => {
        event.preventDefault();
        setConfirming(true);
      }}
    >
      <label htmlFor={id}>Person</label>
      <select id={id} value={userId} onChange={(e) => setUserId(e.target.value)} autoFocus>
        {directory.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
      </select>
      <RoleSelect label="Role" role={role} onChange={setRole} />
      <div className="actions">
        <button type="submit">Add</button>
        <button type="button" className="secondary" onClick={onCancel}>Cancel</button>
      </div>
    </form>
  );
}

export function ChangeRole({ study, member, onDone, onCancel }: Props & { member: Member }) {
  const [role, setRole] = useState<StudyRole>(member.role!);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  async function save(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    const problem = await changeRole(study.id, member.id, role);
    setError(problem ?? '');
    if (!problem) await onDone();
    setBusy(false);
  }

  return (
    <form className="notice" aria-label={`Change role of ${member.name}`} onSubmit={(e) => void save(e)}>
      <h3>Change role of {member.name}</h3>
      <RoleSelect label="New role" role={role} onChange={setRole} />
      <p className="hint">
        The role decides which personal records are required. Saving can make a readiness signature of the PI invalid.
      </p>
      {error && <p role="alert">{error}</p>}
      <div className="actions">
        <button type="submit" disabled={busy || role === member.role}>Save role</button>
        <button type="button" className="secondary" disabled={busy} onClick={onCancel}>Cancel</button>
      </div>
    </form>
  );
}
