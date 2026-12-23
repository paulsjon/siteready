// AC1 Sign-up, seen from the app (docs/spec.md). These tests check what the app shows.
// Who may read or change what is proven by the database tests in supabase/tests.
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MemoryRouter } from 'react-router';
import { afterEach, beforeEach, expect, test, vi } from 'vitest';
import { App } from './App';

type Profile = { id: string; display_name: string; status: 'pending' | 'active'; is_crc_lead: boolean };

// Stand-in for the Supabase client: one signed-in user with a profile, or nobody.
const fake = vi.hoisted(() => ({
  profile: null as unknown,
  signUp: vi.fn(),
}));

vi.mock('./lib/supabase', () => ({
  supabase: {
    auth: {
      onAuthStateChange: (callback: (event: string, session: unknown) => void) => {
        const profile = fake.profile as { id: string } | null;
        queueMicrotask(() => callback('INITIAL_SESSION', profile ? { user: { id: profile.id } } : null));
        return { data: { subscription: { unsubscribe: () => {} } } };
      },
      signUp: fake.signUp,
    },
    from: () => ({
      select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: fake.profile, error: null }) }) }),
    }),
  },
}));

function openApp(path: string, profile: Profile | null) {
  fake.profile = profile;
  render(
    <MemoryRouter initialEntries={[path]}>
      <App />
    </MemoryRouter>,
  );
}

beforeEach(() => {
  fake.signUp.mockReset();
  fake.signUp.mockResolvedValue({ data: { user: { id: 'u1' }, session: null }, error: null });
});
afterEach(cleanup);

test('AC1: pending user sees the pending page and no navigation', async () => {
  openApp('/board', { id: 'u1', display_name: 'Sam Okafor', status: 'pending', is_crc_lead: false });

  expect(await screen.findByRole('heading', { name: 'Waiting for approval' })).toBeTruthy();
  expect(screen.queryByRole('navigation')).toBeNull();
  expect(screen.queryByRole('heading', { name: 'Readiness board' })).toBeNull();
});

test('AC1: sign-up without a display name is refused and sends nothing; with a name it sends the trimmed name', async () => {
  const user = userEvent.setup();
  openApp('/sign-up', null);

  const name = await screen.findByLabelText('Your name');
  await user.type(name, '   ');
  await user.type(screen.getByLabelText('Email'), 'elin@northbridge.invalid');
  await user.type(screen.getByLabelText('Password'), 'invented-password');
  await user.click(screen.getByRole('button', { name: 'Create account' }));

  expect((await screen.findByRole('alert')).textContent).toContain('Enter your name');
  expect(fake.signUp).not.toHaveBeenCalled();

  await user.clear(name);
  await user.type(name, '  Elin Brandvold ');
  await user.click(screen.getByRole('button', { name: 'Create account' }));

  expect(await screen.findByRole('heading', { name: 'Check your email' })).toBeTruthy();
  expect(fake.signUp).toHaveBeenCalledExactlyOnceWith({
    email: 'elin@northbridge.invalid',
    password: 'invented-password',
    options: { data: { display_name: 'Elin Brandvold' } },
  });
});

test('AC1: active CRC lead sees the navigation for the four screens', async () => {
  openApp('/', { id: 'u1', display_name: 'Mara Lindqvist', status: 'active', is_crc_lead: true });

  const links = within(await screen.findByRole('navigation')).getAllByRole('link');
  expect(links.map((link) => link.textContent)).toEqual(['Board', 'Records', 'Team', 'Admin']);
  expect(screen.getByText('Mara Lindqvist')).toBeTruthy();
  expect(await screen.findByRole('heading', { name: 'Readiness board' })).toBeTruthy();
});
