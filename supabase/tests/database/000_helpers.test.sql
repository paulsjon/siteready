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

-- Looks up a fixture record by type and version label. Labels are unique per type in the
-- fixture; `strict` raises if a test makes one ambiguous.
create or replace function tests.record_id(type_code text, label text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rid uuid;
begin
  select r.id into strict rid
  from public.records r
  where r.record_type = type_code and r.version_label = label;
  return rid;
exception
  when no_data_found then
    raise exception 'tests.record_id: unknown fixture record % %', type_code, label;
end;
$$;

-- Records for study NB-101. Everything is invented. Call after tests.seed_northbridge(),
-- inside the test's transaction. Runs as postgres. The nurse is the `study_staff` user.
-- Dates are relative to today, so the fixture does not expire as time passes.
create or replace function tests.seed_records()
returns void
language plpgsql
set search_path = ''
as $$
declare
  s_a          uuid := tests.study_id('NB-101');
  u_crc        uuid := tests.user_id('crc');
  u_nurse      uuid := tests.user_id('study_staff');
  u_pharmacist uuid := tests.user_id('pharmacist');
  r_v1         uuid;
  r_v2         uuid;
begin
  -- Protocol v1, then v2 superseding it.
  insert into public.records (study_id, record_type, version_label, effective_on, storage_location, created_by)
  values (s_a, 'protocol', 'v1', current_date - 300, 'ISF binder 1, tab 2 (fictional)', u_crc)
  returning id into r_v1;

  insert into public.records (study_id, record_type, version_label, effective_on, storage_location, supersedes_id, created_by)
  values (s_a, 'protocol', 'v2', current_date - 30, 'ISF binder 1, tab 2 (fictional)', r_v1, u_crc)
  returning id into r_v2;

  -- Touches no row once the schema's supersede trigger exists.
  update public.records set is_current = false where id = r_v1 and is_current;

  -- Ethics approval of the current protocol version.
  insert into public.records (study_id, record_type, version_label, protocol_record_id, effective_on, expires_on, storage_location, created_by)
  values (s_a, 'ethics_approval', 'ethics-1', r_v2, current_date - 25, current_date + 340, 'ISF binder 1, tab 4 (fictional)', u_crc);

  -- Personal records, entered by the CRC.
  insert into public.records (study_id, record_type, owner_id, version_label, effective_on, expires_on, storage_location, created_by) values
    (s_a, 'cv',           u_nurse,      'nurse-cv-1',      current_date - 200, null,               'ISF binder 2, tab 1 (fictional)', u_crc),
    (s_a, 'gcp_training', u_nurse,      'nurse-gcp-1',     current_date - 200, current_date + 530, 'ISF binder 2, tab 3 (fictional)', u_crc),
    (s_a, 'cv',           u_pharmacist, 'pharmacist-cv-1', current_date - 180, null,               'ISF binder 2, tab 1 (fictional)', u_crc);

  -- The nurse is trained on protocol v1 only, which v2 has superseded.
  insert into public.records (study_id, record_type, owner_id, version_label, protocol_record_id, effective_on, storage_location, created_by)
  values (s_a, 'protocol_training', u_nurse, 'nurse-training-1', r_v1, current_date - 190, 'ISF binder 2, tab 5 (fictional)', u_crc);

  -- IP record, entered by the pharmacist.
  insert into public.records (study_id, record_type, version_label, effective_on, storage_location, created_by)
  values (s_a, 'ip_shipment_receipt', 'shipment-1', current_date - 20, 'Pharmacy file, tab 1 (fictional)', u_pharmacist);
end;
$$;

-- Study NB-404 for the readiness board. Everything is invented. Call after
-- tests.seed_northbridge(), inside the test's transaction. Runs as postgres.
-- Rebuilds the worked example of docs/spec.md: 20 required items, total weight 40
-- (personal: 4 members x CV 2, GCP 2, protocol training 3 = 28; shared: 8 items = 12).
-- Everything is present, valid and signed, except:
--   ethics approval missing, the nurse trained on the previous protocol version,
--   the PI's CV unsigned, the pharmacist's GCP certificate ending in 20 days.
create or replace function tests.seed_board()
returns void
language plpgsql
set search_path = ''
as $$
declare
  u_lead  uuid := tests.user_id('crc_lead');
  u_crc   uuid := tests.user_id('crc');
  u_pharm uuid := tests.user_id('pharmacist');
  s       uuid;
  r_v2    uuid;
  r_v3    uuid;
  handle  text;
  u       uuid;
begin
  insert into public.studies (code, title, status, created_by)
  values ('NB-404', 'Northbridge CRU: readiness board example (fictional)', 'start_up', u_lead)
  returning id into s;

  -- Four members with personal records; the site QM and the sponsor CRA add no items.
  insert into public.memberships (study_id, user_id, role, added_by) values
    (s, u_crc,                        'crc',         u_lead),
    (s, tests.user_id('pi'),          'pi',          u_crc),
    (s, tests.user_id('study_staff'), 'study_staff', u_crc),
    (s, u_pharm,                      'pharmacist',  u_crc),
    (s, tests.user_id('site_qm'),     'site_qm',     u_crc),
    (s, tests.user_id('sponsor_cra'), 'sponsor_cra', u_crc);

  -- The CRC's adjustments that bring the example to 20 items and weight 40.
  update public.validity_rules set required_in = '{}'
  where study_id = s and record_type = 'delegation_entry';
  update public.validity_rules set tier = 1
  where study_id = s and record_type in ('contract', 'source_template');
  update public.validity_rules set tier = 1, required_in = '{start_up,active,close_out}'
  where study_id = s and record_type = 'ip_storage_log';

  -- Protocol v2, superseded by v3.
  insert into public.records (study_id, record_type, version_label, effective_on, created_by)
  values (s, 'protocol', 'b-v2', current_date - 200, u_crc)
  returning id into r_v2;
  insert into public.records (study_id, record_type, version_label, effective_on, supersedes_id, created_by)
  values (s, 'protocol', 'b-v3', current_date - 20, r_v2, u_crc)
  returning id into r_v3;

  -- The other shared records, except the ethics approval.
  insert into public.records (study_id, record_type, version_label, effective_on, created_by) values
    (s, 'confidentiality_agreement', 'b-nda',         current_date - 220, u_crc),
    (s, 'feasibility',               'b-feasibility', current_date - 210, u_crc),
    (s, 'contract',                  'b-contract',    current_date - 190, u_crc),
    (s, 'source_template',           'b-source',      current_date - 180, u_crc),
    (s, 'ip_handling_instructions',  'b-ip-handling', current_date - 170, u_pharm),
    (s, 'ip_storage_log',            'b-ip-storage',  current_date - 160, u_pharm);

  -- Personal records, labelled b-<handle>-cv, -gcp and -training.
  foreach handle in array array['crc', 'pi', 'study_staff', 'pharmacist'] loop
    u := tests.user_id(handle);
    insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on, expires_on, created_by) values
      (s, 'cv',                'b-' || handle || '-cv',       u, null, current_date - 150, null, u_crc),
      (s, 'gcp_training',      'b-' || handle || '-gcp',      u, null, current_date - 150,
         current_date + case when handle = 'pharmacist' then 20 else 500 end, u_crc),
      (s, 'protocol_training', 'b-' || handle || '-training', u,
         case when handle = 'study_staff' then r_v2 else r_v3 end, current_date - 15, null, u_crc);
  end loop;

  insert into public.signoffs (record_id, signer_id, kind)
  select r.id, r.owner_id, 'owner'
  from public.records r
  where r.study_id = s and r.owner_id is not null and r.version_label <> 'b-pi-cv';
end;
$$;

-- Callable while the session role is switched; the writers stay postgres-only.
grant usage on schema tests to anon, authenticated;
grant execute on all functions in schema tests to anon, authenticated;
revoke execute on function tests.create_user(text, text) from public, anon, authenticated;
revoke execute on function tests.seed_northbridge() from public, anon, authenticated;
revoke execute on function tests.seed_records() from public, anon, authenticated;
revoke execute on function tests.seed_board() from public, anon, authenticated;

begin;
select plan(8);
select has_function('tests', 'user_id',              array['text'], 'SETUP: tests.user_id exists');
select has_function('tests', 'authenticate_as',      array['text'], 'SETUP: tests.authenticate_as exists');
select has_function('tests', 'authenticate_as_anon',                'SETUP: tests.authenticate_as_anon exists');
select has_function('tests', 'clear_authentication',                'SETUP: tests.clear_authentication exists');
select has_function('tests', 'seed_northbridge',                    'SETUP: tests.seed_northbridge exists');
select has_function('tests', 'seed_records',                        'SETUP: tests.seed_records exists');
select has_function('tests', 'seed_board',                          'SETUP: tests.seed_board exists');
select has_function('tests', 'record_id',    array['text', 'text'], 'SETUP: tests.record_id exists');
select * from finish();
rollback;
