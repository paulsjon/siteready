import { dateLabel } from '../board/labels';
import type { SignoffKind, StudyRecord } from '../records/loadRecords';
import { SignButton } from '../records/SignRecord';
import type { StudyRole } from '../study/loadStudies';

type Props = {
  record: StudyRecord;
  name: string;
  role: StudyRole | null;
  isOwner: boolean;
  archived: boolean;
  reload: () => Promise<boolean>;
};

// The three signatures of a delegation-log entry, in their order: CRC, member, PI. Only the
// next one can be given; the database enforces the order and the person.
export function DelegationSignoffs({ record, name, role, isOwner, archived, reload }: Props) {
  const steps: { kind: SignoffKind; who: string; waitsFor: string; label: string; mine: boolean }[] = [
    { kind: 'delegation_creator', who: 'CRC', waitsFor: 'the CRC', label: 'Sign as CRC', mine: role === 'crc' },
    { kind: 'delegation_member', who: 'Member', waitsFor: 'the member', label: 'Acknowledge', mine: isOwner },
    { kind: 'delegation_approver', who: 'PI', waitsFor: 'the PI', label: 'Approve', mine: role === 'pi' },
  ];
  const signoffOf = (kind: SignoffKind) => record.signoffs.find((s) => s.kind === kind);
  const next = steps.find((step) => !signoffOf(step.kind));

  return (
    <>
      <ul className="plain">
        {steps.map((step) => {
          const signoff = signoffOf(step.kind);
          return (
            <li key={step.kind}>
              {signoff
                ? `${step.who}: signed by ${signoff.signer} on ${dateLabel(signoff.signed_at)}`
                : `${step.who}: ${step === next ? 'not signed yet' : `waiting for ${next!.waitsFor}`}`}
            </li>
          );
        })}
      </ul>
      {next?.mine && !archived && (
        <SignButton key={next.kind} record={record} name={name} kind={next.kind} label={next.label} reload={reload} />
      )}
    </>
  );
}
