import { RecordList } from '../records/RecordList';
import { SignRecord } from '../records/SignRecord';
import type { Study } from '../study/loadStudies';
import { DelegationSignoffs } from './DelegationSignoffs';
import type { Member, TeamData } from './loadTeam';

type Props = { study: Study; userId: string; team: TeamData; reload: () => Promise<boolean> };

// Personal records, one list per member.
export function PersonalRecords({ study, userId, team: { members, records }, reload }: Props) {
  const archived = study.status === 'archived';

  // The sponsor CRA has no personal records, and a site QM need not have any.
  const isListed = (member: Member) =>
    records.records.some((r) => r.owner_id === member.id) ||
    (member.role !== null &&
      member.role !== 'sponsor_cra' &&
      (member.role !== 'site_qm' || (records.role === 'crc' && !archived)));

  return members.filter(isListed).map((member) => (
    <RecordList
      key={member.id}
      title={`Personal records of ${member.name}`}
      recordClass="personal"
      ownerId={member.id}
      study={study}
      data={records}
      reload={reload}
      signature={(type, record) => {
        const isOwner = member.id === userId;
        if (type.code === 'delegation_entry') {
          return (
            <DelegationSignoffs
              record={record}
              name={type.name}
              role={records.role}
              isOwner={isOwner}
              archived={archived}
              reload={reload}
            />
          );
        }
        return (
          type.needs_signoff && (
            <SignRecord record={record} name={type.name} kind="owner" canSign={isOwner && !archived} reload={reload} />
          )
        );
      }}
    />
  ));
}
