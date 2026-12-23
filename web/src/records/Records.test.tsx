// AC3, AC5 and AC8 seen from the Records screen (docs/spec.md). These tests check what the
// app shows and sends; who may read or change what is proven in supabase/tests.
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MemoryRouter } from 'react-router';
import { afterEach, beforeEach, expect, test, vi } from 'vitest';
import { App } from '../App';
import { fake, resetFake } from '../test/fakeSupabase';

vi.mock('../lib/supabase', async () => ({ supabase: (await import('../test/fakeSupabase')).supabase }));

// Ids start with `id-`, so a test can tell if one is shown.
const people = {
  crc: 'Tobias Renner',
  pi: 'Dr Helena Voss',
  study_staff: 'Ines Calder',
  pharmacist: 'Rupert Haldane',
  site_monitor: 'Lena Ostrowski',
  site_qm: 'Felix Amberg',
  sponsor_cra: 'Priya Talwar',
};
type Role = keyof typeof people;

const record = (id: string, record_type: string, version_label: string, more: Record<string, unknown> = {}) => ({
  id, study_id: 'id-a', record_type, version_label,
  record_class: record_type.startsWith('ip_') ? 'shared_ip' : 'shared_study',
  owner_id: null, protocol_record_id: null, effective_on: '2026-06-01', expires_on: null,
  storage_location: 'Binder 1 (fictional)', state: null, supersedes_id: null, is_current: true,
  created_by: record_type.startsWith('ip_') ? 'id-pharmacist' : 'id-crc', created_at: '2026-06-02T08:00:00Z',
  ...more,
});

// Signs a member of study A in and opens the Records screen.
async function openRecords(role: Role, prepare: () => void = () => {}) {
  cleanup();
  fake.userId = `id-${role}`;
  fake.tables = {
    profiles: Object.entries(people).map(([handle, display_name]) => ({
      id: `id-${handle}`, display_name, status: 'active', is_crc_lead: false,
    })),
    studies: [{ id: 'id-a', code: 'NB-A', title: 'Study A (fictional)', status: 'active' }],
    memberships: [{ study_id: 'id-a', user_id: `id-${role}`, role }],
    record_types: [
      { code: 'protocol', name: 'Protocol and amendments', class: 'shared_study', multi_instance: false },
      { code: 'ethics_approval', name: 'Ethics approval', class: 'shared_study', multi_instance: false },
      { code: 'contract', name: 'Contract', class: 'shared_study', multi_instance: false },
      { code: 'cv', name: 'Curriculum vitae', class: 'personal', multi_instance: false },
      { code: 'ip_storage_log', name: 'IP storage log', class: 'shared_ip', multi_instance: false },
      { code: 'ip_shipment_receipt', name: 'IP shipment receipt', class: 'shared_ip', multi_instance: true },
      { code: 'ip_excursion', name: 'IP temperature excursion', class: 'shared_ip', multi_instance: true },
    ],
    validity_rules: [
      { study_id: 'id-a', record_type: 'ip_storage_log', needs_signoff: false, validity_days: null },
    ],
    records: [
      record('id-p2', 'protocol', 'v2', { is_current: false }),
      record('id-p3', 'protocol', 'v3', { supersedes_id: 'id-p2', effective_on: '2026-12-01' }),
      record('id-storage', 'ip_storage_log', 'log-1'),
      record('id-receipt', 'ip_shipment_receipt', 'shipment-1'),
      record('id-excursion', 'ip_excursion', 'excursion-1', { state: 'open' }),
    ],
    signoffs: [],
  };
  prepare();
  render(
    <MemoryRouter initialEntries={['/records']}>
      <App />
    </MemoryRouter>,
  );
  await screen.findByRole('region', { name: 'Study records' });
}

const region = (name: string) => screen.getByRole('region', { name });
const row = (name: RegExp) => screen.findByRole('row', { name });
const changeButtons = (inside: HTMLElement) =>
  within(inside).queryAllByRole('button', { name: /^(Add record|New version|Close excursion|Reopen|Sign (?!out))/ });

// Saves like the database: the new row is current, the version it supersedes is not.
function acceptInserts() {
  fake.onInsert.mockImplementation((table, sent) => {
    for (const old of fake.tables[table]!) if (old.id === sent.supersedes_id) old.is_current = false;
    fake.tables[table]!.push({ ...record('id-new', String(sent.record_type), ''), ...sent });
    return null;
  });
}

beforeEach(resetFake);
afterEach(cleanup);

test('AC3 records: CRC adds a study record and sees no form for IP records', async () => {
  const user = userEvent.setup();
  await openRecords('crc');
  acceptInserts();
  expect(changeButtons(region('IP records'))).toHaveLength(0);

  const study = region('Study records');
  await user.click(within(study).getByRole('button', { name: 'Add record' }));
  // Only types that can take another record are offered: there is a current protocol.
  const type = within(study).getByLabelText('Type');
  expect(within(type).getAllByRole('option').map((o) => o.textContent)).toEqual(['Contract', 'Ethics approval']);
  await user.selectOptions(type, 'Contract');
  await user.type(within(study).getByLabelText('Version'), ' v1 ');
  await user.type(within(study).getByLabelText('Valid from'), '2026-12-10');
  await user.type(within(study).getByLabelText('Valid until (optional)'), '2026-12-09');
  await user.type(within(study).getByLabelText('Storage location'), 'Binder 5 (fictional)');

  // An end before the start is stopped in the form.
  await user.click(within(study).getByRole('button', { name: 'Save' }));
  expect(within(study).getByRole('alert').textContent).toContain('before');
  expect(fake.onInsert).not.toHaveBeenCalled();

  await user.clear(within(study).getByLabelText('Valid until (optional)'));
  await user.type(within(study).getByLabelText('Valid until (optional)'), '2027-12-09');
  await user.click(within(study).getByRole('button', { name: 'Save' }));

  const saved = await row(/Contract.*v1/);
  expect(saved.textContent).toContain('10 Dec 2026');
  expect(saved.textContent).toContain('9 Dec 2027');
  expect(saved.textContent).toContain('Binder 5 (fictional)');
  expect(fake.onInsert).toHaveBeenCalledExactlyOnceWith('records', {
    study_id: 'id-a', record_type: 'contract', version_label: 'v1', effective_on: '2026-12-10', expires_on: '2027-12-09',
    storage_location: 'Binder 5 (fictional)', protocol_record_id: null, state: null, supersedes_id: null,
  });
  expect(within(study).queryByRole('button', { name: 'Save' })).toBeNull();
});

test('AC3 records: pharmacist adds an IP record and sees no form for study records', async () => {
  const user = userEvent.setup();
  await openRecords('pharmacist');
  acceptInserts();
  expect(changeButtons(region('Study records'))).toHaveLength(0);

  // A second receipt is possible, a second storage log is not.
  const ip = region('IP records');
  await user.click(within(ip).getByRole('button', { name: 'Add record' }));
  const type = within(ip).getByLabelText('Type');
  expect(within(type).getAllByRole('option').map((o) => o.textContent)).toEqual(['IP shipment receipt', 'IP temperature excursion']);
  await user.type(within(ip).getByLabelText('Version'), 'shipment-2');
  await user.type(within(ip).getByLabelText('Date'), '2026-12-20');
  await user.type(within(ip).getByLabelText('Storage location'), 'Pharmacy file (fictional)');
  await user.click(within(ip).getByRole('button', { name: 'Save' }));

  expect(await row(/IP shipment receipt.*shipment-2/)).toBeTruthy();
  expect(await row(/IP shipment receipt.*shipment-1/)).toBeTruthy();
  expect(fake.onInsert.mock.calls[0]![1]).toMatchObject({ record_type: 'ip_shipment_receipt', state: null, supersedes_id: null });

  // A new excursion starts as open.
  await user.click(within(ip).getByRole('button', { name: 'Add record' }));
  await user.selectOptions(within(ip).getByLabelText('Type'), 'IP temperature excursion');
  await user.type(within(ip).getByLabelText('Version'), 'excursion-2');
  await user.type(within(ip).getByLabelText('Date'), '2026-12-21');
  await user.type(within(ip).getByLabelText('Storage location'), 'Pharmacy file (fictional)');
  await user.click(within(ip).getByRole('button', { name: 'Save' }));
  expect((await row(/excursion-2/)).textContent).toContain('Open');
  expect(fake.onInsert.mock.calls[1]![1]).toMatchObject({ record_type: 'ip_excursion', state: 'open' });
});

test('AC3 records: PI, study staff, site monitor, site QM and CRA see the records but no forms', async () => {
  for (const role of ['pi', 'study_staff', 'site_monitor', 'site_qm', 'sponsor_cra'] as const) {
    await openRecords(role);
    expect((await row(/Protocol and amendments.*v3/)).textContent).toContain('Binder 1 (fictional)');
    expect((await row(/Contract/)).textContent).toContain('No record yet');
    expect((await row(/excursion-1/)).textContent).toContain('Open');
    expect(changeButtons(document.body), role).toHaveLength(0);
    expect(document.body.textContent).not.toContain('id-');
    // Personal records have their own screen.
    expect(screen.queryByText('Curriculum vitae')).toBeNull();
  }
});

test('AC3 records: an ethics approval is saved with the chosen protocol version', async () => {
  const user = userEvent.setup();
  await openRecords('crc');
  acceptInserts();
  const study = region('Study records');
  await user.click(within(study).getByRole('button', { name: 'Add record' }));
  await user.selectOptions(within(study).getByLabelText('Type'), 'Ethics approval');

  const protocol = within(study).getByLabelText<HTMLSelectElement>('Protocol version covered');
  expect(within(protocol).getAllByRole('option').map((o) => o.textContent)).toEqual(['v3 (current)', 'v2']);
  expect(protocol.value).toBe('id-p3');
  expect(within(study).queryByText(/count as outdated/)).toBeNull();
  await user.selectOptions(protocol, 'v2');
  expect(within(study).getByText(/count as outdated/)).toBeTruthy();

  await user.type(within(study).getByLabelText('Version'), 'approval-1');
  await user.type(within(study).getByLabelText('Valid from'), '2026-12-10');
  await user.type(within(study).getByLabelText('Storage location'), 'Binder 3 (fictional)');
  await user.click(within(study).getByRole('button', { name: 'Save' }));

  expect((await row(/Ethics approval.*approval-1/)).textContent).toContain('Covers protocol v2 (no longer current)');
  expect(fake.onInsert.mock.calls[0]![1]).toMatchObject({ record_type: 'ethics_approval', protocol_record_id: 'id-p2' });
});

test('AC3 records: refusals by the database are shown as readable messages', async () => {
  const user = userEvent.setup();
  await openRecords('crc');
  const study = region('Study records');
  await user.click(within(study).getByRole('button', { name: 'Add record' }));
  await user.type(within(study).getByLabelText('Version'), 'v1');
  await user.type(within(study).getByLabelText('Valid from'), '2026-12-10');
  await user.type(within(study).getByLabelText('Storage location'), 'Binder 5 (fictional)');

  const check = (name: string) => `new row for relation "records" violates check constraint "${name}"`;
  const refusals: [string, string, RegExp][] = [
    ['42501', 'new row violates row-level security policy for table "records"', /Only the CRC of this study/],
    ['23514', check('records_dates_in_order'), /end date is before/],
    ['23514', check('records_protocol_link'), /protocol version/],
    ['23514', 'the protocol link must point to a protocol of the same study', /protocol of this study/],
    ['23514', check('records_state'), /open or closed/],
    ['23514', 'only the current version of a record can be superseded', /newer version/],
    ['23505', 'duplicate key value violates unique constraint "records_one_current_idx"', /already a current record/],
    ['', 'TypeError: Failed to fetch', /not saved/],
  ];
  for (const [code, message, shown] of refusals) {
    fake.onInsert.mockReturnValueOnce({ code, message });
    await user.click(within(study).getByRole('button', { name: 'Save' }));
    const alert = await within(study).findByText(shown);
    expect(alert.getAttribute('role')).toBe('alert');
    expect(alert.textContent).not.toMatch(/violates|superseded|TypeError/);
  }
  // The input is kept, so nothing has to be typed again.
  expect(within(study).getByLabelText<HTMLInputElement>('Version').value).toBe('v1');
});

test('AC3 versions: a new version replaces the current one, the old one is in the history', async () => {
  const user = userEvent.setup();
  await openRecords('crc');
  acceptInserts();
  const study = region('Study records');
  await user.click(within(await row(/Protocol.*v3/)).getByRole('button', { name: /New version/ }));

  expect(within(study).queryByLabelText('Type')).toBeNull();
  expect(within(study).getByLabelText<HTMLInputElement>('Version').value).toBe('');
  expect(within(study).getByLabelText<HTMLInputElement>('Storage location').value).toBe('Binder 1 (fictional)');
  expect(within(study).getByText(/ethics approval and the protocol trainings/)).toBeTruthy();
  await user.type(within(study).getByLabelText('Version'), 'v4');
  await user.type(within(study).getByLabelText('Valid from'), '2026-12-23');
  await user.click(within(study).getByRole('button', { name: 'Save' }));

  const current = await row(/Protocol.*v4/);
  expect(fake.onInsert.mock.calls[0]![1]).toMatchObject({ record_type: 'protocol', supersedes_id: 'id-p3' });
  expect(within(study).queryByText(/v3/)).toBeNull();

  await user.click(within(current).getByRole('button', { name: /Show history/ }));
  const history = within(study).getByRole('list', { name: /Earlier versions/ });
  const entries = within(history).getAllByRole('listitem').map((entry) => entry.textContent);
  expect(entries).toHaveLength(2);
  expect(entries[0]).toContain('v3');
  expect(entries[0]).toContain('Tobias Renner');
  expect(entries[0]).toContain('2 Jun 2026');
  expect(entries[1]).toContain('v2');
});

test('AC3 versions: pharmacist closes an open excursion with a new version', async () => {
  const user = userEvent.setup();
  await openRecords('pharmacist');
  acceptInserts();
  const ip = region('IP records');
  await user.click(within(await row(/excursion-1/)).getByRole('button', { name: /Close excursion/ }));
  await user.type(within(ip).getByLabelText('Version'), 'excursion-1 closed');
  await user.type(within(ip).getByLabelText('Date'), '2026-12-23');
  await user.click(within(ip).getByRole('button', { name: 'Save' }));

  const closed = await row(/excursion-1 closed/);
  expect(closed.textContent).toContain('Closed');
  expect(within(closed).getByRole('button', { name: /Reopen/ })).toBeTruthy();
  expect(fake.onInsert.mock.calls[0]![1]).toMatchObject({ state: 'closed', supersedes_id: 'id-excursion' });
});

test('AC3 records: the chosen study stays selected between Board and Records', async () => {
  const user = userEvent.setup();
  await openRecords('crc', () => {
    fake.tables.studies!.push({ id: 'id-b', code: 'NB-B', title: 'Study B (fictional)', status: 'start_up' });
  });
  await user.selectOptions(screen.getByLabelText('Study'), 'NB-B – Study B (fictional)');
  await user.click(screen.getByRole('link', { name: 'Board' }));

  expect(await screen.findByText('Study status: Start-up')).toBeTruthy();
  expect(screen.getByLabelText<HTMLSelectElement>('Study').value).toBe('NB-B');
});

test('AC5: pharmacist can sign an IP record only where a sign-off is required', async () => {
  const user = userEvent.setup();
  const required = () => {
    fake.tables.validity_rules![0]!.needs_signoff = true;
  };
  await openRecords('pharmacist');
  expect(screen.queryByRole('button', { name: /^Sign (?!out)/ })).toBeNull();

  // Required, but only the pharmacist gets the button.
  await openRecords('crc', required);
  expect((await row(/log-1/)).textContent).toContain('Not signed yet');
  expect(screen.queryByRole('button', { name: /^Sign (?!out)/ })).toBeNull();

  await openRecords('pharmacist', required);
  expect(screen.getAllByRole('button', { name: /^Sign (?!out)/ })).toHaveLength(1);
  const log = await row(/log-1/);
  await user.click(within(log).getByRole('button', { name: /^Sign (?!out)/ }));
  expect(fake.onInsert).not.toHaveBeenCalled();

  fake.onInsert.mockReturnValueOnce({ code: '23505', message: 'duplicate key value violates unique constraint "signoffs_one_active_idx"' });
  await user.click(within(log).getByRole('button', { name: 'Confirm signature' }));
  expect((await within(log).findByRole('alert')).textContent).toContain('already signed');

  fake.onInsert.mockImplementationOnce((table, sent) => {
    fake.tables[table]!.push({ ...sent, signer_id: 'id-pharmacist', signed_at: '2026-12-23T10:00:00Z', voided_at: null });
    return null;
  });
  await user.click(within(log).getByRole('button', { name: 'Confirm signature' }));
  expect(await screen.findByText(/Signed by Rupert Haldane/)).toBeTruthy();
  expect(fake.onInsert).toHaveBeenLastCalledWith('signoffs', { record_id: 'id-storage', kind: 'ip_closure' });
  expect(screen.queryByRole('button', { name: /^Sign (?!out)/ })).toBeNull();
});

test('AC8: archived study shows its records without any buttons to change them', async () => {
  for (const role of ['crc', 'pharmacist'] as const) {
    await openRecords(role, () => {
      fake.tables.studies![0]!.status = 'archived';
      fake.tables.validity_rules![0]!.needs_signoff = true;
    });
    const protocol = await row(/Protocol.*v3/);
    expect(within(protocol).getByRole('button', { name: /Show history/ })).toBeTruthy();
    expect(changeButtons(document.body), role).toHaveLength(0);
  }
});
