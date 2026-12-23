// Turns a refusal by the database into a sentence for the user. The raw text is never shown.
// Constraint names and exception texts come from supabase/migrations.
const newer = 'Someone has saved a newer version of this record in the meantime. Reload the page to see it.';
const notSaved = 'This was not saved. Try again in a moment.';

const rules: Record<string, [fragment: string, message: string][]> = {
  '23514': [
    ['records_dates_in_order', 'The end date is before the start date.'],
    ['records_protocol_link', 'An ethics approval or protocol training needs the protocol version it covers; other records have none.'],
    ['protocol link must point', 'The protocol version must be a protocol of this study.'],
    ['records_state', 'An excursion must be open or closed; other records have no such state.'],
    ['current version', newer],
    ['does not fit', 'This record cannot be signed in this way.'],
    ['CRC must sign', 'The CRC signs the delegation entry first.'],
    ['member must acknowledge', 'The member signs the delegation entry before the PI approves it.'],
    ['owner of a personal record', 'Only site members of the study have personal records, not the sponsor CRA.'],
    ['study status cannot change', 'The study status only moves forward, one step at a time. Reload the page to see the current status.'],
    ['cannot need a sign-off', 'Study records cannot need a sign-off, because nobody can sign them.'],
  ],
  '23505': [
    ['records_one_current_idx', 'There is already a current record of this type. Reload the page and use New version.'],
    ['readiness_signoffs_one_active_idx', 'You have already signed the readiness of this study.'],
    ['signoffs_one_active_idx', 'You have already signed this record.'],
    ['memberships_study_id_user_id_key', 'This person is already a member of this study.'],
    ['studies_code_key', 'There is already a study with this code.'],
  ],
};

// `notAllowed` says who may do this; only the caller knows what was tried.
export function dbMessage(error: { code: string; message: string }, notAllowed: string): string {
  if (error.code === '42501') return `The database refused this. ${notAllowed}`;
  const known = rules[error.code]?.find(([fragment]) => error.message.includes(fragment));
  if (known) return known[1];
  if (error.code === '23514') return 'The database refused this, because it breaks a data rule.';
  if (error.code === '23505') return 'This already exists.';
  return notSaved;
}

type Update = PromiseLike<{ data: unknown[] | null; error: { code: string; message: string } | null }>;

// Result of an update with `select`: an update that reaches no row gives no error, but it
// has changed nothing either. Returns a message if it did not work.
export async function updateMessage(update: Update, notAllowed: string): Promise<string | null> {
  const { data, error } = await update;
  if (error) return dbMessage(error, notAllowed);
  return data?.length ? null : notSaved;
}
