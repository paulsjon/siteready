// Database access of the Team screen: members, their personal records and the study settings.
// The database decides which rows come back and what may change; nothing here checks rights.
import { updateMessage, dbMessage } from '../lib/dbMessage';
import { supabase } from '../lib/supabase';
import { loadRecords, type RecordClass, type RecordsData } from '../records/loadRecords';
import { read, type StudyRole, type StudyStatus } from '../study/loadStudies';

export type Person = { id: string; name: string };
export type Member = Person & {
  role: StudyRole | null; // null: this user may not read the role
  inactive: boolean;
};
export type Rule = {
  record_type: string;
  name: string;
  class: RecordClass;
  tier: number;
  validity_days: number | null;
  required_in: StudyStatus[];
  needs_signoff: boolean;
};

export type TeamData = {
  records: RecordsData; // personal records, and the protocols that trainings link to
  members: Member[];
  directory: Person[]; // active users who can be added; useful to a CRC only
  rules: Rule[];
};

type ProfileRow = { id: string; display_name: string; status: 'pending' | 'active' };

export async function loadTeam(studyId: string, userId: string): Promise<TeamData> {
  const [records, memberships, profiles, types, rules] = await Promise.all([
    loadRecords(studyId, userId, ['personal', 'shared_study']),
    read<{ user_id: string; role: StudyRole }[]>(
      supabase.from('memberships').select('user_id, role').eq('study_id', studyId),
    ),
    read<ProfileRow[]>(supabase.from('profiles').select('id, display_name, status').order('display_name')),
    read<{ code: string; name: string; class: RecordClass }[]>(
      supabase.from('record_types').select('code, name, class').order('name'),
    ),
    read<Omit<Rule, 'name' | 'class'>[]>(
      supabase
        .from('validity_rules')
        .select('record_type, tier, validity_days, required_in, needs_signoff')
        .eq('study_id', studyId),
    ),
  ]);

  // Most roles read only their own membership; the others are known from their records.
  const roles = new Map<string, StudyRole | null>(memberships.map((m) => [m.user_id, m.role]));
  for (const { owner_id } of records.records) if (owner_id && !roles.has(owner_id)) roles.set(owner_id, null);
  const profileOf = new Map(profiles.map((p) => [p.id, p]));

  return {
    records,
    members: [...roles]
      .map(([id, role]) => {
        const profile = profileOf.get(id);
        return {
          id,
          name: profile?.display_name ?? 'Name not available',
          role,
          inactive: profile !== undefined && profile.status !== 'active',
        };
      })
      .sort((a, b) => a.name.localeCompare(b.name)),
    directory: profiles
      .filter((p) => p.status === 'active' && !roles.has(p.id))
      .map((p) => ({ id: p.id, name: p.display_name })),
    rules: types.flatMap((type) => {
      const rule = rules.find((r) => r.record_type === type.code);
      return rule ? [{ ...rule, name: type.name, class: type.class }] : [];
    }),
  };
}

// Each of these returns a message if it did not work.

export async function addMember(studyId: string, userId: string, role: StudyRole): Promise<string | null> {
  const { error } = await supabase.from('memberships').insert({ study_id: studyId, user_id: userId, role });
  return error && dbMessage(error, 'Only the CRC of this study adds members, and only while it is not archived.');
}

export function changeRole(studyId: string, userId: string, role: StudyRole): Promise<string | null> {
  return updateMessage(
    supabase.from('memberships').update({ role }).eq('study_id', studyId).eq('user_id', userId).select('user_id'),
    "Only the CRC of this study changes roles, never their own or another CRC's, and only while it is not archived.",
  );
}

export type RuleValues = Pick<Rule, 'tier' | 'validity_days' | 'required_in' | 'needs_signoff'>;

export function saveRule(studyId: string, recordType: string, values: RuleValues): Promise<string | null> {
  return updateMessage(
    supabase.from('validity_rules').update(values).eq('study_id', studyId).eq('record_type', recordType).select('record_type'),
    'Only the CRC of this study changes its rules, and only while it is not archived.',
  );
}

export function changeStatus(studyId: string, status: StudyStatus): Promise<string | null> {
  return updateMessage(
    supabase.from('studies').update({ status }).eq('id', studyId).select('id'),
    'Only the CRC of this study changes its status, and an archived study stays archived.',
  );
}
