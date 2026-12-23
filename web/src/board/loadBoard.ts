// All database access of the readiness board. The database decides which rows come back and
// who may sign; nothing here checks rights.
import { supabase } from '../lib/supabase';

export type StudyStatus = 'feasibility' | 'start_up' | 'active' | 'close_out' | 'archived';
export type StudyRole = 'crc' | 'pi' | 'study_staff' | 'pharmacist' | 'site_monitor' | 'site_qm' | 'sponsor_cra';
export type ItemState = 'missing' | 'outdated' | 'unsigned' | 'open' | 'expiring' | 'ok';

export type Study = { id: string; code: string; title: string; status: StudyStatus };
export type Summary = { readiness_pct: number; gap_count: number; critical_gap: boolean };
export type Item = { record: string; person: string | null; tier: number; state: ItemState; lost_weight: number };
export type Signoff = { signer: string; signed_at: string; voided_at: string | null };
export type Check = {
  record_id: string;
  record: string;
  person: string | null;
  version_label: string | null;
  checker: string | null;
  checked_at: string | null;
  note: string | null;
};

export type BoardData = {
  role: StudyRole | null; // null: the CRC lead, who reads studies without being a member
  summary: Summary | null; // null: nothing is required, as in an archived study
  items: Item[];
  signoff: Signoff | null; // the latest one, possibly void
  checks: Check[]; // empty for everyone who may not see internal checks
};

async function read<T>(query: PromiseLike<{ data: unknown; error: unknown }>): Promise<T> {
  const { data, error } = await query;
  if (error) throw error;
  return data as T;
}

export function loadStudies() {
  return read<Study[]>(supabase.from('studies').select('id, code, title, status').order('code'));
}

type ItemRow = { record_type: string; owner_id: string | null; tier: number; state: ItemState; lost_weight: number };
type SignoffRow = { signed_by: string; signed_at: string; voided_at: string | null };
type CheckRow = {
  record_id: string;
  record_type: string;
  owner_id: string | null;
  version_label: string | null;
  checked_by: string | null;
  checked_at: string | null;
  note: string | null;
};

export async function loadBoard(studyId: string, userId: string): Promise<BoardData> {
  const [membership, types, summary, items, signoffs, checks] = await Promise.all([
    read<{ role: StudyRole } | null>(
      supabase.from('memberships').select('role').eq('study_id', studyId).eq('user_id', userId).maybeSingle(),
    ),
    read<{ code: string; name: string }[]>(supabase.from('record_types').select('code, name')),
    read<Summary | null>(
      supabase.from('readiness_summary').select('readiness_pct, gap_count, critical_gap').eq('study_id', studyId).maybeSingle(),
    ),
    read<ItemRow[]>(
      supabase.from('readiness_items').select('record_type, owner_id, tier, state, lost_weight').eq('study_id', studyId),
    ),
    read<SignoffRow[]>(
      supabase
        .from('readiness_signoffs')
        .select('signed_by, signed_at, voided_at')
        .eq('study_id', studyId)
        .order('signed_at', { ascending: false }),
    ),
    read<CheckRow[]>(
      supabase
        .from('internal_check_panel')
        .select('record_id, record_type, owner_id, version_label, checked_by, checked_at, note')
        .eq('study_id', studyId),
    ),
  ]);

  const latest = signoffs.find((s) => !s.voided_at) ?? signoffs[0];
  const ids = [...items.map((i) => i.owner_id), ...checks.flatMap((c) => [c.owner_id, c.checked_by]), latest?.signed_by];
  const people = await read<{ id: string; display_name: string }[]>(
    supabase
      .from('profiles')
      .select('id, display_name')
      .in('id', [...new Set(ids.filter((id) => id != null))]),
  );

  const names = new Map(people.map((p) => [p.id, p.display_name]));
  const typeNames = new Map(types.map((t) => [t.code, t.name]));
  const nameOf = (id: string) => names.get(id) ?? 'Name not available';
  const recordOf = (code: string) => typeNames.get(code) ?? code;

  return {
    role: membership?.role ?? null,
    summary,
    items: items.map(({ record_type, owner_id, ...item }) => ({
      ...item,
      record: recordOf(record_type),
      person: owner_id && nameOf(owner_id),
    })),
    signoff: latest ? { signer: nameOf(latest.signed_by), signed_at: latest.signed_at, voided_at: latest.voided_at } : null,
    checks: checks.map(({ record_type, owner_id, checked_by, ...check }) => ({
      ...check,
      record: recordOf(record_type),
      person: owner_id && nameOf(owner_id),
      checker: checked_by && nameOf(checked_by),
    })),
  };
}

// Signs study readiness as the signed-in user. Returns a message if it did not work.
export async function signReadiness(studyId: string): Promise<string | null> {
  const { error } = await supabase.from('readiness_signoffs').insert({ study_id: studyId });
  if (!error) return null;
  if (error.code === '42501') {
    return 'The database refused the signature. Only the PI of this study can sign, and only while it is not archived.';
  }
  if (error.code === '23505') return 'You have already signed the readiness of this study.';
  return 'The signature was not saved. Try again in a moment.';
}
