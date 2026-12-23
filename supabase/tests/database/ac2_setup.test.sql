-- AC2 Study set-up: T15, T23, T24 (docs/spec.md, docs/access-matrix.md).
-- Checks without a T-number: AC2-members, AC2-status, AC2-rules.
-- Expected to fail in part until the AC2 schema slice lands (tests first).
--
-- Refused updates of rows the caller can read expect 42501, not a silent 0 rows.
-- Rows the caller cannot read (crc_b on NB-101) are filtered by RLS: no error, no effect.
--
-- Assumptions confirmed by Jon (2026-12-23):
--   1. The study CRC cannot appoint another CRC.
--   2. The CRC lead cannot make themselves study CRC.
--   3. Adding a `crc` is the CRC lead's only membership write.
begin;
select plan(95);

select tests.seed_northbridge();

-- Extra fixture for this file: two active users without a membership, one study without members.
select tests.create_user('new_staff', 'Jonah Whitlock');
select tests.create_user('new_crc',   'Greta Sandoval');
update public.profiles set status = 'active'
where id in (tests.user_id('new_staff'), tests.user_id('new_crc'));
insert into public.studies (code, title, status, created_by)
values ('NB-303', 'Northbridge CRU: new feasibility study (fictional)', 'feasibility', tests.user_id('crc_lead'));

-- ---------------------------------------------------------------------------
-- Preconditions as postgres, so the checks below are not vacuous.
-- ---------------------------------------------------------------------------
select is(
  (select count(*) from public.profiles
   where id in (tests.user_id('new_staff'), tests.user_id('new_crc')) and status = 'active'),
  2::bigint, 'T24: precondition - both new users are active');
select is_empty(
  $$select 1 from public.memberships where user_id in (tests.user_id('new_staff'), tests.user_id('new_crc'))$$,
  'T24: precondition - neither new user has a membership');
select is_empty(
  $$select 1 from public.memberships where study_id = tests.study_id('NB-303')$$,
  'T24: precondition - NB-303 has no members');
select is_empty(
  $$select 1 from public.memberships where user_id = tests.user_id('crc_lead')$$,
  'T23: precondition - CRC lead is a member of no study');
select results_eq(
  $$select user_id, role::text from public.memberships where study_id = tests.study_id('NB-202')$$,
  $$values (tests.user_id('crc_b'), 'crc'::text)$$,
  'T23: precondition - NB-202 has exactly one membership, its CRC');
select is(
  (select count(*) from public.validity_rules where study_id = tests.study_id('NB-202')),
  18::bigint, 'T23: precondition - NB-202 has 18 validity rules');
select is(
  (select count(*) from public.memberships where study_id = tests.study_id('NB-101')),
  7::bigint, 'AC2-members: precondition - NB-101 has 7 memberships');
select results_eq(
  $$select code, status::text from public.studies where code in ('NB-101', 'NB-202') order by code$$,
  $$values ('NB-101'::text, 'active'::text), ('NB-202'::text, 'start_up'::text)$$,
  'AC2-status: precondition - NB-101 is active, NB-202 is in start-up');
select results_eq(
  $$select count(*), count(validity_days) filter (where record_type = 'cv')
    from public.validity_rules where study_id = tests.study_id('NB-101')$$,
  $$values (18::bigint, 0::bigint)$$,
  'AC2-rules: precondition - NB-101 has 18 rules and no validity period on cv');

-- ---------------------------------------------------------------------------
-- Reads. Each query is unfiltered, so it also proves no other study leaks in.
-- ---------------------------------------------------------------------------

-- CRC and PI see every membership of the study.
select tests.authenticate_as('crc');
select results_eq(
  $$select m.study_id, m.user_id, m.role::text from public.memberships m order by m.role$$,
  $$values (tests.study_id('NB-101'), tests.user_id('crc'),          'crc'::text),
           (tests.study_id('NB-101'), tests.user_id('pi'),           'pi'),
           (tests.study_id('NB-101'), tests.user_id('study_staff'),  'study_staff'),
           (tests.study_id('NB-101'), tests.user_id('pharmacist'),   'pharmacist'),
           (tests.study_id('NB-101'), tests.user_id('site_monitor'), 'site_monitor'),
           (tests.study_id('NB-101'), tests.user_id('site_qm'),      'site_qm'),
           (tests.study_id('NB-101'), tests.user_id('sponsor_cra'),  'sponsor_cra')$$,
  'AC2-members: study CRC reads all memberships of their study only');
select tests.authenticate_as('pi');
select results_eq(
  $$select m.study_id, m.user_id, m.role::text from public.memberships m order by m.role$$,
  $$values (tests.study_id('NB-101'), tests.user_id('crc'),          'crc'::text),
           (tests.study_id('NB-101'), tests.user_id('pi'),           'pi'),
           (tests.study_id('NB-101'), tests.user_id('study_staff'),  'study_staff'),
           (tests.study_id('NB-101'), tests.user_id('pharmacist'),   'pharmacist'),
           (tests.study_id('NB-101'), tests.user_id('site_monitor'), 'site_monitor'),
           (tests.study_id('NB-101'), tests.user_id('site_qm'),      'site_qm'),
           (tests.study_id('NB-101'), tests.user_id('sponsor_cra'),  'sponsor_cra')$$,
  'AC2-members: PI reads all memberships of their study only');

-- Everyone else sees only their own.
select tests.authenticate_as('study_staff');
select results_eq(
  $$select study_id, user_id from public.memberships$$,
  $$values (tests.study_id('NB-101'), tests.user_id('study_staff'))$$,
  'AC2-members: study staff reads only their own membership');
select tests.authenticate_as('pharmacist');
select results_eq(
  $$select study_id, user_id from public.memberships$$,
  $$values (tests.study_id('NB-101'), tests.user_id('pharmacist'))$$,
  'AC2-members: pharmacist reads only their own membership');
select tests.authenticate_as('site_monitor');
select results_eq(
  $$select study_id, user_id from public.memberships$$,
  $$values (tests.study_id('NB-101'), tests.user_id('site_monitor'))$$,
  'AC2-members: site monitor reads only their own membership');
select tests.authenticate_as('site_qm');
select results_eq(
  $$select study_id, user_id from public.memberships$$,
  $$values (tests.study_id('NB-101'), tests.user_id('site_qm'))$$,
  'AC2-members: site QM reads only their own membership');
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select study_id, user_id from public.memberships$$,
  $$values (tests.study_id('NB-101'), tests.user_id('sponsor_cra'))$$,
  'AC2-members: sponsor CRA reads only their own membership');

-- Study status and validity rules: every member reads those of their own study.
select tests.authenticate_as('crc');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: study CRC reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: study CRC reads the validity rules of their study only');
select tests.authenticate_as('pi');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: PI reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: PI reads the validity rules of their study only');
select tests.authenticate_as('study_staff');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: study staff reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: study staff reads the validity rules of their study only');
select tests.authenticate_as('pharmacist');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: pharmacist reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: pharmacist reads the validity rules of their study only');
select tests.authenticate_as('site_monitor');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: site monitor reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: site monitor reads the validity rules of their study only');
select tests.authenticate_as('site_qm');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: site QM reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: site QM reads the validity rules of their study only');
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select code, status::text from public.studies$$, $$values ('NB-101'::text, 'active'::text)$$,
  'AC2-status: sponsor CRA reads the status of their study only');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'AC2-rules: sponsor CRA reads the validity rules of their study only');

-- ---------------------------------------------------------------------------
-- T15: nobody changes their own role or membership.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select throws_ok($$update public.memberships set role = 'pi'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('crc')$$,
  '42501', null, 'T15: study CRC cannot change their own role');
select tests.authenticate_as('pi');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('pi')$$,
  '42501', null, 'T15: PI cannot change their own role');
select tests.authenticate_as('study_staff');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('study_staff')$$,
  '42501', null, 'T15: study staff cannot change their own role');
select tests.authenticate_as('pharmacist');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('pharmacist')$$,
  '42501', null, 'T15: pharmacist cannot change their own role');
select tests.authenticate_as('site_monitor');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('site_monitor')$$,
  '42501', null, 'T15: site monitor cannot change their own role');
select tests.authenticate_as('site_qm');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('site_qm')$$,
  '42501', null, 'T15: site QM cannot change their own role');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('sponsor_cra')$$,
  '42501', null, 'T15: sponsor CRA cannot change their own role');

select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('crc_b'), 'study_staff')$$,
  '42501', null, 'T15: CRC of study B cannot add themselves to study A');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('crc_lead'), 'crc')$$,
  '42501', null, 'T15: CRC lead cannot make themselves study CRC');

select tests.clear_authentication();
select results_eq(
  $$select m.user_id, m.role::text from public.memberships m
    where m.study_id = tests.study_id('NB-101') order by m.role$$,
  $$values (tests.user_id('crc'),          'crc'::text),
           (tests.user_id('pi'),           'pi'),
           (tests.user_id('study_staff'),  'study_staff'),
           (tests.user_id('pharmacist'),   'pharmacist'),
           (tests.user_id('site_monitor'), 'site_monitor'),
           (tests.user_id('site_qm'),      'site_qm'),
           (tests.user_id('sponsor_cra'),  'sponsor_cra')$$,
  'T15 (effect): all roles in NB-101 are unchanged');

-- ---------------------------------------------------------------------------
-- T23: the CRC lead reads a study they are not a member of, but cannot change it.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc_lead');
select results_eq(
  $$select status::text from public.studies where code = 'NB-202'$$,
  $$values ('start_up'::text)$$,
  'T23: CRC lead reads NB-202 and its status without being a member');
select results_eq(
  $$select user_id, role::text from public.memberships where study_id = tests.study_id('NB-202')$$,
  $$values (tests.user_id('crc_b'), 'crc'::text)$$,
  'T23: CRC lead reads the memberships of NB-202 without being a member');
select is(
  (select count(*) from public.validity_rules where study_id = tests.study_id('NB-202')),
  18::bigint, 'T23: CRC lead reads the validity rules of NB-202 without being a member');

select throws_ok($$update public.studies set status = 'active' where id = tests.study_id('NB-202')$$,
  '42501', null, 'T23: CRC lead cannot change the status of NB-202');
select throws_ok($$update public.memberships set role = 'pi'
                   where study_id = tests.study_id('NB-202') and user_id = tests.user_id('crc_b')$$,
  '42501', null, 'T23: CRC lead cannot change a membership of NB-202');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-202'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T23: CRC lead cannot add study staff to NB-202');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-202') and record_type = 'cv'$$,
  '42501', null, 'T23: CRC lead cannot change a validity rule of NB-202');

select tests.clear_authentication();
select is((select status::text from public.studies where code = 'NB-202'), 'start_up',
  'T23 (effect): the status of NB-202 is unchanged');
select results_eq(
  $$select user_id, role::text from public.memberships where study_id = tests.study_id('NB-202')$$,
  $$values (tests.user_id('crc_b'), 'crc'::text)$$,
  'T23 (effect): the memberships of NB-202 are unchanged');
select results_eq(
  $$select validity_days from public.validity_rules
    where study_id = tests.study_id('NB-202') and record_type = 'cv'$$,
  $$values (null::integer)$$,
  'T23 (effect): the cv rule of NB-202 is unchanged');

-- ---------------------------------------------------------------------------
-- T24: only the study CRC adds team members; the CRC lead only adds the study CRC.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pi');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: PI cannot add a member');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: study staff cannot add a member');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: pharmacist cannot add a member');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: site monitor cannot add a member');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: site QM cannot add a member');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: sponsor CRA cannot add a member');
select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: CRC of study B cannot add a member to study A');

select tests.authenticate_as('crc');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'crc')$$,
  '42501', null, 'T24: study CRC cannot appoint another CRC');
select throws_ok($$insert into public.memberships (study_id, user_id, role, added_by)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff', tests.user_id('pi'))$$,
  '42501', null, 'T24: study CRC cannot add a member in someone else''s name');

select tests.clear_authentication();
select is_empty(
  $$select 1 from public.memberships where user_id = tests.user_id('new_staff')$$,
  'T24 (effect): the new user has no membership after the refused attempts');

select tests.authenticate_as('crc');
select lives_ok($$insert into public.memberships (study_id, user_id, role)
                  values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  'T24: study CRC adds a member to their study');
select tests.clear_authentication();
select results_eq(
  $$select study_id, role::text, added_by from public.memberships where user_id = tests.user_id('new_staff')$$,
  $$values (tests.study_id('NB-101'), 'study_staff'::text, tests.user_id('crc'))$$,
  'T24 (effect): the new member is study staff in NB-101, added by the CRC');

-- Changing another member's role: the study CRC only, and never to CRC.
select tests.authenticate_as('pi');
select throws_ok($$update public.memberships set role = 'pharmacist'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_staff')$$,
  '42501', null, 'T24: PI cannot change another member''s role');
select tests.authenticate_as('crc');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_staff')$$,
  '42501', null, 'T24: study CRC cannot promote a member to CRC');
select lives_ok($$update public.memberships set role = 'pharmacist'
                  where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_staff')$$,
  'T24: study CRC changes another member''s role');
select tests.clear_authentication();
select results_eq(
  $$select role::text from public.memberships
    where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_staff')$$,
  $$values ('pharmacist'::text)$$,
  'T24 (effect): the member''s role is changed');

-- CRC lead on NB-303, a study without members.
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('new_staff'), 'pi')$$,
  '42501', null, 'T24: CRC lead cannot add a PI');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T24: CRC lead cannot add study staff');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('new_staff'), 'pharmacist')$$,
  '42501', null, 'T24: CRC lead cannot add a pharmacist');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('new_staff'), 'site_monitor')$$,
  '42501', null, 'T24: CRC lead cannot add a site monitor');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('new_staff'), 'site_qm')$$,
  '42501', null, 'T24: CRC lead cannot add a site QM');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-303'), tests.user_id('new_staff'), 'sponsor_cra')$$,
  '42501', null, 'T24: CRC lead cannot add a sponsor CRA');
select lives_ok($$insert into public.memberships (study_id, user_id, role)
                  values (tests.study_id('NB-303'), tests.user_id('new_crc'), 'crc')$$,
  'T24: CRC lead adds the study CRC');
select tests.clear_authentication();
select results_eq(
  $$select user_id, role::text, added_by from public.memberships where study_id = tests.study_id('NB-303')$$,
  $$values (tests.user_id('new_crc'), 'crc'::text, tests.user_id('crc_lead'))$$,
  'T24 (effect): the CRC added by the CRC lead is the only member of NB-303');

-- A study can have two CRCs (the CRC lead adds them); neither may demote the other.
-- Setup as postgres: a second CRC in NB-101.
insert into public.memberships (study_id, user_id, role, added_by)
values (tests.study_id('NB-101'), tests.user_id('new_crc'), 'crc', tests.user_id('crc_lead'));
select tests.authenticate_as('crc');
select throws_ok($$update public.memberships set role = 'study_staff'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_crc')$$,
  '42501', null, 'T24: study CRC cannot demote a second CRC');

-- ---------------------------------------------------------------------------
-- AC2-status: only the study CRC changes the study status.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pi');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'AC2-status: PI cannot change the study status');
select tests.authenticate_as('study_staff');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'AC2-status: study staff cannot change the study status');
select tests.authenticate_as('pharmacist');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'AC2-status: pharmacist cannot change the study status');
select tests.authenticate_as('site_monitor');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'AC2-status: site monitor cannot change the study status');
select tests.authenticate_as('site_qm');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'AC2-status: site QM cannot change the study status');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'AC2-status: sponsor CRA cannot change the study status');
select tests.authenticate_as('crc_b');
select lives_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  'AC2-status: for the CRC of study B, study A is hidden, so the update matches no row');
select tests.clear_authentication();
select is((select status::text from public.studies where code = 'NB-101'), 'active',
  'AC2-status (effect): the status of NB-101 is unchanged after the refused attempts');

select tests.authenticate_as('crc');
select lives_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  'AC2-status: study CRC changes the study status');
select tests.clear_authentication();
select is((select status::text from public.studies where code = 'NB-101'), 'close_out',
  'AC2-status (effect): NB-101 is in close-out');

-- ---------------------------------------------------------------------------
-- AC2-rules: only the study CRC changes the validity rules.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pi');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'AC2-rules: PI cannot change a validity rule');
select tests.authenticate_as('study_staff');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'AC2-rules: study staff cannot change a validity rule');
select tests.authenticate_as('pharmacist');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'AC2-rules: pharmacist cannot change a validity rule');
select tests.authenticate_as('site_monitor');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'AC2-rules: site monitor cannot change a validity rule');
select tests.authenticate_as('site_qm');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'AC2-rules: site QM cannot change a validity rule');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'AC2-rules: sponsor CRA cannot change a validity rule');
select tests.authenticate_as('crc_b');
select lives_ok($$update public.validity_rules set validity_days = 730
                  where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  'AC2-rules: for the CRC of study B, study A is hidden, so the update matches no row');
select tests.clear_authentication();
select results_eq(
  $$select validity_days from public.validity_rules
    where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  $$values (null::integer)$$,
  'AC2-rules (effect): the cv rule of NB-101 is unchanged after the refused attempts');

select tests.authenticate_as('crc');
select lives_ok($$update public.validity_rules set validity_days = 730
                  where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  'AC2-rules: study CRC changes a validity rule');
select tests.clear_authentication();
select results_eq(
  $$select validity_days from public.validity_rules
    where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  $$values (730)$$,
  'AC2-rules (effect): the cv rule of NB-101 is 730 days');

select * from finish();
rollback;
