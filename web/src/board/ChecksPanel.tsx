import type { Study } from '../study/loadStudies';
import { dateLabel, personLabel } from './labels';
import type { BoardData, Check } from './loadBoard';
import { MarkChecked } from './MarkChecked';

type Props = { study: Study; board: BoardData; reload: () => Promise<boolean> };

// Site roles only. The database returns no rows to anyone else, and then nothing is shown,
// not even that such a panel exists.
export function ChecksPanel({ study, board: { checks, role }, reload }: Props) {
  if (checks.length === 0) return null;

  const rows = [...checks].sort(
    (a, b) => a.record.localeCompare(b.record) || (a.person ?? '').localeCompare(b.person ?? ''),
  );
  const checked = rows.filter((row) => row.checked_at).length;

  // Convenience only: the database decides who checks what. The site QM checks the site
  // monitor's records, but cannot read who that is, so all personal records get the button.
  const checker = study.status !== 'archived' && (role === 'site_monitor' || role === 'site_qm');
  const canCheck = (row: Check) => checker && !row.own && (role === 'site_monitor' || row.person !== null);

  return (
    <section aria-labelledby="checks-title">
      <h2 id="checks-title">Internal checks</h2>
      <p className="hint">
        {checked} of {rows.length} current records checked. Visible to site roles only, never to the sponsor CRA.
      </p>
      <div className="scroll">
        <table>
          <thead>
            <tr>
              <th>Record</th><th>Person</th><th>Version</th><th>Latest check</th><th>Note</th>
              {checker && <th>Action</th>}
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.record_id}>
                <td>{row.record}</td>
                <td>{personLabel(row.person)}</td>
                <td>{row.version_label}</td>
                <td>{row.checked_at ? `${row.checker}, ${dateLabel(row.checked_at)}` : 'Not checked'}</td>
                <td>{row.note}</td>
                {checker && <td>{canCheck(row) && <MarkChecked check={row} role={role} reload={reload} />}</td>}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}
