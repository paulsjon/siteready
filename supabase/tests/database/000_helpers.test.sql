-- Test-only helpers and the shared fixture for SiteReady pgTAP tests.
-- NOT a migration: only `supabase test db` runs this file, so nothing here reaches
-- a hosted project. It runs first (alphabetical order) and, unlike the AC files,
-- is not rolled back, so schema `tests` persists for the files that follow.
-- Idempotent: safe to run on every `supabase test db`.
--
-- Function bodies are PL/pgSQL on purpose: they are not checked against app tables
-- until they are called, so this file loads even before the schema exists.

create extension if not exists pgtap with schema extensions;
create schema if not exists tests;

-- Creates an auth user; the sign-up trigger is expected to create a pending profile.
create or replace function tests.create_user(handle text, display_name text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  uid uuid := gen_random_uuid();
begin
  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) values (
    '00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated',
    handle || '@northbridge.invalid', '', now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('display_name', display_name), now(), now()
  );
  return uid;
end;
$$;

-- Looks up a fixture user by handle. Security definer so it still works after the
-- session role has been switched to anon or authenticated (they cannot read auth.users).
create or replace function tests.user_id(handle text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  uid uuid;
begin
  select u.id into uid from auth.users u where u.email = handle || '@northbridge.invalid';
  if uid is null then
    raise exception 'tests.user_id: unknown fixture user %', handle;
  end if;
  return uid;
end;
$$;

-- Looks up a fixture study by code (for later AC files).
create or replace function tests.study_id(study_code text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  sid uuid;
begin
  select s.id into sid from public.studies s where s.code = study_code;
  if sid is null then
    raise exception 'tests.study_id: unknown fixture study %', study_code;
  end if;
  return sid;
end;
$$;

-- Act as a fixture user: role authenticated + JWT claims, local to the transaction.
create or replace function tests.authenticate_as(handle text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  uid uuid := tests.user_id(handle);
begin
  perform set_config('role', 'authenticated', true);
  perform set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', uid,
      'role', 'authenticated',
      'email', handle || '@northbridge.invalid'
    )::text,
    true
  );
end;
$$;

-- Act as an anonymous visitor.
create or replace function tests.authenticate_as_anon()
returns void
language plpgsql
set search_path = ''
as $$
begin
  perform set_config('role', 'anon', true);
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
end;
$$;

-- Back to the session user (postgres), for setup and preconditions only.
create or replace function tests.clear_authentication()
returns void
language plpgsql
set search_path = ''
as $$
begin
  perform set_config('role', 'none', true);
  perform set_config('request.jwt.claims', '', true);
end;
$$;

-- Shared fixture. Everything is invented.
-- Site: Northbridge Clinical Research Unit (v1 has no sites table; the site is implicit).
-- Runs as postgres: setup deliberately bypasses RLS. Call it inside the test's transaction.
create or replace function tests.seed_northbridge()
returns void
language plpgsql
set search_path = ''
as $$
declare
  u_lead         uuid := tests.create_user('crc_lead',     'Mara Lindqvist');
  u_crc          uuid := tests.create_user('crc',          'Tobias Renner');
  u_pi           uuid := tests.create_user('pi',           'Dr Helena Voss');
  u_staff        uuid := tests.create_user('study_staff',  'Ines Calder');
  u_pharmacist   uuid := tests.create_user('pharmacist',   'Rupert Haldane');
  u_monitor      uuid := tests.create_user('site_monitor', 'Lena Ostrowski');
  u_qm           uuid := tests.create_user('site_qm',      'Felix Amberg');
  u_cra          uuid := tests.create_user('sponsor_cra',  'Priya Talwar');
  u_crc_b        uuid := tests.create_user('crc_b',        'Odile Marchetti');
  u_pending      uuid := tests.create_user('pending',      'Sam Okafor');
  s_a            uuid;
  s_b            uuid;
begin
  -- Approve the fixture users except the pending one (never touch other profiles);
  -- make the CRC lead.
  update public.profiles set status = 'active'
  where id in (u_lead, u_crc, u_pi, u_staff, u_pharmacist, u_monitor, u_qm, u_cra, u_crc_b);
  update public.profiles set is_crc_lead = true where id = u_lead;

  insert into public.studies (code, title, status, created_by)
  values ('NB-101', 'Northbridge CRU: heart-failure device pilot (fictional)', 'active', u_lead)
  returning id into s_a;

  insert into public.studies (code, title, status, created_by)
  values ('NB-202', 'Northbridge CRU: asthma inhaler dosing study (fictional)', 'start_up', u_lead)
  returning id into s_b;

  -- Study A: one user per study role. The CRC lead adds the CRC; the CRC adds the rest.
  insert into public.memberships (study_id, user_id, role, added_by) values
    (s_a, u_crc,        'crc',          u_lead),
    (s_a, u_pi,         'pi',           u_crc),
    (s_a, u_staff,      'study_staff',  u_crc),
    (s_a, u_pharmacist, 'pharmacist',   u_crc),
    (s_a, u_monitor,    'site_monitor', u_crc),
    (s_a, u_qm,         'site_qm',      u_crc),
    (s_a, u_cra,        'sponsor_cra',  u_crc);

  -- Study B: its own CRC, member of B only (for cross-study tests).
  insert into public.memberships (study_id, user_id, role, added_by) values
    (s_b, u_crc_b, 'crc', u_lead);
end;
$$;

-- Callable while the session role is switched; the writers stay postgres-only.
grant usage on schema tests to anon, authenticated;
grant execute on all functions in schema tests to anon, authenticated;
revoke execute on function tests.create_user(text, text) from public, anon, authenticated;
revoke execute on function tests.seed_northbridge() from public, anon, authenticated;

begin;
select plan(5);
select has_function('tests', 'user_id',              array['text'], 'SETUP: tests.user_id exists');
select has_function('tests', 'authenticate_as',      array['text'], 'SETUP: tests.authenticate_as exists');
select has_function('tests', 'authenticate_as_anon',                'SETUP: tests.authenticate_as_anon exists');
select has_function('tests', 'clear_authentication',                'SETUP: tests.clear_authentication exists');
select has_function('tests', 'seed_northbridge',                    'SETUP: tests.seed_northbridge exists');
select * from finish();
rollback;
