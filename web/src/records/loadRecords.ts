// Database access for records with their history and signatures, for the Records and Team
// screens. The database decides who may read, add, supersede or sign; nothing here checks rights.
import { dbMessage } from '../lib/dbMessage';
import { supabase } from '../lib/supabase';
import { loadNames, loadRole, read, type StudyRole } from '../study/loadStudies';

export type RecordClass = 'shared_study' | 'shared_ip' | 'personal';
export type ExcursionState = 'open' | 'closed';
export type SignoffKind = 'owner' | 'delegation_creator' | 'delegation_member' | 'delegation_approver' | 'ip_closure';

export type RecordType = {
  code: string;
  name: string;
  class: RecordClass;
  multi_instance: boolean; // several current records allowed, such as shipment receipts
  needs_signoff: boolean;
};

export type Signoff = { kind: SignoffKind; signer: string; signed_at: string };

export type StudyRecord = {
  id: string;
  record_type: string;
  owner_id: string | null; // personal records only
  version_label: string | null;
  protocol_record_id: string | null;
  effective_on: string | null;
  valid_until: string | null;
  storage_location: string | null;
  state: ExcursionState | null;
  supersedes_id: string | null;
  is_current: boolean;
  created_at: string;
  entered_by: string;
  signoffs: Signoff[]; // valid ones on the current version
};

export type RecordsData = { role: StudyRole | null; types: RecordType[]; records: StudyRecord[] };

type RecordRow = Omit<StudyRecord, 'valid_until' | 'entered_by' | 'signoffs'> & {
  expires_on: string | null;
  created_by: string;
};
type RuleRow = { record_type: string; needs_signoff: boolean; validity_days: number | null };
type SignoffRow = { record_id: string; signer_id: string; kind: SignoffKind; signed_at: string; voided_at: string | null };

export async function loadRecords(studyId: string, userId: string, classes: RecordClass[]): Promise<RecordsData> {
  const [role, types, rules, rows] = await Promise.all([
    loadRole(studyId, userId),
    read<Omit<RecordType, 'needs_signoff'>[]>(
      supabase.from('record_types').select('code, name, class, multi_instance').in('class', classes).order('name'),
    ),
    read<RuleRow[]>(
      supabase.from('validity_rules').select('record_type, needs_signoff, validity_days').eq('study_id', studyId),
    ),
    read<RecordRow[]>(
      supabase
        .from('records')
        .select(
          'id, record_type, owner_id, version_label, protocol_record_id, effective_on, expires_on, storage_location, state, supersedes_id, is_current, created_by, created_at',
        )
        .eq('study_id', studyId)
        .in('record_class', classes)
        .order('created_at', { ascending: false }),
    ),
  ]);

  // Nobody can sign shared study records, and only signatures on the current version count.
  const signable = new Set(types.filter((t) => t.class !== 'shared_study').map((t) => t.code));
  const signoffs = await read<SignoffRow[]>(
    supabase
      .from('signoffs')
      .select('record_id, signer_id, kind, signed_at, voided_at')
      .in('record_id', rows.filter((r) => r.is_current && signable.has(r.record_type)).map((r) => r.id)),
  );
  const nameOf = await loadNames([...rows.map((r) => r.created_by), ...signoffs.map((s) => s.signer_id)]);
  const ruleOf = new Map(rules.map((r) => [r.record_type, r]));

  return {
    role,
    types: types.map((type) => ({ ...type, needs_signoff: ruleOf.get(type.code)?.needs_signoff ?? false })),
    records: rows.map(({ created_by, expires_on, ...row }) => ({
      ...row,
      valid_until: validUntil(row.effective_on, expires_on, ruleOf.get(row.record_type)?.validity_days ?? null),
      entered_by: nameOf(created_by),
      signoffs: signoffs
        .filter((s) => s.record_id === row.id && !s.voided_at)
        .map((s) => ({ kind: s.kind, signer: nameOf(s.signer_id), signed_at: s.signed_at })),
    })),
  };
}

// The last valid day as the board counts it: the earlier of the record's own end date and
// its start plus the study's validity period. Dates are `yyyy-mm-dd`, so they sort as text.
function validUntil(effectiveOn: string | null, expiresOn: string | null, days: number | null): string | null {
  if (!effectiveOn || days === null) return expiresOn;
  const end = new Date(`${effectiveOn}T00:00:00Z`);
  end.setUTCDate(end.getUTCDate() + days);
  const byRule = end.toISOString().slice(0, 10);
  return expiresOn && expiresOn < byRule ? expiresOn : byRule;
}

export type NewRecord = {
  study_id: string;
  record_type: string;
  version_label: string;
  effective_on: string;
  expires_on: string | null;
  storage_location: string;
  protocol_record_id: string | null;
  state: ExcursionState | null;
  supersedes_id: string | null;
  owner_id?: string;
};

const mayChange: Record<RecordClass, string> = {
  shared_study: 'Only the CRC of this study can change study records, and only while it is not archived.',
  shared_ip: 'Only the pharmacist of this study can change IP records, and only while it is not archived.',
  personal: 'Only the CRC of this study can change personal records, and only while it is not archived.',
};

// Saves a record or a new version. Returns a message if it did not work.
export async function saveRecord(record: NewRecord, recordClass: RecordClass): Promise<string | null> {
  const { error } = await supabase.from('records').insert(record);
  return error && dbMessage(error, mayChange[recordClass]);
}

const maySign: Record<SignoffKind, string> = {
  owner: 'Only the owner can sign off a personal record, and only while the study is not archived.',
  delegation_creator: 'Only the CRC of this study can sign as creator, and only while it is not archived.',
  delegation_member: 'Members acknowledge only their own delegation entry, and only while the study is not archived.',
  delegation_approver: 'Only the PI of this study can approve a delegation entry, and only while it is not archived.',
  ip_closure: 'Only the pharmacist of this study can sign IP records, and only while it is not archived.',
};

// Signs a record as the signed-in user. Returns a message if it did not work.
export async function signRecord(recordId: string, kind: SignoffKind): Promise<string | null> {
  const { error } = await supabase.from('signoffs').insert({ record_id: recordId, kind });
  return error && dbMessage(error, maySign[kind]);
}
