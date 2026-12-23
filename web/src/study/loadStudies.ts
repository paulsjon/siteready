// Queries that every study screen needs. The database decides which rows come back.
import { supabase } from '../lib/supabase';

export type StudyStatus = 'feasibility' | 'start_up' | 'active' | 'close_out' | 'archived';
export type StudyRole = 'crc' | 'pi' | 'study_staff' | 'pharmacist' | 'site_monitor' | 'site_qm' | 'sponsor_cra';
export type Study = { id: string; code: string; title: string; status: StudyStatus };

export async function read<T>(query: PromiseLike<{ data: unknown; error: unknown }>): Promise<T> {
  const { data, error } = await query;
  if (error) throw error;
  return data as T;
}

export function loadStudies() {
  return read<Study[]>(supabase.from('studies').select('id, code, title, status').order('code'));
}

// Null: the CRC lead, who reads studies without being a member.
export async function loadRole(studyId: string, userId: string): Promise<StudyRole | null> {
  const membership = await read<{ role: StudyRole } | null>(
    supabase.from('memberships').select('role').eq('study_id', studyId).eq('user_id', userId).maybeSingle(),
  );
  return membership?.role ?? null;
}

// Returns a function that gives the name for an id, or a text if it cannot be read.
export async function loadNames(ids: (string | null | undefined)[]): Promise<(id: string) => string> {
  const people = await read<{ id: string; display_name: string }[]>(
    supabase
      .from('profiles')
      .select('id, display_name')
      .in('id', [...new Set(ids.filter((id) => id != null))]),
  );
  const names = new Map(people.map((p) => [p.id, p.display_name]));
  return (id) => names.get(id) ?? 'Name not available';
}
