// AC4, AC5 and AC6 seen from the readiness board (docs/spec.md). These tests check what the
// app shows for the rows it gets; which rows each role gets is proven in supabase/tests.
import { cleanup, render, screen, waitFor, within } from '@testing-library/react';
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

const item = (record_type: string, owner: Role | null, tier: number, state: string, lost_weight: number) => ({
  study_id: 'id-a', record_type, owner_id: owner && `id-${owner}`, tier, state, lost_weight,
});
const items = [
  item('protocol', null, 2, 'ok', 0),
  item('cv', 'pi', 2, 'unsigned', 1),
  item('gcp_training', 'pharmacist', 2, 'expiring', 0),
  item('ethics_approval', null, 3, 'missing', 3),
  item('protocol_training', 'study_staff', 3, 'outdated', 3),
  item('ip_excursion', null, 3, 'open', 3),
];
const check = (record_id: string, record_type: string, owner: Role | null, checker: Role | null) => ({
  study_id: 'id-a', record_id, record_type, owner_id: owner && `id-${owner}`, version_label: 'v1',
  checked_by: checker && `id-${checker}`, checked_at: checker && '2026-12-21T09:30:00Z', note: checker && 'Matches the binder (fictional)',
});

// Signs a member of study A in and gives the app the rows that member can read.
function openBoard(role: Role, path = '/board') {
  const personal = role === 'study_staff' || role === 'pharmacist';
  const internal = role === 'crc' || role === 'pi' || role === 'site_monitor' || role === 'site_qm';
  fake.userId = `id-${role}`;
  fake.tables = {
    profiles: Object.entries(people).map(([handle, display_name]) => ({
      id: `id-${handle}`, display_name, status: 'active', is_crc_lead: false,
    })),
    studies: [{ id: 'id-a', code: 'NB-A', title: 'Study A (fictional)', status: 'active' }],
    memberships: [{ study_id: 'id-a', user_id: `id-${role}`, role }],
    record_types: [
      { code: 'protocol', name: 'Protocol and amendments' },
      { code: 'cv', name: 'Curriculum vitae' },
      { code: 'gcp_training', name: 'GCP training' },
      { code: 'ethics_approval', name: 'Ethics approval' },
      { code: 'protocol_training', name: 'Protocol training' },
      { code: 'ip_excursion', name: 'IP temperature excursion' },
      { code: 'ip_return', name: 'IP return to sponsor' },
    ],
    readiness_summary: [{ study_id: 'id-a', readiness_pct: 86.7, gap_count: 4, critical_gap: true }],
    readiness_items: items.filter((i) => !personal || !i.owner_id || i.owner_id === `id-${role}`),
    readiness_signoffs: [],
    internal_check_panel: internal
      ? [check('id-r1', 'protocol', null, 'site_monitor'), check('id-r2', 'cv', 'pi', null)]
      : [],
  };
  return () =>
    render(
      <MemoryRouter initialEntries={[path]}>
        <App />
      </MemoryRouter>,
    );
}

const region = (name: string) => screen.findByRole('region', { name });
const bodyRows = (table: HTMLElement) =>
  within(table).getAllByRole('row').slice(1).map((row) => within(row).getAllByRole('cell').map((cell) => cell.textContent));

beforeEach(resetFake);
afterEach(cleanup);

test('AC4: board shows the figure, the number of gaps and the red critical flag', async () => {
  openBoard('crc')();
  const summary = await region('Readiness');

  expect(within(summary).getByText('86.7 %')).toBeTruthy();
  expect(within(summary).getByText('4 gaps')).toBeTruthy();
  expect(within(summary).getByText('Critical gap').classList).toContain('critical');

  // Without a critical gap there is no flag.
  cleanup();
  const show = openBoard('crc');
  fake.tables.readiness_summary = [{ study_id: 'id-a', readiness_pct: 97.5, gap_count: 1, critical_gap: false }];
  show();
  const calm = await region('Readiness');
  expect(within(calm).getByText('1 gap')).toBeTruthy();
  expect(within(calm).queryByText('Critical gap')).toBeNull();
});

test("AC4: board lists gaps and warnings with their state and the person's name, never an id", async () => {
  openBoard('crc')();

  expect(bodyRows(within(await region('Gaps')).getByRole('table'))).toEqual([
    ['Ethics approval', 'Study', 'Missing', 'Critical', '3'],
    ['IP temperature excursion', 'Study', 'Open', 'Critical', '3'],
    ['Protocol training', 'Ines Calder', 'Outdated', 'Critical', '3'],
    ['Curriculum vitae', 'Dr Helena Voss', 'Unsigned', 'Major', '1'],
  ]);
  const warnings = await region('Expiring within 30 days');
  expect(within(warnings).getByText('GCP training')).toBeTruthy();
  expect(within(warnings).getByText('Rupert Haldane')).toBeTruthy();
  expect(document.body.textContent).not.toContain('id-');

  // A profile that cannot be read shows a text, not the id.
  cleanup();
  const show = openBoard('crc');
  fake.tables.profiles = fake.tables.profiles!.filter((p) => p.id !== 'id-study_staff');
  show();
  expect(within(await region('Gaps')).getByText('Name not available')).toBeTruthy();
  expect(document.body.textContent).not.toContain('id-');
});

test('AC4: study staff sees the hidden-gaps note, the CRC does not', async () => {
  openBoard('study_staff')();
  const gaps = await region('Gaps');
  expect(bodyRows(within(gaps).getByRole('table'))).toHaveLength(3);
  expect(within(gaps).getByRole('note').textContent).toContain('1 of the 4 gaps');

  cleanup();
  openBoard('crc')();
  expect(within(await region('Gaps')).queryByRole('note')).toBeNull();
});

test('AC4: study picker switches the board to the chosen study', async () => {
  const user = userEvent.setup();
  const show = openBoard('crc');
  fake.tables.studies!.push({ id: 'id-b', code: 'NB-B', title: 'Study B (fictional)', status: 'start_up' });
  fake.tables.readiness_summary!.push({ study_id: 'id-b', readiness_pct: 40, gap_count: 9, critical_gap: true });
  show();

  expect(within(await region('Readiness')).getByText('86.7 %')).toBeTruthy();
  await user.selectOptions(screen.getByLabelText('Study'), 'NB-B – Study B (fictional)');
  expect(await screen.findByText('40.0 %')).toBeTruthy();
  expect(screen.queryByText('86.7 %')).toBeNull();

  // The address keeps the choice.
  cleanup();
  render(
    <MemoryRouter initialEntries={['/board?study=NB-B']}>
      <App />
    </MemoryRouter>,
  );
  expect(await screen.findByText('40.0 %')).toBeTruthy();
});

test('AC4: archived study shows that nothing is required instead of a figure', async () => {
  const show = openBoard('pi');
  fake.tables.studies![0]!.status = 'archived';
  fake.tables.readiness_summary = [];
  fake.tables.readiness_items = [];
  show();

  const summary = await region('Readiness');
  expect(within(summary).getByText(/Nothing is required/)).toBeTruthy();
  expect(summary.textContent).not.toContain('%');
  expect(screen.queryByRole('button', { name: 'Sign readiness' })).toBeNull();
});

test('AC5: only the PI sees the Sign readiness button', async () => {
  for (const role of ['pi', 'crc', 'study_staff', 'pharmacist', 'site_monitor', 'sponsor_cra'] as const) {
    openBoard(role)();
    const signoff = await region('PI readiness sign-off');
    expect(within(signoff).getByText('Not signed yet.')).toBeTruthy();
    const button = within(signoff).queryByRole('button', { name: 'Sign readiness' });
    expect(button !== null, role).toBe(role === 'pi');
    cleanup();
  }
});

test('AC5: PI signs after confirming; a refusal by the database shows a clear message', async () => {
  const user = userEvent.setup();
  openBoard('pi')();
  const signoff = await region('PI readiness sign-off');

  // Refused: nothing is shown as signed.
  fake.onInsert.mockReturnValueOnce({ code: '42501', message: 'new row violates row-level security policy' });
  await user.click(within(signoff).getByRole('button', { name: 'Sign readiness' }));
  expect((await within(signoff).findByText(/86.7 % and 4 gaps/))).toBeTruthy();
  expect(fake.onInsert).not.toHaveBeenCalled();
  await user.click(within(signoff).getByRole('button', { name: 'Confirm signature' }));
  expect((await within(signoff).findByRole('alert')).textContent).toContain('The database refused');
  expect(within(signoff).getByText('Not signed yet.')).toBeTruthy();

  // Accepted: only the study is sent, the board shows who signed.
  fake.onInsert.mockImplementationOnce((table) => {
    fake.tables[table]!.push({ study_id: 'id-a', signed_by: 'id-pi', signed_at: '2026-12-23T10:00:00Z', voided_at: null });
    return null;
  });
  await user.click(within(signoff).getByRole('button', { name: 'Sign readiness' }));
  await user.click(await within(signoff).findByRole('button', { name: 'Confirm signature' }));
  expect(await within(signoff).findByText(/Signed by Dr Helena Voss/)).toBeTruthy();
  expect(fake.onInsert).toHaveBeenLastCalledWith('readiness_signoffs', { study_id: 'id-a' });
  expect(within(signoff).queryByRole('button')).toBeNull();

  // Void after a later change: said clearly, and the PI can sign again.
  cleanup();
  fake.tables.readiness_signoffs![0]!.voided_at = '2026-12-23T11:00:00Z';
  render(
    <MemoryRouter initialEntries={['/board']}>
      <App />
    </MemoryRouter>,
  );
  const voided = await region('PI readiness sign-off');
  expect(within(voided).getByText(/no longer valid/)).toBeTruthy();
  expect(within(voided).getByRole('button', { name: 'Sign readiness' })).toBeTruthy();
});

test('AC6: CRC sees the check panel with the latest check and who made it', async () => {
  openBoard('crc')();
  const rows = bodyRows(within(await region('Internal checks')).getByRole('table'));

  expect(rows).toHaveLength(2);
  const [cv, protocol] = rows;
  expect(cv!.slice(0, 4)).toEqual(['Curriculum vitae', 'Dr Helena Voss', 'v1', 'Not checked']);
  expect(protocol!.slice(0, 3)).toEqual(['Protocol and amendments', 'Study', 'v1']);
  expect(protocol![3]).toContain('Lena Ostrowski');
  expect(protocol![3]).toContain('21 Dec 2026');
  expect(protocol![4]).toBe('Matches the binder (fictional)');
});

test('AC6: site monitor marks a record checked, but not their own', async () => {
  const user = userEvent.setup();
  const show = openBoard('site_monitor');
  fake.tables.internal_check_panel!.push(check('id-r3', 'gcp_training', 'site_monitor', null));
  show();
  const panel = await region('Internal checks');
  const own = within(panel).getByRole('row', { name: /GCP training/ });
  expect(within(own).queryByRole('button')).toBeNull();

  const cv = within(panel).getByRole('row', { name: /Curriculum vitae/ });
  await user.click(within(cv).getByRole('button', { name: /Mark checked/ }));
  expect(fake.onInsert).not.toHaveBeenCalled();
  await user.type(within(cv).getByLabelText('Note (optional)'), ' Complete (fictional) ');
  fake.onInsert.mockImplementationOnce((_, sent) => {
    const row = fake.tables.internal_check_panel!.find((r) => r.record_id === sent.record_id)!;
    Object.assign(row, { checked_by: 'id-site_monitor', checked_at: '2026-12-23T10:00:00Z', note: sent.note });
    return null;
  });
  await user.click(within(cv).getByRole('button', { name: 'Save check' }));

  expect(await within(cv).findByText(/Lena Ostrowski, 23 Dec 2026/)).toBeTruthy();
  expect(within(cv).getByText('Complete (fictional)')).toBeTruthy();
  expect(fake.onInsert).toHaveBeenCalledExactlyOnceWith('internal_checks', { record_id: 'id-r2', note: 'Complete (fictional)' });
});

test('AC6: only site monitor and site QM see Mark checked; a refusal shows a clear message', async () => {
  const user = userEvent.setup();
  for (const role of ['crc', 'pi'] as const) {
    openBoard(role)();
    expect(within(await region('Internal checks')).queryByRole('button'), role).toBeNull();
    cleanup();
  }

  // The site QM checks personal records only; whose, the database decides.
  openBoard('site_qm')();
  const panel = await region('Internal checks');
  expect(within(panel).getAllByRole('button', { name: /Mark checked/ })).toHaveLength(1);
  const cv = within(panel).getByRole('row', { name: /Curriculum vitae/ });
  await user.click(within(cv).getByRole('button', { name: /Mark checked/ }));
  fake.onInsert.mockReturnValueOnce({ code: '42501', message: 'new row violates row-level security policy' });
  await user.click(within(cv).getByRole('button', { name: 'Save check' }));
  expect((await within(cv).findByRole('alert')).textContent).toContain("The site QM checks only the site monitor's records");
  expect(within(cv).getByText('Not checked')).toBeTruthy();

  // Nobody checks in an archived study.
  cleanup();
  const show = openBoard('site_monitor');
  fake.tables.studies![0]!.status = 'archived';
  show();
  expect(within(await region('Internal checks')).queryByRole('button')).toBeNull();
});

test('AC8: close-out item names IP return or destruction when neither exists', async () => {
  const show = openBoard('crc');
  const closeOut = (destructionRequiredIn: string[]) => {
    fake.tables.studies![0]!.status = 'close_out';
    fake.tables.readiness_items = [item('ip_return', null, 2, 'missing', 2)];
    fake.tables.validity_rules = [
      { study_id: 'id-a', record_type: 'ip_return', required_in: ['close_out'] },
      { study_id: 'id-a', record_type: 'ip_destruction', required_in: destructionRequiredIn },
    ];
  };
  closeOut(['close_out']);
  show();
  expect(within(await region('Gaps')).getByRole('row', { name: /IP return or destruction.*Missing/ })).toBeTruthy();

  // Only the return is required: the item keeps its own name.
  cleanup();
  closeOut([]);
  show();
  expect(within(await region('Gaps')).getByRole('row', { name: /IP return to sponsor.*Missing/ })).toBeTruthy();
});

test('AC6: CRA sees no check panel', async () => {
  openBoard('sponsor_cra')();
  expect(within(await region('Readiness')).getByText('86.7 %')).toBeTruthy();
  await waitFor(() => expect(screen.getByRole('region', { name: 'Gaps' })).toBeTruthy());

  expect(screen.queryByRole('region', { name: 'Internal checks' })).toBeNull();
  expect(document.body.textContent).not.toMatch(/internal check/i);
});
