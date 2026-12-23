import { useCallback } from 'react';
import { useLoaded } from '../lib/useLoaded';
import { loadRecords } from '../records/loadRecords';
import { RecordList } from '../records/RecordList';
import type { Study } from '../study/loadStudies';
import { LoadError, StudyScreen } from '../study/StudyScreen';

export function Records({ userId }: { userId: string }) {
  return (
    <StudyScreen title="Records">
      {(study) => <StudyRecords key={study.id} study={study} userId={userId} />}
    </StudyScreen>
  );
}

function StudyRecords({ study, userId }: { study: Study; userId: string }) {
  const load = useCallback(() => loadRecords(study.id, userId), [study.id, userId]);
  const { data, failed, reload } = useLoaded(load);

  if (failed) return <LoadError onRetry={reload} />;
  if (!data) return <p role="status">Loading…</p>;
  return (
    <>
      <p className="hint">
        {study.status === 'archived' && 'This study is archived: its records can no longer be changed. '}
        CVs, trainings and delegation entries belong to the Team screen.
      </p>
      <RecordList title="Study records" recordClass="shared_study" study={study} data={data} reload={reload} />
      <RecordList title="IP records" recordClass="shared_ip" study={study} data={data} reload={reload} />
    </>
  );
}
