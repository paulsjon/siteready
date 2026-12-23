import { useCallback } from 'react';
import { ChecksPanel } from '../board/ChecksPanel';
import { GapList } from '../board/GapList';
import { gapsLabel, percentLabel, statusLabels } from '../board/labels';
import { type BoardData, loadBoard } from '../board/loadBoard';
import { ReadinessSignoff } from '../board/ReadinessSignoff';
import { useLoaded } from '../lib/useLoaded';
import type { Study } from '../study/loadStudies';
import { LoadError, StudyScreen } from '../study/StudyScreen';

export function Board({ userId }: { userId: string }) {
  return (
    <StudyScreen title="Readiness board">
      {(study) => <StudyBoard key={study.id} study={study} userId={userId} />}
    </StudyScreen>
  );
}

function StudyBoard({ study, userId }: { study: Study; userId: string }) {
  const load = useCallback(() => loadBoard(study, userId), [study, userId]);
  const { data: board, failed, reload } = useLoaded(load);

  if (failed) return <LoadError onRetry={reload} />;
  if (!board) return <p role="status">Loading…</p>;
  return (
    <>
      <SummarySection study={study} board={board} />
      <ReadinessSignoff study={study} board={board} reload={reload} />
      <GapList board={board} />
      <ChecksPanel study={study} board={board} reload={reload} />
    </>
  );
}

function SummarySection({ study, board: { summary } }: { study: Study; board: BoardData }) {
  return (
    <section aria-labelledby="summary-title">
      <h2 id="summary-title">Readiness</h2>
      {summary ? (
        <div className="summary">
          <span className="figure">{percentLabel(summary)}</span>
          <span>{gapsLabel(summary.gap_count)}</span>
          {summary.critical_gap && <strong className="critical">Critical gap</strong>}
        </div>
      ) : (
        <p>Nothing is required in this study at the moment, so there is no figure.</p>
      )}
      <p className="hint">Study status: {statusLabels[study.status]}</p>
    </section>
  );
}
