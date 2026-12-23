import { useState } from 'react';
import { roleLabels } from '../board/labels';
import type { Study } from '../study/loadStudies';
import type { Member, TeamData } from './loadTeam';
import { AddMember, ChangeRole } from './MemberForm';

type Props = { study: Study; userId: string; team: TeamData; reload: () => Promise<boolean> };

export function MemberList({ study, userId, team, reload }: Props) {
  const [task, setTask] = useState<'add' | Member | null>(null);
  const { role } = team.records;
  // Convenience only: the database decides who changes the team.
  const canChange = role === 'crc' && study.status !== 'archived';
  const seesOwnOnly = role === 'study_staff' || role === 'pharmacist';
  const seesAllRoles = role === 'crc' || role === 'pi' || role === null;

  const close = () => setTask(null);
  const done = async () => {
    await reload();
    close();
  };

  return (
    <section aria-labelledby="members-title">
      <h2 id="members-title">Members</h2>
      {seesOwnOnly && <p role="note" className="notice">You see only your own role and personal records. The study has more members.</p>}
      {!seesOwnOnly && !seesAllRoles && (
        <p role="note" className="notice">
          You see your own role and everyone with personal records. The CRC, the PI and the CRC lead see all members and roles.
        </p>
      )}
      {task === 'add' && <AddMember study={study} directory={team.directory} onDone={done} onCancel={close} />}
      {task && task !== 'add' && <ChangeRole key={task.id} study={study} member={task} onDone={done} onCancel={close} />}
      {canChange && !task && <button type="button" onClick={() => setTask('add')}>Add member</button>}
      <div className="scroll">
        <table>
          <thead>
            <tr><th>Name</th><th>Role</th><th>Account</th>{canChange && <th>Actions</th>}</tr>
          </thead>
          <tbody>
            {team.members.map((member) => (
              <tr key={member.id}>
                <td>{member.name}</td>
                <td>{member.role ? roleLabels[member.role] : '–'}</td>
                <td>{member.inactive ? <strong>Inactive</strong> : 'Active'}</td>
                {canChange && (
                  <td>
                    {member.id !== userId && member.role !== 'crc' && (
                      <button
                        type="button"
                        className="secondary small"
                        aria-label={`Change role of ${member.name}`}
                        onClick={() => setTask(member)}
                      >
                        Change role
                      </button>
                    )}
                  </td>
                )}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {team.members.some((m) => m.inactive) && (
        <p className="hint">Inactive members have no access. Their required records still count on the board.</p>
      )}
    </section>
  );
}
