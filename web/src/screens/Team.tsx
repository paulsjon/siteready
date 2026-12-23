import { useCallback } from 'react';
import { useLoaded } from '../lib/useLoaded';
import type { Study } from '../study/loadStudies';
import { LoadError, StudyScreen } from '../study/StudyScreen';
import { loadTeam } from '../team/loadTeam';
import { MemberList } from '../team/MemberList';
import { PersonalRecords } from '../team/PersonalRecords';
import { StudyStatusChange } from '../team/StudyStatusChange';
import { ValidityRules } from '../team/ValidityRules';

export function Team({ userId }: { userId: string }) {
  return (
    <StudyScreen title="Team">
      {(study, reloadStudies) => (
        <StudyTeam key={study.id} study={study} userId={userId} reloadStudies={reloadStudies} />
      )}
    </StudyScreen>
  );
}

type Props = { study: Study; userId: string; reloadStudies: () => Promise<boolean> };

function StudyTeam({ study, userId, reloadStudies }: Props) {
  const load = useCallback(() => loadTeam(study.id, userId), [study.id, userId]);
  const { data: team, failed, reload } = useLoaded(load);

  if (failed) return <LoadError onRetry={reload} />;
  if (!team) return <p role="status">Loading…</p>;
  const archived = study.status === 'archived';
  // Convenience only: the database decides who changes the settings.
  const canChangeSettings = team.records.role === 'crc' && !archived;
  return (
    <>
      {archived && <p className="hint">This study is archived: nothing in it can be changed any more.</p>}
      <MemberList study={study} userId={userId} team={team} reload={reload} />
      <PersonalRecords study={study} userId={userId} team={team} reload={reload} />
      {canChangeSettings && (
        <>
          <ValidityRules study={study} rules={team.rules} reload={reload} />
          <StudyStatusChange study={study} rules={team.rules} onChanged={reloadStudies} />
        </>
      )}
    </>
  );
}
