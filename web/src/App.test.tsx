// AC1 Sign-up, seen from the app (docs/spec.md). These tests check what the app shows.
// Who may read or change what is proven by the database tests in supabase/tests.
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MemoryRouter } from 'react-router';
import { afterEach, beforeEach, expect, test, vi } from 'vitest';
import { App } from './App';
import { fake, resetFake } from './test/fakeSupabase';

type Profile = { id: string; display_name: string; status: 'pending' | 'active'; is_crc_lead: boolean };

vi.mock('./lib/supabase', async () => ({ supabase: (await import('./test/fakeSupabase')).supabase }));

function openApp(path: string, profile: Profile | null) {
  fake.userId = profile?.id ?? null;
  fake.tables = { profiles: profile ? [profile] : [] };
  render(
    <MemoryRouter initialEntries={[path]}>
      <App />
    </MemoryRouter>,
  );
}

beforeEach(resetFake);
afterEach(cleanup);
afterEach(() => vi.unstubAllEnvs());

test('AC1: pending user sees the pending page and no navigation', async () => {
  openApp('/board', { id: 'u1', display_name: 'Sam Okafor', status: 'pending', is_crc_lead: false });

  expect(await screen.findByRole('heading', { name: 'Waiting for approval' })).toBeTruthy();
  expect(screen.queryByRole('navigation')).toBeNull();
  expect(screen.queryByRole('heading', { name: 'Readiness board' })).toBeNull();
});

test('AC1: sign-up without a display name is refused and sends nothing; with a name it sends the trimmed name', async () => {
  vi.stubEnv('VITE_ALLOW_SIGNUP', 'true');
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

// Stubbed in every case, also as unset: Vitest reads the developer's own web/.env.local.
test.each([
  ['unset', undefined],
  ['"false"', 'false'],
  ['"TRUE", not exactly "true"', 'TRUE'],
])('AC1: sign-up link and form are hidden when VITE_ALLOW_SIGNUP is %s', async (_case, value) => {
  vi.stubEnv('VITE_ALLOW_SIGNUP', value);

  openApp('/sign-in', null);
  expect(await screen.findByRole('heading', { name: 'Sign in to SiteReady' })).toBeTruthy();
  expect(screen.queryByRole('link', { name: 'Create an account' })).toBeNull();
  cleanup();

  // The address typed by hand leads to sign-in.
  openApp('/sign-up', null);
  expect(await screen.findByRole('heading', { name: 'Sign in to SiteReady' })).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Create account' })).toBeNull();
});

test('AC1: sign-up link and form are shown when VITE_ALLOW_SIGNUP is "true"', async () => {
  vi.stubEnv('VITE_ALLOW_SIGNUP', 'true');
  const user = userEvent.setup();
  openApp('/sign-in', null);

  await user.click(await screen.findByRole('link', { name: 'Create an account' }));
  expect(await screen.findByRole('button', { name: 'Create account' })).toBeTruthy();
});

test('AC1: active CRC lead sees the navigation for the four screens', async () => {
  openApp('/', { id: 'u1', display_name: 'Mara Lindqvist', status: 'active', is_crc_lead: true });

  const links = within(await screen.findByRole('navigation')).getAllByRole('link');
  expect(links.map((link) => link.textContent)).toEqual(['Board', 'Records', 'Team', 'Admin']);
  expect(screen.getByText('Mara Lindqvist')).toBeTruthy();
  expect(await screen.findByRole('heading', { name: 'Readiness board' })).toBeTruthy();
});
