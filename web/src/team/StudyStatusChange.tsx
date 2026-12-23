import { useState } from 'react';
import { statusLabels } from '../board/labels';
import { ConfirmBox } from '../lib/ConfirmBox';
import type { Study, StudyStatus } from '../study/loadStudies';
import { changeStatus, type Rule } from './loadTeam';

// The steps the database accepts (docs/data-model.md, AC8-status).
const nextSteps: Record<StudyStatus, StudyStatus[]> = {
  feasibility: ['start_up', 'archived'],
  start_up: ['active'],
  active: ['close_out'],
  close_out: ['archived'],
  archived: [],
};

// Record types that the new status requires and the current one does not.
function newlyRequired(rules: Rule[], from: StudyStatus, to: StudyStatus): string[] {
  const added = rules.filter(
    (r) => r.record_type !== 'ip_excursion' && r.required_in.includes(to) && !r.required_in.includes(from),
  );
  // Return and destruction are one item on the board: either is enough.
  const both = ['ip_return', 'ip_destruction'].every((code) => added.some((r) => r.record_type === code));
  return added
    .filter((r) => !both || r.record_type !== 'ip_destruction')
    .map((r) => (both && r.record_type === 'ip_return' ? 'IP return or destruction' : r.name))
    .sort();
}

type Props = { study: Study; rules: Rule[]; onChanged: () => Promise<boolean> };

export function StudyStatusChange({ study, rules, onChanged }: Props) {
  const [target, setTarget] = useState<StudyStatus | null>(null);
  const added = target ? newlyRequired(rules, study.status, target) : [];

  return (
    <section aria-labelledby="status-title">
      <h2 id="status-title">Study status</h2>
      <p>{study.code} is in status <strong>{statusLabels[study.status]}</strong>.</p>
      {!target && (
        <div className="actions">
          {nextSteps[study.status].map((status) => (
            <button
              key={status}
              type="button"
              className={status === 'archived' ? 'secondary' : undefined}
              onClick={() => setTarget(status)}
            >
              {status === 'archived' ? 'Archive study' : `Move to ${statusLabels[status]}`}
            </button>
          ))}
        </div>
      )}
      {target && (
        <ConfirmBox
          confirmLabel="Confirm change"
          action={() => changeStatus(study.id, target)}
          onDone={async () => {
            await onChanged();
            setTarget(null);
          }}
          onCancel={() => setTarget(null)}
        >
          <p>
            {study.code} moves from {statusLabels[study.status]} to {statusLabels[target]}.{' '}
            <strong>This cannot be undone.</strong>
          </p>
          {target === 'archived' ? (
            <p>
              Nobody can change anything in this study afterwards: no records, signatures, checks, members or
              settings. It stays readable. Open gaps do not block the change.
            </p>
          ) : (
            <>
              {added.length > 0 ? (
                <>
                  <p>These records become required and count as gaps until they are there:</p>
                  <ul>{added.map((name) => <li key={name}>{name}</li>)}</ul>
                </>
              ) : (
                <p>No further records become required.</p>
              )}
              <p>Open gaps do not block the change. A readiness signature of the PI becomes invalid.</p>
            </>
          )}
        </ConfirmBox>
      )}
    </section>
  );
}
