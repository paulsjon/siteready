-- Demo data for LOCAL development only. Loaded by `supabase db reset` after the migrations.
-- Never load it into a hosted project (no `supabase db push --include-seed`): the password
-- below is public. Everything is invented.
--
-- All users sign in with the password `northbridge-local-demo`.
--
-- The database tests run on top of this data, so emails (@demo.northbridge.invalid) and
-- study codes (NB-6xx) must stay different from those in supabase/tests/database.

do $$
declare
  demo_password constant text := 'northbridge-local-demo';
  person        record;
  uid           uuid;
  u_lead        uuid;
  u_crc         uuid;
  s_a           uuid;
  s_b           uuid;
begin
  -- Guard: a database with real accounts is not a local demo database.
  if exists (select 1 from auth.users where email is null or email not like '%.invalid') then
    raise exception 'seed.sql is for local development only: this database has other users';
  end if;

  -- Users. The sign-up trigger creates their pending profiles. The empty token columns
  -- are needed: Supabase Auth cannot read nulls there.
  for person in
    select * from (values
      ('crc-lead',     'Mara Lindqvist'),
      ('crc',          'Tobias Renner'),
      ('pi',           'Dr Helena Voss'),
      ('nurse',        'Ines Calder'),
      ('pharmacist',   'Rupert Haldane'),
      ('site-monitor', 'Lena Ostrowski'),
      ('site-qm',      'Felix Amberg'),
      ('sponsor-cra',  'Priya Talwar'),
      ('crc-b',        'Odile Marchetti'),
      ('pending',      'Sam Okafor')
    ) as p (handle, display_name)
  loop
    uid := gen_random_uuid();
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      confirmation_token, recovery_token, email_change, email_change_token_new,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at
    ) values (
      '00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated',
      person.handle || '@demo.northbridge.invalid',
      extensions.crypt(demo_password, extensions.gen_salt('bf')), now(),
      '', '', '', '',
      '{"provider":"email","providers":["email"]}'::jsonb,
      jsonb_build_object('display_name', person.display_name), now(), now()
    );
    insert into auth.identities (
      provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at
    ) values (
      uid::text, uid,
      jsonb_build_object('sub', uid, 'email', person.handle || '@demo.northbridge.invalid', 'email_verified', true),
      'email', now(), now(), now()
    );
  end loop;

  -- Everyone but the pending user is approved.
  update public.profiles p set status = 'active'
  from auth.users u
  where u.id = p.id and u.email like '%@demo.northbridge.invalid'
    and u.email <> 'pending@demo.northbridge.invalid';

  select id into strict u_lead from auth.users where email = 'crc-lead@demo.northbridge.invalid';
  select id into strict u_crc  from auth.users where email = 'crc@demo.northbridge.invalid';
  update public.profiles set is_crc_lead = true where id = u_lead;

  -- Two studies: NB-601 with every study role, NB-602 with its own CRC only.
  insert into public.studies (code, title, status, created_by)
  values ('NB-601', 'Northbridge CRU: heart-failure device pilot (fictional)', 'active', u_lead)
  returning id into s_a;
  insert into public.studies (code, title, status, created_by)
  values ('NB-602', 'Northbridge CRU: asthma inhaler dosing study (fictional)', 'start_up', u_lead)
  returning id into s_b;

  insert into public.memberships (study_id, user_id, role, added_by)
  select m.study_id, u.id, m.role::public.study_role, m.added_by
  from (values
    (s_a, 'crc',          'crc',          u_lead),
    (s_a, 'pi',           'pi',           u_crc),
    (s_a, 'nurse',        'study_staff',  u_crc),
    (s_a, 'pharmacist',   'pharmacist',   u_crc),
    (s_a, 'site-monitor', 'site_monitor', u_crc),
    (s_a, 'site-qm',      'site_qm',      u_crc),
    (s_a, 'sponsor-cra',  'sponsor_cra',  u_crc),
    (s_b, 'crc-b',        'crc',          u_lead)
  ) as m (study_id, handle, role, added_by)
  join auth.users u on u.email = m.handle || '@demo.northbridge.invalid';
end;
$$;
