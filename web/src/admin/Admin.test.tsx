// AC1 seen from the Admin screen (docs/spec.md). These tests check what the app shows and
// sends; who may approve, create and assign is proven in supabase/tests.
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MemoryRouter } from 'react-router';
import { afterEach, beforeEach, expect, test, vi } from 'vitest';
import { App } from '../App';
import { fake, resetFake } from '../test/fakeSupabase';

vi.mock('../lib/supabase', async () => ({ supabase: (await import('../test/fakeSupabase')).supabase }));

const profile = (id: string, display_name: string, status = 'active', is_crc_lead = false) => ({
  id, display_name, status, is_crc_lead,
});

function open(userId: string) {
  fake.userId = userId;
  fake.tables = {
    profiles: [
      profile('id-lead', 'Mara Lindqvist', 'active', true),
      profile('id-crc', 'Tobias Renner'),
      profile('id-crc-b', 'Odile Marchetti'),
      profile('id-nurse', 'Ines Calder'),
      profile('id-sam', 'Sam Okafor', 'pending'),
    ],
    pending_users: [
      { id: 'id-sam', display_name: 'Sam Okafor', email: 'sam.okafor@northbridge.invalid', created_at: '2026-12-22T09:00:00Z' },
    ],
    studies: [{ id: 'id-a', code: 'NB-A', title: 'Study A (fictional)', status: 'active' }],
    memberships: [
      { study_id: 'id-a', user_id: 'id-crc', role: 'crc' },
      { study_id: 'id-a', user_id: 'id-nurse', role: 'study_staff' },
    ],
  };
  render(
    <MemoryRouter initialEntries={['/admin']}>
      <App />
    </MemoryRouter>,
  );
}
const region = (name: string) => screen.findByRole('region', { name });

// Saves like the database: a new study gets an id and starts in feasibility.
function acceptInserts() {
  fake.onInsert.mockImplementation((table, sent) => {
    fake.tables[table]!.push(table === 'studies' ? { id: 'id-new', status: 'feasibility', ...sent } : { ...sent });
    return null;
  });
}

async function fillNewStudy(user: ReturnType<typeof userEvent.setup>) {
  const create = await region('Create study');
  await user.type(within(create).getByLabelText('Code'), ' NB-N ');
  await user.type(within(create).getByLabelText('Title'), 'New study (fictional)');
  await user.selectOptions(within(create).getByLabelText('CRC'), 'Odile Marchetti');
  await user.click(within(create).getByRole('button', { name: 'Create study' }));
  expect(fake.onInsert).not.toHaveBeenCalled();
  return create;
}

beforeEach(resetFake);
afterEach(cleanup);

test('AC1: CRC lead approves a pending user', async () => {
  const user = userEvent.setup();
  open('id-lead');
  const pending = await region('Pending users');
  const row = within(pending).getByRole('row', { name: /Sam Okafor/ });
  // The email address and the date are there to verify who it is before approving.
  expect(row.textContent).toContain('sam.okafor@northbridge.invalid');
  expect(row.textContent).toContain('22 Dec 2026');

  await user.click(within(row).getByRole('button', { name: /Approve/ }));
  expect(within(pending).getByText(/Check with the person/)).toBeTruthy();
  expect(fake.onUpdate).not.toHaveBeenCalled();
  fake.onUpdate.mockImplementationOnce(() => {
    fake.tables.pending_users = [];
    return null;
  });
  await user.click(within(pending).getByRole('button', { name: 'Confirm approval' }));

  expect(await within(pending).findByText('Nobody is waiting for approval.')).toBeTruthy();
  expect(fake.onUpdate).toHaveBeenCalledExactlyOnceWith('profiles', { status: 'active' }, { id: 'id-sam' });
  // The address is not shown once the user is approved.
  expect(document.body.textContent).not.toContain('sam.okafor@');
});

test('AC1: CRC lead creates a study and assigns its CRC', async () => {
  const user = userEvent.setup();
  open('id-lead');
  acceptInserts();
  // Neither the CRC lead nor a pending user can be chosen.
  const choices = within(within(await region('Create study')).getByLabelText('CRC')).getAllByRole('option');
  expect(choices.map((o) => o.textContent)).toEqual(['Choose a CRC', 'Ines Calder', 'Odile Marchetti', 'Tobias Renner']);

  const create = await fillNewStudy(user);
  expect(within(create).getByText(/cannot be removed/)).toBeTruthy();
  await user.click(within(create).getByRole('button', { name: 'Confirm' }));

  const row = await within(await region('Studies')).findByRole('row', { name: /NB-N/ });
  expect(row.textContent).toContain('Odile Marchetti');
  expect(row.textContent).toContain('Feasibility');
  expect(fake.onInsert.mock.calls).toEqual([
    ['studies', { code: 'NB-N', title: 'New study (fictional)' }],
    ['memberships', { study_id: 'id-new', user_id: 'id-crc-b', role: 'crc' }],
  ]);

  // A code can be used once.
  cleanup();
  open('id-lead');
  fake.onInsert.mockReset().mockReturnValueOnce({ code: '23505', message: 'duplicate key value violates unique constraint "studies_code_key"' });
  const again = await fillNewStudy(user);
  await user.click(within(again).getByRole('button', { name: 'Confirm' }));
  expect((await within(again).findByRole('alert')).textContent).toContain('already a study with this code');
});

test('AC1: a study whose CRC could not be assigned stays in the list and can get one later', async () => {
  const user = userEvent.setup();
  open('id-lead');
  fake.onInsert.mockImplementation((table, sent) => {
    if (table === 'memberships') return { code: '', message: 'TypeError: Failed to fetch' };
    fake.tables[table]!.push({ id: 'id-new', status: 'feasibility', ...sent });
    return null;
  });
  const create = await fillNewStudy(user);
  await user.click(within(create).getByRole('button', { name: 'Confirm' }));
  expect((await within(create).findByRole('alert')).textContent).toMatch(/NB-N was created, but .*Assign CRC/);

  const studies = await region('Studies');
  const row = await within(studies).findByRole('row', { name: /NB-N/ });
  expect(row.textContent).toContain('No CRC yet');
  acceptInserts();
  await user.click(within(row).getByRole('button', { name: /Assign CRC/ }));
  await user.selectOptions(within(studies).getByLabelText('CRC'), 'Tobias Renner');
  await user.click(within(studies).getByRole('button', { name: 'Assign' }));
  await user.click(within(studies).getByRole('button', { name: 'Confirm' }));

  expect(await within(studies).findByRole('row', { name: /NB-N.*Tobias Renner/ })).toBeTruthy();
  expect(fake.onInsert).toHaveBeenLastCalledWith('memberships', { study_id: 'id-new', user_id: 'id-crc', role: 'crc' });
});

test('AC1: a user who is not CRC lead cannot open the admin screen', async () => {
  open('id-crc');
  expect(await screen.findByRole('heading', { name: 'Readiness board' })).toBeTruthy();
  expect(screen.queryByRole('link', { name: 'Admin' })).toBeNull();
  expect(screen.queryByRole('region', { name: 'Pending users' })).toBeNull();
  expect(document.body.textContent).not.toContain('sam.okafor@');
});
