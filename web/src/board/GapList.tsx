import { gapsLabel, personLabel, stateLabels, tierLabel } from './labels';
import type { BoardData, Item } from './loadBoard';

const byPriority = (a: Item, b: Item) =>
  b.tier - a.tier || a.record.localeCompare(b.record) || (a.person ?? '').localeCompare(b.person ?? '');

export function GapList({ board }: { board: BoardData }) {
  const { summary, role } = board;
  if (!summary) return null;

  const items = [...board.items].sort(byPriority);
  const warnings = items.filter((i) => i.state === 'expiring');
  const gaps = items.filter((i) => i.state !== 'expiring' && i.state !== 'ok');
  const inOrder = items.length - warnings.length - gaps.length;
  // The figure counts everyone's records, but these two roles read only their own.
  const seesOwnOnly = role === 'study_staff' || role === 'pharmacist';
  const hidden = summary.gap_count - gaps.length;

  return (
    <>
      <section aria-labelledby="gaps-title">
        <h2 id="gaps-title">Gaps</h2>
        {seesOwnOnly && (
          <p role="note" className="notice">
            {hidden > 0
              ? `${hidden} of the ${gapsLabel(summary.gap_count)} ${hidden === 1 ? 'belongs' : 'belong'} to colleagues and ${hidden === 1 ? 'is' : 'are'} not shown to you.`
              : "The number of gaps also counts your colleagues' records, which you cannot see. At the moment they have no gaps."}
          </p>
        )}
        {gaps.length === 0 ? (
          <p>{hidden > 0 ? 'None of the gaps is in a record you can see.' : 'No gaps.'}</p>
        ) : (
          <div className="scroll">
            <table>
              <thead>
                <tr><th>Record</th><th>Person</th><th>State</th><th>Weight</th><th>Points lost</th></tr>
              </thead>
              <tbody>
                {gaps.map((gap, index) => (
                  <tr key={index}>
                    <td>{gap.record}</td>
                    <td>{personLabel(gap.person)}</td>
                    <td>{stateLabels[gap.state]}</td>
                    <td className={gap.tier === 3 ? 'critical-text' : undefined}>{tierLabel(gap.tier)}</td>
                    <td>{gap.lost_weight}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <p className="hint">
          {inOrder} required {inOrder === 1 ? 'record' : 'records'}{seesOwnOnly ? ' that you can see' : ''} {inOrder === 1 ? 'is' : 'are'} in order.
        </p>
      </section>

      {warnings.length > 0 && (
        <section aria-labelledby="warnings-title">
          <h2 id="warnings-title">Expiring within 30 days</h2>
          <p className="hint">Still valid, so they do not lower the figure.</p>
          <div className="scroll">
            <table>
              <thead>
                <tr><th>Record</th><th>Person</th></tr>
              </thead>
              <tbody>
                {warnings.map((item, index) => (
                  <tr key={index}>
                    <td>{item.record}</td>
                    <td>{personLabel(item.person)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}
    </>
  );
}
