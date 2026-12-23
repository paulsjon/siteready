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

-- Records of NB-601, like the example in docs/spec.md: everything required is present and
-- signed, except
--   missing:  ethics approval of protocol v3 (critical)
--   outdated: the nurse's protocol training, still on v2 (critical)
--   unsigned: the PI's CV
--   open:     one IP excursion (critical)
--   expiring: the pharmacist's GCP certificate, in 20 days (a warning, no gap)
-- Board: 65 of 75 points, 86.7 %, 4 gaps, critical flag on. No readiness sign-off, so the
-- PI can give it in the demo. Labels start with `demo-`: the tests look records up by label.
do $$
declare
  s        uuid;
  u_crc    uuid;
  u_pi     uuid;
  u_nurse  uuid;
  u_pharm  uuid;
  u_mon    uuid;
  u_qm     uuid;
  r_v2     uuid;
  r_v3     uuid;
  member   record;
begin
  select id into strict s from public.studies where code = 'NB-601';
  select id into strict u_crc   from auth.users where email = 'crc@demo.northbridge.invalid';
  select id into strict u_pi    from auth.users where email = 'pi@demo.northbridge.invalid';
  select id into strict u_nurse from auth.users where email = 'nurse@demo.northbridge.invalid';
  select id into strict u_pharm from auth.users where email = 'pharmacist@demo.northbridge.invalid';
  select id into strict u_mon   from auth.users where email = 'site-monitor@demo.northbridge.invalid';
  select id into strict u_qm    from auth.users where email = 'site-qm@demo.northbridge.invalid';

  -- Protocol v2, replaced by v3.
  insert into public.records (study_id, record_type, version_label, effective_on, storage_location, created_by)
  values (s, 'protocol', 'demo-v2', current_date - 200, 'ISF binder 1, tab 2 (fictional)', u_crc)
  returning id into r_v2;
  insert into public.records (study_id, record_type, version_label, effective_on, storage_location, supersedes_id, created_by)
  values (s, 'protocol', 'demo-v3', current_date - 14, 'ISF binder 1, tab 2 (fictional)', r_v2, u_crc)
  returning id into r_v3;

  -- Other shared records.
  insert into public.records (study_id, record_type, version_label, state, effective_on, storage_location, created_by) values
    (s, 'confidentiality_agreement', 'demo-nda',            null,   current_date - 300, 'ISF binder 1, tab 1 (fictional)',   u_crc),
    (s, 'feasibility',               'demo-feasibility',    null,   current_date - 290, 'ISF binder 1, tab 1 (fictional)',   u_crc),
    (s, 'contract',                  'demo-contract',       null,   current_date - 220, 'ISF binder 1, tab 5 (fictional)',   u_crc),
    (s, 'source_template',           'demo-source',         null,   current_date - 180, 'ISF binder 1, tab 6 (fictional)',   u_crc),
    (s, 'ip_handling_instructions',  'demo-ip-handling',    null,   current_date - 170, 'Pharmacy file, tab 1 (fictional)',  u_pharm),
    (s, 'ip_shipment_receipt',       'demo-shipment-1',     null,   current_date - 150, 'Pharmacy file, tab 2 (fictional)',  u_pharm),
    (s, 'ip_accountability_log',     'demo-accountability', null,   current_date - 150, 'Pharmacy file, tab 3 (fictional)',  u_pharm),
    (s, 'ip_storage_log',            'demo-storage',        null,   current_date - 150, 'Pharmacy file, tab 4 (fictional)',  u_pharm),
    (s, 'ip_excursion',              'demo-excursion-1',    'open', current_date - 3,   'Pharmacy file, tab 5 (fictional)',  u_pharm);

  -- Personal records of the five members who need them.
  for member in
    select u.id, split_part(u.email, '@', 1) as handle
    from auth.users u where u.id in (u_crc, u_pi, u_nurse, u_pharm, u_mon)
  loop
    insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on, expires_on, storage_location, created_by) values
      (s, 'cv',                'demo-' || member.handle || '-cv',         member.id, null, current_date - 160, null,
         'ISF binder 2, tab 1 (fictional)', u_crc),
      (s, 'gcp_training',      'demo-' || member.handle || '-gcp',        member.id, null, current_date - 160,
         current_date + case when member.id = u_pharm then 20 else 500 end, 'ISF binder 2, tab 3 (fictional)', u_crc),
      (s, 'protocol_training', 'demo-' || member.handle || '-training',   member.id,
         case when member.id = u_nurse then r_v2 else r_v3 end, current_date - 10, null, 'ISF binder 2, tab 5 (fictional)', u_crc),
      (s, 'delegation_entry',  'demo-' || member.handle || '-delegation', member.id, null, current_date - 150, null,
         'ISF binder 2, tab 7 (fictional)', u_crc);
  end loop;

  -- Owner sign-offs, all but the PI's CV.
  insert into public.signoffs (record_id, signer_id, kind)
  select r.id, r.owner_id, 'owner'
  from public.records r
  where r.study_id = s and r.record_type in ('cv', 'gcp_training', 'protocol_training')
    and r.version_label <> 'demo-pi-cv';

  -- Delegation entries: CRC, then member, then PI.
  insert into public.signoffs (record_id, signer_id, kind)
  select r.id, u_crc, 'delegation_creator' from public.records r
  where r.study_id = s and r.record_type = 'delegation_entry';
  insert into public.signoffs (record_id, signer_id, kind)
  select r.id, r.owner_id, 'delegation_member' from public.records r
  where r.study_id = s and r.record_type = 'delegation_entry';
  insert into public.signoffs (record_id, signer_id, kind)
  select r.id, u_pi, 'delegation_approver' from public.records r
  where r.study_id = s and r.record_type = 'delegation_entry';

  -- Internal checks: the site monitor's, and the site QM's of the monitor's own CV.
  insert into public.internal_checks (record_id, checked_by, checked_at, note)
  select r.id, c.checked_by, now() - c.age, c.note
  from (values
    ('demo-v3',              u_mon, interval '2 days', 'Version and date match the binder (fictional)'),
    ('demo-nurse-cv',        u_mon, interval '2 days', null),
    ('demo-site-monitor-cv', u_qm,  interval '1 day',  'Complete (fictional)')
  ) as c (label, checked_by, age, note)
  join public.records r on r.study_id = s and r.version_label = c.label;
end;
$$;
