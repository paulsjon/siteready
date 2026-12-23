import { dateLabel, personLabel } from './labels';
import type { Check } from './loadBoard';

// Site roles only. The database returns no rows to anyone else, and then nothing is shown,
// not even that such a panel exists.
export function ChecksPanel({ checks }: { checks: Check[] }) {
  if (checks.length === 0) return null;

  const rows = [...checks].sort(
    (a, b) => a.record.localeCompare(b.record) || (a.person ?? '').localeCompare(b.person ?? ''),
  );
  const checked = rows.filter((row) => row.checked_at).length;

  return (
    <section aria-labelledby="checks-title">
      <h2 id="checks-title">Internal checks</h2>
      <p className="hint">
        {checked} of {rows.length} current records checked. Visible to site roles only, never to the sponsor CRA.
      </p>
      <div className="scroll">
        <table>
          <thead>
            <tr><th>Record</th><th>Person</th><th>Version</th><th>Latest check</th><th>Note</th></tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.record_id}>
                <td>{row.record}</td>
                <td>{personLabel(row.person)}</td>
                <td>{row.version_label}</td>
                <td>{row.checked_at ? `${row.checker}, ${dateLabel(row.checked_at)}` : 'Not checked'}</td>
                <td>{row.note}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}
