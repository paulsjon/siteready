import { type FormEvent, useId, useState } from 'react';
import { statusLabels, tierLabel } from '../board/labels';
import type { Study, StudyStatus } from '../study/loadStudies';
import { type Rule, saveRule } from './loadTeam';

type Props = { study: Study; rules: Rule[]; reload: () => Promise<boolean> };

// An archived study requires nothing, so it is not offered.
const statuses: StudyStatus[] = ['feasibility', 'start_up', 'active', 'close_out'];
// Any open excursion counts as a gap, whatever its rule says; only the tier has an effect.
const isExcursion = (rule: Rule) => rule.record_type === 'ip_excursion';

function requiredLabel(rule: Rule) {
  if (isExcursion(rule)) return 'Always, while open';
  return statuses.filter((s) => rule.required_in.includes(s)).map((s) => statusLabels[s]).join(', ') || 'Never';
}

export function ValidityRules({ study, rules, reload }: Props) {
  const [edited, setEdited] = useState<Rule | null>(null);

  return (
    <section aria-labelledby="rules-title">
      <h2 id="rules-title">Validity rules</h2>
      <p className="hint">Which records {study.code} needs, how long they stay valid and how much a gap weighs.</p>
      {edited && (
        <RuleForm
          key={edited.record_type}
          study={study}
          rule={edited}
          onCancel={() => setEdited(null)}
          onSaved={async () => {
            await reload();
            setEdited(null);
          }}
        />
      )}
      <div className="scroll">
        <table>
          <thead>
            <tr><th>Record</th><th>Tier</th><th>Valid for</th><th>Required in</th><th>Sign-off</th><th>Actions</th></tr>
          </thead>
          <tbody>
            {rules.map((rule) => (
              <tr key={rule.record_type}>
                <td>{rule.name}</td>
                <td>{tierLabel(rule.tier)}</td>
                <td>{rule.validity_days === null ? 'No limit' : `${rule.validity_days} days`}</td>
                <td>{requiredLabel(rule)}</td>
                <td>{rule.needs_signoff ? 'Needed' : '–'}</td>
                <td>
                  <button
                    type="button"
                    className="secondary small"
                    aria-label={`Change rule for ${rule.name}`}
                    onClick={() => setEdited(rule)}
                  >
                    Change
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}

type FormProps = { study: Study; rule: Rule; onSaved: () => Promise<unknown>; onCancel: () => void };

function RuleForm({ study, rule, onSaved, onCancel }: FormProps) {
  const id = useId();
  const [tier, setTier] = useState(rule.tier);
  const [days, setDays] = useState(rule.validity_days?.toString() ?? '');
  const [requiredIn, setRequiredIn] = useState(rule.required_in);
  const [needsSignoff, setNeedsSignoff] = useState(rule.needs_signoff);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  async function save(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    const problem = await saveRule(study.id, rule.record_type, {
      tier,
      validity_days: days === '' ? null : Number(days),
      required_in: requiredIn,
      needs_signoff: needsSignoff,
    });
    setError(problem ?? '');
    if (!problem) await onSaved();
    setBusy(false);
  }

  // Keeps the order of the statuses.
  const toggle = (status: StudyStatus) =>
    setRequiredIn((now) => statuses.filter((s) => (s === status ? !now.includes(s) : now.includes(s))));

  return (
    <form className="notice" aria-label={`Rule for ${rule.name}`} onSubmit={(e) => void save(e)}>
      <h3>{rule.name}</h3>
      <label htmlFor={`${id}-tier`}>Tier</label>
      <select id={`${id}-tier`} value={tier} onChange={(e) => setTier(Number(e.target.value))} autoFocus>
        {[3, 2, 1].map((t) => <option key={t} value={t}>{tierLabel(t)}</option>)}
      </select>
      {isExcursion(rule) ? (
        <p className="hint">An open excursion always counts as a gap, so only its tier can be set.</p>
      ) : (
        <>
          <label htmlFor={`${id}-days`}>Valid for (days, optional)</label>
          <input id={`${id}-days`} type="number" min={1} step={1} value={days} onChange={(e) => setDays(e.target.value)} />
          <fieldset>
            <legend>Required in</legend>
            {statuses.map((status) => (
              <label key={status} className="check">
                <input type="checkbox" checked={requiredIn.includes(status)} onChange={() => toggle(status)} />
                {statusLabels[status]}
              </label>
            ))}
          </fieldset>
          {rule.class === 'shared_study' ? (
            <p className="hint">Nobody signs study records, so this type cannot need a sign-off.</p>
          ) : (
            <label className="check">
              <input type="checkbox" checked={needsSignoff} onChange={() => setNeedsSignoff(!needsSignoff)} />
              Needs a sign-off
            </label>
          )}
        </>
      )}
      <p className="hint">Saving a change makes a readiness signature of the PI invalid.</p>
      {error && <p role="alert">{error}</p>}
      <div className="actions">
        <button type="submit" disabled={busy}>Save rule</button>
        <button type="button" className="secondary" disabled={busy} onClick={onCancel}>Cancel</button>
      </div>
    </form>
  );
}
