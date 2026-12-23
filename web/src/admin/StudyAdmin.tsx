import { type FormEvent, useId, useState } from 'react';
import { statusLabels } from '../board/labels';
import { ConfirmBox } from '../lib/ConfirmBox';
import { type AdminData, assignCrc, createStudy, type Person, type StudyRow } from './loadAdmin';

type SelectProps = { people: Person[]; value: string; onChange: (id: string) => void };

function CrcSelect({ people, value, onChange }: SelectProps) {
  const id = useId();
  return (
    <>
      <label htmlFor={id}>CRC</label>
      <select id={id} value={value} onChange={(e) => onChange(e.target.value)} required>
        <option value="">Choose a CRC</option>
        {people.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
      </select>
      {people.length === 0 && <p className="hint">There is no active user to choose. Approve the user first.</p>}
    </>
  );
}

type Props = { data: AdminData; reload: () => Promise<boolean> };

export function CreateStudy({ data, reload }: Props) {
  const id = useId();
  const [code, setCode] = useState('');
  const [title, setTitle] = useState('');
  const [crcId, setCrcId] = useState('');
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState('');
  const crc = data.people.find((p) => p.id === crcId);

  function submit(event: FormEvent) {
    event.preventDefault();
    const complete = Boolean(code.trim() && title.trim() && crc);
    setError(complete ? '' : 'Enter a code and a title, and choose a CRC.');
    setConfirming(complete);
  }

  // Two saves. If the second one fails, the study exists and can get its CRC in the list.
  async function create() {
    const study = await createStudy(code.trim(), title.trim());
    if ('problem' in study) return study.problem;
    const problem = await assignCrc(study.id, crcId);
    if (problem) {
      setError(`${code.trim()} was created, but ${crc!.name} is not its CRC yet: ${problem} Use Assign CRC in the list of studies.`);
    }
    return null;
  }

  return (
    <section aria-labelledby="create-title">
      <h2 id="create-title">Create study</h2>
      {error && <p role="alert">{error}</p>}
      {confirming ? (
        <ConfirmBox
          confirmLabel="Confirm"
          action={create}
          onDone={async () => {
            await reload();
            setCode('');
            setTitle('');
            setCrcId('');
            setConfirming(false);
          }}
          onCancel={() => setConfirming(false)}
        >
          <p>
            You create {code.trim()}, {title.trim()}, with {crc?.name} as CRC. It starts in status Feasibility. Code and
            title cannot be changed later, and the study and its CRC cannot be removed.
          </p>
        </ConfirmBox>
      ) : (
        <form onSubmit={submit}>
          <label htmlFor={`${id}-code`}>Code</label>
          <input id={`${id}-code`} value={code} onChange={(e) => setCode(e.target.value)} required />
          <label htmlFor={`${id}-title`}>Title</label>
          <input id={`${id}-title`} value={title} onChange={(e) => setTitle(e.target.value)} required />
          <CrcSelect people={data.people} value={crcId} onChange={setCrcId} />
          <div className="actions">
            <button type="submit">Create study</button>
          </div>
        </form>
      )}
    </section>
  );
}

export function StudyList({ data, reload }: Props) {
  const [chosen, setChosen] = useState<StudyRow | null>(null);

  return (
    <section aria-labelledby="studies-title">
      <h2 id="studies-title">Studies</h2>
      {chosen && (
        <AssignCrc
          key={chosen.id}
          study={chosen}
          people={data.people.filter((p) => !chosen.memberIds.includes(p.id))}
          onCancel={() => setChosen(null)}
          onDone={async () => {
            await reload();
            setChosen(null);
          }}
        />
      )}
      <div className="scroll">
        <table>
          <thead>
            <tr><th>Code</th><th>Title</th><th>Status</th><th>CRC</th><th>Actions</th></tr>
          </thead>
          <tbody>
            {data.studies.map((study) => (
              <tr key={study.id}>
                <td>{study.code}</td>
                <td>{study.title}</td>
                <td>{statusLabels[study.status]}</td>
                <td>{study.crcs.length > 0 ? study.crcs.join(', ') : <strong>No CRC yet</strong>}</td>
                <td>
                  {study.status !== 'archived' && (
                    <button
                      type="button"
                      className="secondary small"
                      aria-label={`${study.crcs.length > 0 ? 'Add another CRC' : 'Assign CRC'} to ${study.code}`}
                      onClick={() => setChosen(study)}
                    >
                      {study.crcs.length > 0 ? 'Add another CRC' : 'Assign CRC'}
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}

type AssignProps = { study: StudyRow; people: Person[]; onDone: () => Promise<unknown>; onCancel: () => void };

function AssignCrc({ study, people, onDone, onCancel }: AssignProps) {
  const [crcId, setCrcId] = useState('');
  const [confirming, setConfirming] = useState(false);
  const crc = people.find((p) => p.id === crcId);

  if (confirming && crc) {
    return (
      <ConfirmBox
        confirmLabel="Confirm"
        action={() => assignCrc(study.id, crc.id)}
        onDone={onDone}
        onCancel={() => setConfirming(false)}
      >
        <p>{crc.name} becomes CRC of {study.code}. A CRC cannot be removed, and the role cannot be changed later.</p>
      </ConfirmBox>
    );
  }
  return (
    <form
      className="notice"
      aria-label={`Assign a CRC to ${study.code}`}
      onSubmit={(event) => {
        event.preventDefault();
        setConfirming(true);
      }}
    >
      <h3>{study.code}</h3>
      <CrcSelect people={people} value={crcId} onChange={setCrcId} />
      <p className="hint">People who already have another role in this study cannot become its CRC.</p>
      <div className="actions">
        <button type="submit">Assign</button>
        <button type="button" className="secondary" onClick={onCancel}>Cancel</button>
      </div>
    </form>
  );
}
