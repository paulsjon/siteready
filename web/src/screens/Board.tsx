import { useCallback } from 'react';
import { useSearchParams } from 'react-router';
import { ChecksPanel } from '../board/ChecksPanel';
import { GapList } from '../board/GapList';
import { gapsLabel, percentLabel, statusLabels } from '../board/labels';
import { type BoardData, loadBoard, loadStudies, type Study } from '../board/loadBoard';
import { ReadinessSignoff } from '../board/ReadinessSignoff';
import { StudyPicker } from '../board/StudyPicker';
import { useLoaded } from '../lib/useLoaded';

export function Board({ userId }: { userId: string }) {
  const { data: studies, failed, reload } = useLoaded(loadStudies);
  const [params, setParams] = useSearchParams();
  // The study in the address, otherwise the first one.
  const study = studies?.find((s) => s.code === params.get('study')) ?? studies?.[0];

  return (
    <>
      <h1>Readiness board</h1>
      {failed && <LoadError onRetry={reload} />}
      {!studies && !failed && <p role="status">Loading…</p>}
      {studies && !study && <p>There is no study for you yet. The CRC of a study adds its members.</p>}
      {studies && study && (
        <>
          <StudyPicker studies={studies} selected={study} onSelect={(code) => setParams({ study: code })} />
          <StudyBoard key={study.id} study={study} userId={userId} />
        </>
      )}
    </>
  );
}

function StudyBoard({ study, userId }: { study: Study; userId: string }) {
  const load = useCallback(() => loadBoard(study.id, userId), [study.id, userId]);
  const { data: board, failed, reload } = useLoaded(load);

  if (failed) return <LoadError onRetry={reload} />;
  if (!board) return <p role="status">Loading…</p>;
  return (
    <>
      <SummarySection study={study} board={board} />
      <ReadinessSignoff study={study} board={board} reload={reload} />
      <GapList board={board} />
      <ChecksPanel checks={board.checks} />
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

function LoadError({ onRetry }: { onRetry: () => Promise<boolean> }) {
  return (
    <div>
      <p role="alert">The data could not be loaded. Check your connection and try again.</p>
      <button type="button" onClick={() => void onRetry()}>Try again</button>
    </div>
  );
}
