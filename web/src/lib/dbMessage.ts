// Turns a refusal by the database into a sentence for the user. The raw text is never shown.
// Constraint names and exception texts come from supabase/migrations.
const newer = 'Someone has saved a newer version of this record in the meantime. Reload the page to see it.';

const rules: Record<string, [fragment: string, message: string][]> = {
  '23514': [
    ['records_dates_in_order', 'The end date is before the start date.'],
    ['records_protocol_link', 'An ethics approval needs the protocol version it covers; other study and IP records have none.'],
    ['protocol link must point', 'The protocol version must be a protocol of this study.'],
    ['records_state', 'An excursion must be open or closed; other records have no such state.'],
    ['current version', newer],
    ['does not fit', 'This record cannot be signed in this way.'],
  ],
  '23505': [
    ['records_one_current_idx', 'There is already a current record of this type. Reload the page and use New version.'],
    ['readiness_signoffs_one_active_idx', 'You have already signed the readiness of this study.'],
    ['signoffs_one_active_idx', 'You have already signed this record.'],
  ],
};

// `notAllowed` says who may do this; only the caller knows what was tried.
export function dbMessage(error: { code: string; message: string }, notAllowed: string): string {
  if (error.code === '42501') return `The database refused this. ${notAllowed}`;
  const known = rules[error.code]?.find(([fragment]) => error.message.includes(fragment));
  if (known) return known[1];
  if (error.code === '23514') return 'The database refused this, because it breaks a data rule.';
  if (error.code === '23505') return 'This already exists.';
  return 'This was not saved. Try again in a moment.';
}
