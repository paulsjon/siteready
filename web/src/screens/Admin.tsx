import { useCallback } from 'react';
import { loadAdmin } from '../admin/loadAdmin';
import { PendingUsers } from '../admin/PendingUsers';
import { CreateStudy, StudyList } from '../admin/StudyAdmin';
import { useLoaded } from '../lib/useLoaded';
import { LoadError } from '../study/StudyScreen';

// Only the CRC lead gets here; for anyone else the database returns nothing and refuses changes.
export function Admin({ userId }: { userId: string }) {
  const load = useCallback(() => loadAdmin(userId), [userId]);
  const { data, failed, reload } = useLoaded(load);

  return (
    <>
      <h1>Site admin</h1>
      {failed && <LoadError onRetry={reload} />}
      {!data && !failed && <p role="status">Loading…</p>}
      {data && (
        <>
          <PendingUsers pending={data.pending} reload={reload} />
          <StudyList data={data} reload={reload} />
          <CreateStudy data={data} reload={reload} />
        </>
      )}
    </>
  );
}
