// AC2, AC3, AC5 and AC8 seen from the Team screen (docs/spec.md). These tests check what the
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
  site_monitor: 'Lena Ostrowski',
  sponsor_cra: 'Priya Talwar',
};
type Role = keyof typeof people;

const record = (id: string, record_type: string, version_label: string, owner: Role | null, more: object = {}) => ({
  id, study_id: 'id-a', record_type, version_label, owner_id: owner && `id-${owner}`,
  record_class: owner ? 'personal' : 'shared_study',
  protocol_record_id: null, effective_on: '2026-06-01', expires_on: null,
  storage_location: 'Binder 2 (fictional)', state: null, supersedes_id: null, is_current: true,
  created_by: 'id-crc', created_at: '2026-06-02T08:00:00Z',
  ...more,
});
const type = (code: string, name: string, recordClass: string, multi_instance = false) => ({
  code, name, class: recordClass, multi_instance,
});
const rule = (record_type: string, tier: number, needs_signoff: boolean, required_in: string[]) => ({
  study_id: 'id-a', record_type, tier, needs_signoff, required_in, validity_days: null,
});
const running = ['start_up', 'active', 'close_out'];

// Signs a member of study A in, gives the app the rows that member can read, opens Team.
async function openTeam(role: Role, prepare: () => void = () => {}) {
  cleanup();
  const readsAll = role !== 'study_staff';
  fake.userId = `id-${role}`;
  fake.tables = {
    profiles: [
      ...Object.entries(people).map(([handle, display_name]) => ({ id: `id-${handle}`, display_name, status: 'active', is_crc_lead: false })),
      { id: 'id-sam', display_name: 'Sam Okafor', status: 'active', is_crc_lead: false },
    ],
    studies: [{ id: 'id-a', code: 'NB-A', title: 'Study A (fictional)', status: 'active' }],
    memberships: Object.keys(people)
      .filter((handle) => role === 'crc' || role === 'pi' || handle === role)
      .map((handle) => ({ study_id: 'id-a', user_id: `id-${handle}`, role: handle })),
    record_types: [
      type('protocol', 'Protocol and amendments', 'shared_study'),
      type('end_of_trial_notification', 'End-of-trial notification', 'shared_study'),
      type('ip_return', 'IP return to sponsor', 'shared_ip', true),
      type('ip_destruction', 'IP destruction certificate', 'shared_ip', true),
      type('ip_excursion', 'IP temperature excursion', 'shared_ip', true),
      type('cv', 'Curriculum vitae', 'personal'),
      type('protocol_training', 'Protocol training', 'personal'),
      type('delegation_entry', 'Delegation-log entry', 'personal'),
    ],
    validity_rules: [
      rule('protocol', 2, false, running),
      rule('end_of_trial_notification', 2, false, ['close_out']),
      rule('ip_return', 2, false, ['close_out']),
      rule('ip_destruction', 2, false, ['close_out']),
      rule('ip_excursion', 3, false, []),
      rule('cv', 2, true, running),
      rule('protocol_training', 3, true, running),
      rule('delegation_entry', 3, true, running),
    ],
    records: [
      record('id-p2', 'protocol', 'v2', null, { is_current: false }),
      record('id-p3', 'protocol', 'v3', null, { supersedes_id: 'id-p2' }),
      record('id-cv-pi', 'cv', 'pi-cv', 'pi'),
      record('id-cv-staff', 'cv', 'staff-cv', 'study_staff'),
      record('id-delegation', 'delegation_entry', 'staff-delegation', 'study_staff'),
    ].filter((r) => readsAll || !r.owner_id || r.owner_id === `id-${role}`),
    signoffs: [],
  };
  prepare();
  render(
    <MemoryRouter initialEntries={['/team']}>
      <App />
    </MemoryRouter>,
  );
  await screen.findByRole('region', { name: 'Members' });
}

// Saves like the database: signer and dates are set there, an old version is superseded.
function acceptInserts() {
  let count = 0;
  fake.onInsert.mockImplementation((table, sent) => {
    if (table === 'signoffs') {
      fake.tables.signoffs!.push({ ...sent, signer_id: fake.userId, signed_at: '2026-12-23T10:00:00Z', voided_at: null });
    } else if (table === 'records') {
      for (const old of fake.tables.records!) if (old.id === sent.supersedes_id) old.is_current = false;
      fake.tables.records!.push({ ...record(`id-new-${++count}`, '', '', 'crc'), ...sent });
    } else {
      fake.tables[table]!.push({ ...sent });
    }
    return null;
  });
}

const region = (name: string) => screen.getByRole('region', { name });
const recordsOf = (role: Role) => region(`Personal records of ${people[role]}`);
const row = (inside: HTMLElement, name: RegExp) => within(inside).findByRole('row', { name });
const changeButtons = () =>
  screen.queryAllByRole('button').filter((b) => !/^(Sign out|Show history)/.test(b.getAttribute('aria-label') ?? b.textContent!));

beforeEach(resetFake);
afterEach(cleanup);

test('AC2: CRC adds an active user from the directory as a member', async () => {
  const user = userEvent.setup();
  await openTeam('crc');
  acceptInserts();
  const members = region('Members');
  await user.click(within(members).getByRole('button', { name: 'Add member' }));
  // Only people who are not in the study yet, and every role but CRC.
  expect(within(within(members).getByLabelText('Person')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sam Okafor']);
  const role = within(members).getByLabelText('Role');
  expect(within(role).queryByRole('option', { name: 'CRC' })).toBeNull();
  await user.selectOptions(role, 'Sponsor CRA');
  expect(within(members).getByText(/reads all study, IP and personal records/)).toBeTruthy();
  await user.selectOptions(role, 'Study staff');
  expect(within(members).queryByText(/reads all study, IP and personal records/)).toBeNull();

  await user.click(within(members).getByRole('button', { name: 'Add' }));
  expect(within(members).getByText(/cannot be removed/)).toBeTruthy();
  expect(fake.onInsert).not.toHaveBeenCalled();
  await user.click(within(members).getByRole('button', { name: 'Confirm' }));

  expect((await row(members, /Sam Okafor/)).textContent).toContain('Study staff');
  expect(fake.onInsert).toHaveBeenCalledExactlyOnceWith('memberships', { study_id: 'id-a', user_id: 'id-sam', role: 'study_staff' });
});

test("AC2: CRC changes the role of another member, but not their own or a CRC's", async () => {
  const user = userEvent.setup();
  await openTeam('crc', () => {
    fake.tables.memberships!.push({ study_id: 'id-a', user_id: 'id-sam', role: 'crc' });
  });
  const members = region('Members');
  expect(within(await row(members, /Tobias Renner/)).queryByRole('button')).toBeNull();
  expect(within(await row(members, /Sam Okafor/)).queryByRole('button')).toBeNull();

  await user.click(within(await row(members, /Ines Calder/)).getByRole('button', { name: /Change role/ }));
  const role = within(members).getByLabelText<HTMLSelectElement>('New role');
  expect(role.value).toBe('study_staff');
  expect(within(role).queryByRole('option', { name: 'CRC' })).toBeNull();
  expect(within(members).getByText(/readiness signature/)).toBeTruthy();
  await user.selectOptions(role, 'Pharmacist');
  await user.click(within(members).getByRole('button', { name: 'Save role' }));

  expect((await row(members, /Ines Calder.*Pharmacist/))).toBeTruthy();
  expect(fake.onUpdate).toHaveBeenCalledExactlyOnceWith(
    'memberships', { role: 'pharmacist' }, { study_id: 'id-a', user_id: 'id-study_staff' },
  );
});

test('AC2: a member without an active account is labelled inactive', async () => {
  await openTeam('crc', () => {
    fake.tables.profiles!.find((p) => p.id === 'id-site_monitor')!.status = 'pending';
  });
  const members = region('Members');
  expect((await row(members, /Lena Ostrowski/)).textContent).toContain('Inactive');
  expect((await row(members, /Ines Calder/)).textContent).not.toContain('Inactive');
});

test('AC2: only the CRC sees forms; study staff see only their own role and records', async () => {
  await openTeam('crc');
  expect(changeButtons().length).toBeGreaterThan(0);
  expect(region('Validity rules')).toBeTruthy();
  expect(region('Study status')).toBeTruthy();

  await openTeam('study_staff', () => {
    fake.tables.validity_rules!.forEach((r) => Object.assign(r, { needs_signoff: false }));
  });
  expect(within(region('Members')).getAllByRole('row')).toHaveLength(2);
  expect(within(region('Members')).getByRole('note').textContent).toMatch(/only your own/);
  expect(recordsOf('study_staff')).toBeTruthy();
  expect(screen.queryByText(/pi-cv/)).toBeNull();
  expect(changeButtons()).toHaveLength(0);

  // The CRA reads everyone's records, but not the roles, and changes nothing.
  await openTeam('sponsor_cra');
  expect(recordsOf('pi').textContent).toContain('pi-cv');
  expect(recordsOf('study_staff').textContent).toContain('staff-cv');
  expect(changeButtons()).toHaveLength(0);
  expect(screen.queryByRole('region', { name: 'Validity rules' })).toBeNull();
  expect(screen.queryByRole('region', { name: 'Study status' })).toBeNull();
  expect(document.body.textContent).not.toContain('id-');
});

test('AC2: CRC changes a validity rule; shared study types offer no sign-off', async () => {
  const user = userEvent.setup();
  await openTeam('crc');
  const rules = region('Validity rules');
  await user.click(within(await row(rules, /Protocol and amendments/)).getByRole('button', { name: /Change/ }));
  expect(within(rules).queryByLabelText('Needs a sign-off')).toBeNull();
  await user.click(within(rules).getByRole('button', { name: 'Cancel' }));

  // An open excursion always counts, so there is nothing to require.
  await user.click(within(await row(rules, /IP temperature excursion/)).getByRole('button', { name: /Change/ }));
  expect(within(rules).queryByRole('checkbox')).toBeNull();
  await user.click(within(rules).getByRole('button', { name: 'Cancel' }));

  await user.click(within(await row(rules, /Curriculum vitae/)).getByRole('button', { name: /Change/ }));
  await user.selectOptions(within(rules).getByLabelText('Tier'), 'Critical');
  await user.type(within(rules).getByLabelText('Valid for (days, optional)'), '730');
  await user.click(within(rules).getByLabelText('Start-up'));
  await user.click(within(rules).getByLabelText('Feasibility'));
  await user.click(within(rules).getByLabelText('Needs a sign-off'));
  await user.click(within(rules).getByRole('button', { name: 'Save rule' }));

  const saved = await row(rules, /Curriculum vitae.*Critical/);
  expect(saved.textContent).toContain('730 days');
  expect(saved.textContent).toContain('Feasibility, Active, Close-out');
  expect(fake.onUpdate).toHaveBeenCalledExactlyOnceWith(
    'validity_rules',
    { tier: 3, validity_days: 730, required_in: ['feasibility', 'active', 'close_out'], needs_signoff: false },
    { study_id: 'id-a', record_type: 'cv' },
  );
});

test('AC2: refusals by the database are shown as readable messages', async () => {
  const user = userEvent.setup();
  await openTeam('crc');
  const members = region('Members');
  await user.click(within(members).getByRole('button', { name: 'Add member' }));
  await user.click(within(members).getByRole('button', { name: 'Add' }));
  const inserts: [string, string, RegExp][] = [
    ['42501', 'new row violates row-level security policy for table "memberships"', /Only the CRC of this study adds members/],
    ['23505', 'duplicate key value violates unique constraint "memberships_study_id_user_id_key"', /already a member/],
  ];
  for (const [code, message, shown] of inserts) {
    fake.onInsert.mockReturnValueOnce({ code, message });
    await user.click(within(members).getByRole('button', { name: 'Confirm' }));
    expect((await within(members).findByText(shown)).getAttribute('role')).toBe('alert');
    expect(members.textContent).not.toMatch(/violates/);
  }

  const status = region('Study status');
  await user.click(within(status).getByRole('button', { name: 'Move to Close-out' }));
  fake.onUpdate.mockReturnValueOnce({ code: '23514', message: 'the study status cannot change from close_out to active' });
  await user.click(within(status).getByRole('button', { name: 'Confirm change' }));
  expect((await within(status).findByRole('alert')).textContent).toContain('only moves forward');

  // An update that reaches no row is not a success.
  fake.tables.studies = [];
  await user.click(within(status).getByRole('button', { name: 'Confirm change' }));
  expect(await within(status).findByText(/not saved/)).toBeTruthy();
});

test('AC3: CRC adds a protocol training with its protocol version, also for themselves', async () => {
  const user = userEvent.setup();
  await openTeam('crc');
  acceptInserts();
  for (const role of ['study_staff', 'crc'] as const) {
    const records = recordsOf(role);
    await user.click(within(records).getByRole('button', { name: 'Add record' }));
    await user.selectOptions(within(records).getByLabelText('Type'), 'Protocol training');
    expect(within(records).getByLabelText<HTMLSelectElement>('Protocol version covered').value).toBe('id-p3');
    await user.type(within(records).getByLabelText('Version'), 'training-1');
    await user.type(within(records).getByLabelText('Valid from'), '2026-12-20');
    await user.type(within(records).getByLabelText('Storage location'), 'Binder 2 (fictional)');
    await user.click(within(records).getByRole('button', { name: 'Save' }));

    expect((await row(records, /Protocol training.*training-1/)).textContent).toContain('Covers protocol v3');
    expect(fake.onInsert).toHaveBeenLastCalledWith('records', expect.objectContaining({
      record_type: 'protocol_training', owner_id: `id-${role}`, protocol_record_id: 'id-p3', supersedes_id: null,
    }));
  }
});

test('AC5: only the owner can sign off their own record', async () => {
  const user = userEvent.setup();
  await openTeam('crc');
  const seen = await row(recordsOf('study_staff'), /staff-cv/);
  expect(seen.textContent).toContain('Not signed yet');
  expect(within(seen).queryByRole('button', { name: /^Sign/ })).toBeNull();

  await openTeam('study_staff');
  acceptInserts();
  const own = await row(recordsOf('study_staff'), /staff-cv/);
  await user.click(within(own).getByRole('button', { name: /^Sign/ }));
  expect(fake.onInsert).not.toHaveBeenCalled();
  await user.click(within(own).getByRole('button', { name: 'Confirm signature' }));
  expect(await within(own).findByText(/Signed by Ines Calder/)).toBeTruthy();
  expect(fake.onInsert).toHaveBeenCalledExactlyOnceWith('signoffs', { record_id: 'id-cv-staff', kind: 'owner' });
});

test('AC5: delegation entry is signed by CRC, member and PI in this order', async () => {
  const user = userEvent.setup();
  let signoffs: Record<string, unknown>[] = [];
  const keep = () => {
    fake.tables.signoffs = signoffs;
  };
  const entry = () => row(recordsOf('study_staff'), /staff-delegation/);
  const signButton = async () => within(await entry()).queryByRole('button', { name: /^(Sign|Acknowledge|Approve)/ });

  // Nobody has signed: only the CRC can.
  await openTeam('study_staff', keep);
  expect((await entry()).textContent).toMatch(/CRC: not signed yet.*Member: waiting for the CRC.*PI: waiting for the CRC/);
  expect(await signButton()).toBeNull();

  for (const [role, kind, next] of [
    ['crc', 'delegation_creator', 'pi'],
    ['study_staff', 'delegation_member', 'crc'],
    ['pi', 'delegation_approver', 'study_staff'],
  ] as const) {
    await openTeam(role, keep);
    acceptInserts();
    await user.click((await signButton())!);
    await user.click(within(await entry()).getByRole('button', { name: 'Confirm signature' }));
    expect(await within(await entry()).findByText(new RegExp(`signed by ${people[role]}`))).toBeTruthy();
    expect(fake.onInsert).toHaveBeenLastCalledWith('signoffs', { record_id: 'id-delegation', kind });
    signoffs = fake.tables.signoffs!;
    // Someone whose turn it is not has no button.
    await openTeam(next, keep);
    expect(await signButton(), `${next} after ${role}`).toBeNull();
  }
  expect((await entry()).textContent).not.toMatch(/waiting|not signed/);
});

test('AC5: a new version has to be signed again', async () => {
  const user = userEvent.setup();
  await openTeam('crc', () => {
    fake.tables.signoffs = [
      { record_id: 'id-cv-staff', signer_id: 'id-study_staff', kind: 'owner', signed_at: '2026-06-03T10:00:00Z', voided_at: null },
    ];
  });
  acceptInserts();
  const records = recordsOf('study_staff');
  const cv = await row(records, /staff-cv/);
  expect(cv.textContent).toContain('Signed by Ines Calder');
  await user.click(within(cv).getByRole('button', { name: /New version/ }));
  expect(within(records).getByText(/signature on it becomes invalid/)).toBeTruthy();
  await user.type(within(records).getByLabelText('Version'), 'staff-cv-2');
  await user.type(within(records).getByLabelText('Valid from'), '2026-12-20');
  await user.click(within(records).getByRole('button', { name: 'Save' }));

  expect((await row(records, /staff-cv-2/)).textContent).toContain('Not signed yet');
  expect(fake.onInsert.mock.calls[0]![1]).toMatchObject({ owner_id: 'id-study_staff', supersedes_id: 'id-cv-staff' });
});

test('AC8: status change names its consequences and is sent only after confirmation', async () => {
  const user = userEvent.setup();
  await openTeam('crc');
  const status = region('Study status');
  await user.click(within(status).getByRole('button', { name: 'Move to Close-out' }));
  expect(within(status).getAllByRole('listitem').map((i) => i.textContent)).toEqual([
    'End-of-trial notification', 'IP return or destruction',
  ]);
  expect(status.textContent).toMatch(/cannot be undone/);
  expect(status.textContent).toMatch(/gaps do not block/);
  await user.click(within(status).getByRole('button', { name: 'Cancel' }));
  expect(fake.onUpdate).not.toHaveBeenCalled();

  await user.click(within(status).getByRole('button', { name: 'Move to Close-out' }));
  await user.click(within(status).getByRole('button', { name: 'Confirm change' }));
  const archive = await within(status).findByRole('button', { name: 'Archive study' });
  expect(fake.onUpdate).toHaveBeenCalledExactlyOnceWith('studies', { status: 'close_out' }, { id: 'id-a' });

  await user.click(archive);
  expect(status.textContent).toMatch(/Nobody can change anything/);
});

test('AC8: only the next status is offered, archiving only from feasibility or close-out', async () => {
  for (const [current, offered] of [
    ['feasibility', ['Move to Start-up', 'Archive study']],
    ['start_up', ['Move to Active']],
    ['active', ['Move to Close-out']],
    ['close_out', ['Archive study']],
  ] as const) {
    await openTeam('crc', () => {
      fake.tables.studies![0]!.status = current;
    });
    expect(within(region('Study status')).getAllByRole('button').map((b) => b.textContent), current).toEqual(offered);
  }
});

test('AC8: archived study shows the team without any buttons to change it', async () => {
  for (const role of ['crc', 'pi', 'study_staff'] as const) {
    await openTeam(role, () => {
      fake.tables.studies![0]!.status = 'archived';
    });
    expect(recordsOf('study_staff').textContent).toContain('staff-cv');
    expect(changeButtons(), role).toHaveLength(0);
  }
});
