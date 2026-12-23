-- NAMES: who reads whose name (docs/access-matrix.md, decision 11).
-- Expected to fail in part until the member_names schema slice lands (tests first).
--
-- Rules (Jon, 2026-12-23):
--   1. An active user reads the names of all members of studies they are a member of,
--      whatever the member's account status: signatures stay attributable (GCP, ALCOA).
--   2. An active CRC of at least one study also reads the names of all active users, to
--      add members. No other study role gets this directory.
--   3. The CRC lead reads all profiles; pending users and users without a study read only
--      their own.
--   4. Sign-up without a name never stores the email address as the name.
--
-- A policy opens whole rows, so status, is_crc_lead and created_at of these people are
-- readable too (accepted). The column check at the end fails if profiles gets a new
-- column: decide first whether co-members may read it.
begin;
select plan(51);

select tests.seed_northbridge();
select tests.seed_records();

-- An active user without a study, and a pending user without a study.
select tests.create_user('newcomer',  'Elin Brandvold');
select tests.create_user('pending_b', 'Jonah Whitlock');
update public.profiles set status = 'active' where id = tests.user_id('newcomer');

-- The site monitor works in both studies; the pending user is a member of NB-101.
select tests.authenticate_as('crc_b');
insert into public.memberships (study_id, user_id, role)
values (tests.study_id('NB-202'), tests.user_id('site_monitor'), 'site_monitor');
select tests.authenticate_as('crc');
insert into public.memberships (study_id, user_id, role)
values (tests.study_id('NB-101'), tests.user_id('pending'), 'sponsor_cra');

-- Signatures and checks in NB-101, by the real roles.
insert into public.records (study_id, record_type, version_label, owner_id, effective_on)
values (tests.study_id('NB-101'), 'cv', 'monitor-cv-1', tests.user_id('site_monitor'), current_date - 90);
select tests.authenticate_as('study_staff');
insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner');
select tests.authenticate_as('pharmacist');
insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure');
select tests.authenticate_as('site_monitor');
insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'));
select tests.authenticate_as('site_qm');
insert into public.internal_checks (record_id) values (tests.record_id('cv', 'monitor-cv-1'));
select tests.authenticate_as('pi');
insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'));

-- ---------------------------------------------------------------------------
-- Preconditions
-- ---------------------------------------------------------------------------
select tests.clear_authentication();
prepare member_count(text) as
  select count(*), count(*) filter (where p.status = 'active')
  from public.memberships m join public.profiles p on p.id = m.user_id
  where m.study_id = tests.study_id($1);
select results_eq($$execute member_count('NB-101')$$, $$values (8::bigint, 7::bigint)$$,
  'NAMES: precondition - NB-101 has 8 members, 7 of them active');
select results_eq($$execute member_count('NB-202')$$, $$values (2::bigint, 2::bigint)$$,
  'NAMES: precondition - NB-202 has 2 members');

-- ---------------------------------------------------------------------------
-- Who reads which names: always the complete list. now() is constant in this transaction,
-- so created_at limits the list to this test's users.
-- ---------------------------------------------------------------------------
prepare names as
  select display_name from public.profiles where created_at = now() order by display_name collate "C";

select tests.authenticate_as('sponsor_cra');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Priya Talwar',
                        'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: sponsor CRA reads the names of all NB-101 members, the pending one included, and no others');
select tests.authenticate_as('study_staff');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Priya Talwar',
                        'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: study staff reads the names of all NB-101 members and no others');
select tests.authenticate_as('pharmacist');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Priya Talwar',
                        'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: pharmacist reads the names of all NB-101 members and no others');
select tests.authenticate_as('pi');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Priya Talwar',
                        'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: PI reads the names of all NB-101 members and no others');
select tests.authenticate_as('site_qm');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Priya Talwar',
                        'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: site QM reads the names of all NB-101 members and no others');
select tests.authenticate_as('site_monitor');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Odile Marchetti',
                        'Priya Talwar', 'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: site monitor, a member of both studies, reads the names of both teams');

select tests.authenticate_as('crc');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Elin Brandvold', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski',
                        'Mara Lindqvist', 'Odile Marchetti', 'Priya Talwar', 'Rupert Haldane', 'Sam Okafor',
                        'Tobias Renner'])$$,
  'NAMES: CRC of NB-101 reads all active users and their own pending member, not other pending users');
select tests.authenticate_as('crc_b');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Elin Brandvold', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski',
                        'Mara Lindqvist', 'Odile Marchetti', 'Priya Talwar', 'Rupert Haldane', 'Tobias Renner'])$$,
  'NAMES: CRC of NB-202 reads all active users, not the pending member of NB-101');
select tests.authenticate_as('crc_lead');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Elin Brandvold', 'Felix Amberg', 'Ines Calder', 'Jonah Whitlock',
                        'Lena Ostrowski', 'Mara Lindqvist', 'Odile Marchetti', 'Priya Talwar', 'Rupert Haldane',
                        'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: CRC lead reads all profiles');

select tests.authenticate_as('newcomer');
select results_eq('names', $$values ('Elin Brandvold'::text)$$,
  'NAMES: an active user without a study reads only their own profile');
select tests.authenticate_as('pending');
select results_eq('names', $$values ('Sam Okafor'::text)$$,
  'NAMES: a pending user reads only their own profile, even as a member of a study');
select tests.authenticate_as_anon();
select throws_ok($$select display_name from public.profiles$$, '42501', null,
  'NAMES: anonymous visitor is refused profiles');

-- ---------------------------------------------------------------------------
-- The directory of active users is for study CRCs only.
-- ---------------------------------------------------------------------------
prepare outsiders as
  select display_name from public.profiles where id in (tests.user_id('newcomer'), tests.user_id('crc_lead'));

select tests.authenticate_as('study_staff');
select is_empty('outsiders', 'NAMES: study staff reads no active users outside their studies');
select tests.authenticate_as('pharmacist');
select is_empty('outsiders', 'NAMES: pharmacist reads no active users outside their studies');
select tests.authenticate_as('site_monitor');
select is_empty('outsiders', 'NAMES: site monitor reads no active users outside their studies');
select tests.authenticate_as('site_qm');
select is_empty('outsiders', 'NAMES: site QM reads no active users outside their studies');
select tests.authenticate_as('sponsor_cra');
select is_empty('outsiders', 'NAMES: sponsor CRA reads no active users outside their studies');
select tests.authenticate_as('pi');
select is_empty('outsiders', 'NAMES: PI reads no active users outside their studies');

-- ---------------------------------------------------------------------------
-- Board items: owners with a name, of all items that have an owner.
-- ---------------------------------------------------------------------------
prepare item_names as
  select count(*), count(p.display_name)
  from public.readiness_items i left join public.profiles p on p.id = i.owner_id
  where i.study_id = tests.study_id('NB-101') and i.owner_id is not null;

select tests.authenticate_as('crc');
select results_eq('item_names', $$values (20::bigint, 20::bigint)$$, 'NAMES: study CRC sees a name for all 20 personal items');
select tests.authenticate_as('pi');
select results_eq('item_names', $$values (20::bigint, 20::bigint)$$, 'NAMES: PI sees a name for all 20 personal items');
select tests.authenticate_as('site_monitor');
select results_eq('item_names', $$values (20::bigint, 20::bigint)$$, 'NAMES: site monitor sees a name for all 20 personal items');
select tests.authenticate_as('site_qm');
select results_eq('item_names', $$values (20::bigint, 20::bigint)$$, 'NAMES: site QM sees a name for all 20 personal items');
select tests.authenticate_as('sponsor_cra');
select results_eq('item_names', $$values (20::bigint, 20::bigint)$$, 'NAMES: sponsor CRA sees a name for all 20 personal items');
select tests.authenticate_as('crc_lead');
select results_eq('item_names', $$values (20::bigint, 20::bigint)$$, 'NAMES: CRC lead sees a name for all 20 personal items');
select tests.authenticate_as('study_staff');
select results_eq('item_names', $$values (4::bigint, 4::bigint)$$, 'NAMES: study staff sees their name on their own 4 items');
select tests.authenticate_as('pharmacist');
select results_eq('item_names', $$values (4::bigint, 4::bigint)$$, 'NAMES: pharmacist sees their name on their own 4 items');

-- ---------------------------------------------------------------------------
-- Signatures: record sign-offs and the PI's readiness sign-off.
-- ---------------------------------------------------------------------------
prepare signature_names as
  select p.display_name
  from (
    select s.signer_id from public.signoffs s join public.records r on r.id = s.record_id
    where r.study_id = tests.study_id('NB-101')
    union all
    select g.signed_by from public.readiness_signoffs g where g.study_id = tests.study_id('NB-101')
  ) x
  left join public.profiles p on p.id = x.signer_id
  order by p.display_name collate "C";

select tests.authenticate_as('crc');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: study CRC sees who signed');
select tests.authenticate_as('pi');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: PI sees who signed');
select tests.authenticate_as('site_monitor');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: site monitor sees who signed');
select tests.authenticate_as('site_qm');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: site QM sees who signed');
select tests.authenticate_as('sponsor_cra');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: sponsor CRA sees who signed');
select tests.authenticate_as('crc_lead');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: CRC lead sees who signed');
select tests.authenticate_as('study_staff');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: study staff sees who signed the records they can read');
select tests.authenticate_as('pharmacist');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Rupert Haldane'])$$,
  'NAMES: pharmacist sees who signed the records they can read');

-- ---------------------------------------------------------------------------
-- Internal-check panel, for the roles that may see it.
-- ---------------------------------------------------------------------------
prepare checker_names as
  select p.display_name
  from public.internal_check_panel c left join public.profiles p on p.id = c.checked_by
  where c.study_id = tests.study_id('NB-101') and c.checked_by is not null
  order by p.display_name collate "C";

select tests.authenticate_as('crc');
select results_eq('checker_names', $$select unnest(array['Felix Amberg', 'Lena Ostrowski'])$$, 'NAMES: study CRC sees who checked');
select tests.authenticate_as('pi');
select results_eq('checker_names', $$select unnest(array['Felix Amberg', 'Lena Ostrowski'])$$, 'NAMES: PI sees who checked');
select tests.authenticate_as('site_monitor');
select results_eq('checker_names', $$select unnest(array['Felix Amberg', 'Lena Ostrowski'])$$, 'NAMES: site monitor sees who checked');
select tests.authenticate_as('site_qm');
select results_eq('checker_names', $$select unnest(array['Felix Amberg', 'Lena Ostrowski'])$$, 'NAMES: site QM sees who checked');
select tests.authenticate_as('crc_lead');
select results_eq('checker_names', $$select unnest(array['Felix Amberg', 'Lena Ostrowski'])$$, 'NAMES: CRC lead sees who checked');

-- ---------------------------------------------------------------------------
-- No new write rights.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select throws_ok($$update public.profiles set display_name = 'Changed (fictional)' where id = tests.user_id('study_staff')$$,
  '42501', null, 'NAMES: study CRC cannot change a member''s name');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$update public.profiles set status = 'pending' where id = tests.user_id('study_staff')$$,
  '42501', null, 'NAMES: sponsor CRA cannot set a member to pending');
select tests.authenticate_as('study_staff');
select throws_ok($$update public.profiles set display_name = 'Changed (fictional)' where id = tests.user_id('study_staff')$$,
  '42501', null, 'NAMES: study staff cannot change their own name');

-- ---------------------------------------------------------------------------
-- Inactive members: their name stays, their own access ends.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc_lead');
update public.profiles set status = 'pending' where id = tests.user_id('study_staff');

select tests.authenticate_as('sponsor_cra');
select results_eq('names',
  $$select unnest(array['Dr Helena Voss', 'Felix Amberg', 'Ines Calder', 'Lena Ostrowski', 'Priya Talwar',
                        'Rupert Haldane', 'Sam Okafor', 'Tobias Renner'])$$,
  'NAMES: sponsor CRA still reads the nurse''s name after the nurse is set to pending');
select results_eq('signature_names', $$select unnest(array['Dr Helena Voss', 'Ines Calder', 'Rupert Haldane'])$$,
  'NAMES: the signature of an inactive member stays attributable');
select tests.authenticate_as('study_staff');
select results_eq('names', $$values ('Ines Calder'::text)$$,
  'NAMES: an inactive member reads only their own profile');
select tests.authenticate_as('crc_b');
select is_empty($$select 1 from public.profiles where id = tests.user_id('study_staff')$$,
  'NAMES: an inactive user is not in the directory of a CRC who shares no study with them');

select tests.authenticate_as('crc_lead');
update public.profiles set status = 'pending' where id = tests.user_id('crc_b');
select tests.authenticate_as('crc_b');
select results_eq('names', $$values ('Odile Marchetti'::text)$$,
  'NAMES: an inactive CRC loses the directory and reads only their own profile');

-- ---------------------------------------------------------------------------
-- Safeguards
-- ---------------------------------------------------------------------------
select tests.clear_authentication();
select columns_are('public', 'profiles', array['id', 'display_name', 'status', 'is_crc_lead', 'created_at'],
  'NAMES: profiles has no other columns, because co-members can read all of them');
select tests.create_user('unnamed', null);
select is(
  (select display_name from public.profiles where id = tests.user_id('unnamed')),
  'Unnamed user ' || left(tests.user_id('unnamed')::text, 8),
  'NAMES: sign-up without a name stores a neutral name, not the email address');

select * from finish();
rollback;
