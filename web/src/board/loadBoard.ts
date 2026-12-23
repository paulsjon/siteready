// Database access of the readiness board. The database decides which rows come back and who
// may sign or check; nothing here checks rights.
import { dbMessage } from '../lib/dbMessage';
import { supabase } from '../lib/supabase';
import { loadNames, loadRole, read, type Study, type StudyRole, type StudyStatus } from '../study/loadStudies';

export type ItemState = 'missing' | 'outdated' | 'unsigned' | 'open' | 'expiring' | 'ok';

export type Summary = { readiness_pct: number; gap_count: number; critical_gap: boolean };
export type Item = { record: string; person: string | null; tier: number; state: ItemState; lost_weight: number };
export type Signoff = { signer: string; signed_at: string; voided_at: string | null };
export type Check = {
  record_id: string;
  record: string;
  person: string | null;
  own: boolean; // a record of the signed-in user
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

export async function loadBoard(study: Study, userId: string): Promise<BoardData> {
  const [role, types, summary, items, signoffs, checks, rules] = await Promise.all([
    loadRole(study.id, userId),
    read<{ code: string; name: string }[]>(supabase.from('record_types').select('code, name')),
    read<Summary | null>(
      supabase.from('readiness_summary').select('readiness_pct, gap_count, critical_gap').eq('study_id', study.id).maybeSingle(),
    ),
    read<ItemRow[]>(
      supabase.from('readiness_items').select('record_type, owner_id, tier, state, lost_weight').eq('study_id', study.id),
    ),
    read<SignoffRow[]>(
      supabase
        .from('readiness_signoffs')
        .select('signed_by, signed_at, voided_at')
        .eq('study_id', study.id)
        .order('signed_at', { ascending: false }),
    ),
    read<CheckRow[]>(
      supabase
        .from('internal_check_panel')
        .select('record_id, record_type, owner_id, version_label, checked_by, checked_at, note')
        .eq('study_id', study.id),
    ),
    read<{ record_type: string; required_in: StudyStatus[] }[]>(
      supabase.from('validity_rules').select('record_type, required_in').eq('study_id', study.id),
    ),
  ]);

  const latest = signoffs.find((s) => !s.voided_at) ?? signoffs[0];
  const nameOf = await loadNames([
    ...items.map((i) => i.owner_id),
    ...checks.flatMap((c) => [c.owner_id, c.checked_by]),
    latest?.signed_by,
  ]);
  const typeNames = new Map(types.map((t) => [t.code, t.name]));
  const recordOf = (code: string) => typeNames.get(code) ?? code;

  // Return and destruction are one item. If neither exists, the database reports the return;
  // where the study also accepts a destruction certificate, the item says so.
  const destructionCounts = rules.some((r) => r.record_type === 'ip_destruction' && r.required_in.includes(study.status));
  const itemName = ({ record_type, state }: ItemRow) =>
    record_type === 'ip_return' && state === 'missing' && destructionCounts
      ? 'IP return or destruction'
      : recordOf(record_type);

  return {
    role,
    summary,
    items: items.map((row) => ({
      record: itemName(row),
      person: row.owner_id && nameOf(row.owner_id),
      tier: row.tier,
      state: row.state,
      lost_weight: row.lost_weight,
    })),
    signoff: latest ? { signer: nameOf(latest.signed_by), signed_at: latest.signed_at, voided_at: latest.voided_at } : null,
    checks: checks.map(({ record_type, owner_id, checked_by, ...check }) => ({
      ...check,
      record: recordOf(record_type),
      person: owner_id && nameOf(owner_id),
      own: owner_id === userId,
      checker: checked_by && nameOf(checked_by),
    })),
  };
}

// Signs study readiness as the signed-in user. Returns a message if it did not work.
export async function signReadiness(studyId: string): Promise<string | null> {
  const { error } = await supabase.from('readiness_signoffs').insert({ study_id: studyId });
  return error && dbMessage(error, 'Only the PI of this study can sign, and only while it is not archived.');
}

// Records an internal check as the signed-in user. Returns a message if it did not work.
export async function markChecked(recordId: string, note: string, role: StudyRole | null): Promise<string | null> {
  const { error } = await supabase.from('internal_checks').insert({ record_id: recordId, note: note.trim() || null });
  return (
    error &&
    dbMessage(
      error,
      role === 'site_qm'
        ? "The site QM checks only the site monitor's records, and only while the study is not archived."
        : 'Only the site monitor and the site QM record checks, never on their own records and only while the study is not archived.',
    )
  );
}
