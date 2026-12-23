// Database access of the Admin screen. The database lets only the CRC lead approve users,
// create studies and assign CRCs; nothing here checks rights.
import { dbMessage, updateMessage } from '../lib/dbMessage';
import { supabase } from '../lib/supabase';
import { read, type Study, type StudyRole } from '../study/loadStudies';

export type PendingUser = { id: string; display_name: string; email: string; created_at: string };
export type Person = { id: string; name: string };
export type StudyRow = Study & { crcs: string[]; memberIds: string[] };

export type AdminData = {
  pending: PendingUser[];
  people: Person[]; // active users the CRC lead can assign, so not the CRC lead
  studies: StudyRow[];
};

export async function loadAdmin(userId: string): Promise<AdminData> {
  const [pending, profiles, studies, memberships] = await Promise.all([
    // The only place where the app reads email addresses: pending users, for the CRC lead.
    read<PendingUser[]>(supabase.rpc('pending_users')),
    read<{ id: string; display_name: string; status: 'pending' | 'active' }[]>(
      supabase.from('profiles').select('id, display_name, status').order('display_name'),
    ),
    read<Study[]>(supabase.from('studies').select('id, code, title, status').order('code')),
    read<{ study_id: string; user_id: string; role: StudyRole }[]>(
      supabase.from('memberships').select('study_id, user_id, role'),
    ),
  ]);
  const names = new Map(profiles.map((p) => [p.id, p.display_name]));

  return {
    pending,
    people: profiles
      .filter((p) => p.status === 'active' && p.id !== userId)
      .map((p) => ({ id: p.id, name: p.display_name })),
    studies: studies.map((study) => {
      const members = memberships.filter((m) => m.study_id === study.id);
      return {
        ...study,
        crcs: members.filter((m) => m.role === 'crc').map((m) => names.get(m.user_id) ?? 'Name not available'),
        memberIds: members.map((m) => m.user_id),
      };
    }),
  };
}

// Returns a message if it did not work.
export function approveUser(id: string): Promise<string | null> {
  return updateMessage(
    supabase.from('profiles').update({ status: 'active' }).eq('id', id).select('id'),
    'Only the CRC lead approves users.',
  );
}

// Returns the id of the new study, or a message if it did not work.
export async function createStudy(code: string, title: string): Promise<{ id: string } | { problem: string }> {
  const { data, error } = await supabase.from('studies').insert({ code, title }).select('id').single<{ id: string }>();
  return error ? { problem: dbMessage(error, 'Only the CRC lead creates studies.') } : { id: data.id };
}

// Returns a message if it did not work.
export async function assignCrc(studyId: string, userId: string): Promise<string | null> {
  const { error } = await supabase.from('memberships').insert({ study_id: studyId, user_id: userId, role: 'crc' });
  return (
    error && dbMessage(error, 'Only the CRC lead assigns a CRC, never themselves and only while the study is not archived.')
  );
}
