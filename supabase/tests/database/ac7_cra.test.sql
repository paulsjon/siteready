-- AC7 CRA view: T03, T04, T05, T06, T07 (docs/spec.md, docs/access-matrix.md).
-- The sponsor CRA signs in on the visit morning: they see all records of their study, no
-- other study, no internal checks, and cannot change anything.
--
-- The rules come from AC2-AC6, so this file is expected to pass at once. Each "no rows"
-- check therefore has a precondition or a contrast proving that the rows exist.
begin;
select plan(78);

select tests.seed_northbridge();
select tests.seed_records();

-- ---------------------------------------------------------------------------
-- Study A (NB-101) on the visit morning, prepared by the real roles.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on)
values (tests.study_id('NB-101'), 'protocol_training', 'pharmacist-training-1', tests.user_id('pharmacist'),
        tests.record_id('protocol', 'v2'), current_date - 15);
select tests.authenticate_as('study_staff');
insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner');
select tests.authenticate_as('pharmacist');
insert into public.signoffs (record_id, kind) values
  (tests.record_id('cv', 'pharmacist-cv-1'), 'owner'),
  (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure');
select tests.authenticate_as('site_monitor');
insert into public.internal_checks (record_id, note) values
  (tests.record_id('protocol', 'v2'),   'Before CRA visit (fictional)'),
  (tests.record_id('cv', 'nurse-cv-1'), 'Before CRA visit (fictional)');
select tests.authenticate_as('pi');
insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'));

-- ---------------------------------------------------------------------------
-- Study B (NB-202), as postgres: a row in everything T03 must not show.
-- ---------------------------------------------------------------------------
select tests.clear_authentication();
select tests.create_user('pi_b',      'Dr Casimir Holt');
select tests.create_user('monitor_b', 'Yara Lindholm');
update public.profiles set status = 'active' where id in (tests.user_id('pi_b'), tests.user_id('monitor_b'));
insert into public.memberships (study_id, user_id, role, added_by) values
  (tests.study_id('NB-202'), tests.user_id('pi_b'),      'pi',           tests.user_id('crc_b')),
  (tests.study_id('NB-202'), tests.user_id('monitor_b'), 'site_monitor', tests.user_id('crc_b'));
insert into public.records (study_id, record_type, version_label, effective_on, created_by)
values (tests.study_id('NB-202'), 'protocol', 'study-b-protocol', current_date - 60, tests.user_id('crc_b'));
insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on, created_by) values
  (tests.study_id('NB-202'), 'ethics_approval',     'study-b-ethics',   null, tests.record_id('protocol', 'study-b-protocol'), current_date - 50, tests.user_id('crc_b')),
  (tests.study_id('NB-202'), 'ip_shipment_receipt', 'study-b-shipment', null, null,                                            current_date - 10, tests.user_id('crc_b')),
  (tests.study_id('NB-202'), 'cv',                  'study-b-cv',       tests.user_id('crc_b'), null,                         current_date - 70, tests.user_id('crc_b'));
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('cv', 'study-b-cv'), tests.user_id('crc_b'), 'owner');
insert into public.internal_checks (record_id, checked_by)
values (tests.record_id('protocol', 'study-b-protocol'), tests.user_id('monitor_b'));
insert into public.readiness_signoffs (study_id, signed_by)
values (tests.study_id('NB-202'), tests.user_id('pi_b'));

-- ---------------------------------------------------------------------------
-- Preconditions, so the checks below are not vacuous.
-- ---------------------------------------------------------------------------
select results_eq(
  $$select (select count(*) from public.memberships where study_id = s.id),
           (select count(*) from public.validity_rules where study_id = s.id),
           (select count(*) from public.records where study_id = s.id),
           (select count(*) from public.signoffs where record_id = tests.record_id('cv', 'study-b-cv')),
           (select count(*) from public.readiness_signoffs where study_id = s.id),
           (select count(*) from public.internal_checks where record_id = tests.record_id('protocol', 'study-b-protocol'))
    from public.studies s where s.code = 'NB-202'$$,
  $$values (3::bigint, 18::bigint, 4::bigint, 1::bigint, 1::bigint, 1::bigint)$$,
  'T03: precondition - study B has rows in every table');
select tests.authenticate_as('crc_b');
select results_eq(
  $$select exists (select 1 from public.readiness_items where study_id = tests.study_id('NB-202')),
           exists (select 1 from public.readiness_summary where study_id = tests.study_id('NB-202')),
           exists (select 1 from public.internal_check_panel where study_id = tests.study_id('NB-202'))$$,
  $$values (true, true, true)$$,
  'T03: precondition - the CRC of study B sees it in all three views');
select tests.clear_authentication();
select is(
  (select count(*) from public.internal_checks c join public.records r on r.id = c.record_id
   where r.study_id = tests.study_id('NB-101')),
  2::bigint, 'T04: precondition - study A has two internal checks');
select results_eq(
  $$select r.version_label, (select count(*) from public.signoffs s where s.record_id = r.id)
    from public.records r
    where r.study_id = tests.study_id('NB-101') and r.owner_id = tests.user_id('pharmacist')
    order by r.version_label$$,
  $$values ('pharmacist-cv-1'::text, 1::bigint), ('pharmacist-training-1', 0)$$,
  'T07: precondition - the pharmacist has a signed CV and a training');

-- ---------------------------------------------------------------------------
-- T05: the CRA reads everything of their study but the internal checks.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select code, status::text from public.studies$$,
  $$values ('NB-101'::text, 'active'::text)$$,
  'T05: sponsor CRA reads their study and its status, and no other study');
select results_eq(
  $$select study_id, user_id, role::text from public.memberships$$,
  $$values (tests.study_id('NB-101'), tests.user_id('sponsor_cra'), 'sponsor_cra'::text)$$,
  'T05: sponsor CRA reads their own membership');
select results_eq(
  $$select study_id, count(*) from public.validity_rules group by study_id$$,
  $$values (tests.study_id('NB-101'), 18::bigint)$$,
  'T05: sponsor CRA reads the validity rules of their study');
select results_eq(
  $$select version_label from public.records where record_class = 'shared_study' order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('v1'), ('v2')$$,
  'T05: sponsor CRA reads all shared study records');
select results_eq(
  $$select version_label from public.records where record_class = 'shared_ip'$$,
  $$values ('shipment-1'::text)$$,
  'T05: sponsor CRA reads the IP records');
select results_eq(
  $$select version_label from public.records where record_class = 'personal' order by version_label collate "C"$$,
  $$values ('nurse-cv-1'::text), ('nurse-gcp-1'), ('nurse-training-1'), ('pharmacist-cv-1'), ('pharmacist-training-1')$$,
  'T05: sponsor CRA reads all personal records');
select results_eq(
  $$select version_label, effective_on, expires_on, storage_location, protocol_record_id
    from public.records where record_type = 'ethics_approval'$$,
  $$values ('ethics-1'::text, current_date - 25, current_date + 340, 'ISF binder 1, tab 4 (fictional)'::text,
            tests.record_id('protocol', 'v2'))$$,
  'T05: sponsor CRA reads version, dates, storage location and protocol link');
select results_eq(
  $$select r.version_label, s.signer_id, s.kind::text
    from public.signoffs s join public.records r on r.id = s.record_id
    order by r.version_label collate "C"$$,
  $$values ('nurse-cv-1'::text, tests.user_id('study_staff'), 'owner'::text),
           ('pharmacist-cv-1', tests.user_id('pharmacist'), 'owner'),
           ('shipment-1', tests.user_id('pharmacist'), 'ip_closure')$$,
  'T05: sponsor CRA reads the sign-offs with signer and kind');
select results_eq(
  $$select study_id, signed_by, voided_at from public.readiness_signoffs$$,
  $$values (tests.study_id('NB-101'), tests.user_id('pi'), null::timestamptz)$$,
  'T05: sponsor CRA reads the PI''s active readiness sign-off');
select results_eq(
  $$select study_id, readiness_pct, gap_count, critical_gap from public.readiness_summary$$,
  $$values (tests.study_id('NB-101'), 20.1, 25::bigint, true)$$,
  'T05: sponsor CRA reads the readiness summary - 20.1 %, 25 gaps, critical flag');
select results_eq(
  $$select count(*), count(owner_id) from public.readiness_items$$,
  $$values (30::bigint, 20::bigint)$$,
  'T05: sponsor CRA reads all 30 readiness items, 20 of them personal');

-- ---------------------------------------------------------------------------
-- T04: no internal checks for the CRA (the refused user of the demo).
-- ---------------------------------------------------------------------------
select tests.authenticate_as('site_monitor');
select results_eq(
  $$select count(*), count(checked_at) from public.internal_check_panel$$,
  $$values (8::bigint, 2::bigint)$$,
  'T04: contrast - the site monitor sees 8 current records in the panel, 2 of them checked');
select tests.authenticate_as('sponsor_cra');
select is_empty($$select 1 from public.internal_checks$$, 'T04: sponsor CRA reads no internal checks');
select is_empty($$select 1 from public.internal_check_panel$$, 'T04: sponsor CRA gets no rows from the check panel');

-- ---------------------------------------------------------------------------
-- T03: a member of study A reads nothing of study B.
-- ---------------------------------------------------------------------------
select is_empty($$select 1 from public.studies where code = 'NB-202'$$, 'T03: sponsor CRA does not read study B');
select is_empty($$select 1 from public.memberships where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA reads no memberships of study B');
select is_empty($$select 1 from public.validity_rules where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA reads no validity rules of study B');
select is_empty($$select 1 from public.records where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA reads no records of study B');
select is_empty($$select 1 from public.signoffs where record_id = tests.record_id('cv', 'study-b-cv')$$, 'T03: sponsor CRA reads no sign-offs of study B');
select is_empty($$select 1 from public.readiness_signoffs where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA reads no readiness sign-off of study B');
select is_empty($$select 1 from public.internal_checks where record_id = tests.record_id('protocol', 'study-b-protocol')$$, 'T03: sponsor CRA reads no internal checks of study B');
select is_empty($$select 1 from public.profiles where id in (tests.user_id('crc_b'), tests.user_id('pi_b'), tests.user_id('monitor_b'))$$, 'T03: sponsor CRA reads no profiles of study B''s members');
select is_empty($$select 1 from public.readiness_items where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA reads no readiness items of study B');
select is_empty($$select 1 from public.readiness_summary where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA reads no readiness summary of study B');
select is_empty($$select 1 from public.internal_check_panel where study_id = tests.study_id('NB-202')$$, 'T03: sponsor CRA gets no panel rows of study B');

select tests.authenticate_as('study_staff');
select is_empty($$select 1 from public.studies where code = 'NB-202'$$, 'T03: study staff does not read study B');
select is_empty($$select 1 from public.memberships where study_id = tests.study_id('NB-202')$$, 'T03: study staff reads no memberships of study B');
select is_empty($$select 1 from public.validity_rules where study_id = tests.study_id('NB-202')$$, 'T03: study staff reads no validity rules of study B');
select is_empty($$select 1 from public.records where study_id = tests.study_id('NB-202')$$, 'T03: study staff reads no records of study B');
select is_empty($$select 1 from public.signoffs where record_id = tests.record_id('cv', 'study-b-cv')$$, 'T03: study staff reads no sign-offs of study B');
select is_empty($$select 1 from public.readiness_signoffs where study_id = tests.study_id('NB-202')$$, 'T03: study staff reads no readiness sign-off of study B');
select is_empty($$select 1 from public.internal_checks where record_id = tests.record_id('protocol', 'study-b-protocol')$$, 'T03: study staff reads no internal checks of study B');
select is_empty($$select 1 from public.profiles where id in (tests.user_id('crc_b'), tests.user_id('pi_b'), tests.user_id('monitor_b'))$$, 'T03: study staff reads no profiles of study B''s members');
select is_empty($$select 1 from public.readiness_items where study_id = tests.study_id('NB-202')$$, 'T03: study staff reads no readiness items of study B');
select is_empty($$select 1 from public.readiness_summary where study_id = tests.study_id('NB-202')$$, 'T03: study staff reads no readiness summary of study B');
select is_empty($$select 1 from public.internal_check_panel where study_id = tests.study_id('NB-202')$$, 'T03: study staff gets no panel rows of study B');

-- ---------------------------------------------------------------------------
-- T06: the CRA changes nothing.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('sponsor_cra');

-- Records
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'cra-x')$$,
  '42501', null, 'T06: sponsor CRA cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'cra-x')$$,
  '42501', null, 'T06: sponsor CRA cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'cra-x', tests.user_id('pharmacist'))$$,
  '42501', null, 'T06: sponsor CRA cannot create a personal record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T06: sponsor CRA cannot add a new protocol version');
select throws_ok($$update public.records set storage_location = 'Moved (fictional)'$$,
  '42501', null, 'T06: sponsor CRA cannot update a record');
select throws_ok($$delete from public.records$$, '42501', null, 'T06: sponsor CRA cannot delete a record');

-- Sign-offs, readiness sign-offs, internal checks
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T06: sponsor CRA cannot sign a record');
select throws_ok($$update public.signoffs set voided_at = now()$$, '42501', null, 'T06: sponsor CRA cannot void a sign-off');
select throws_ok($$delete from public.signoffs$$, '42501', null, 'T06: sponsor CRA cannot delete a sign-off');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T06: sponsor CRA cannot sign study readiness');
select throws_ok($$update public.readiness_signoffs set voided_at = now()$$, '42501', null, 'T06: sponsor CRA cannot void the readiness sign-off');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'T06: sponsor CRA cannot delete the readiness sign-off');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T06: sponsor CRA cannot record an internal check');
select throws_ok($$update public.internal_checks set note = 'Changed (fictional)'$$, '42501', null, 'T06: sponsor CRA cannot update an internal check');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T06: sponsor CRA cannot delete an internal check');

-- Study set-up
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('crc_b'), 'study_staff')$$,
  '42501', null, 'T06: sponsor CRA cannot add a member');
select throws_ok($$update public.memberships set role = 'crc'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('sponsor_cra')$$,
  '42501', null, 'T06: sponsor CRA cannot change their own role');
select throws_ok($$delete from public.memberships$$, '42501', null, 'T06: sponsor CRA cannot delete a membership');
select throws_ok($$insert into public.studies (code, title) values ('NB-999', 'Refused study (fictional)')$$,
  '42501', null, 'T06: sponsor CRA cannot create a study');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'T06: sponsor CRA cannot change the study status');
select throws_ok($$delete from public.studies$$, '42501', null, 'T06: sponsor CRA cannot delete a study');
select throws_ok($$insert into public.validity_rules (study_id, record_type, tier, needs_signoff)
                   values (tests.study_id('NB-101'), 'cv', 1, false)$$,
  '42501', null, 'T06: sponsor CRA cannot create a validity rule');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'T06: sponsor CRA cannot change a validity rule');
select throws_ok($$delete from public.validity_rules$$, '42501', null, 'T06: sponsor CRA cannot delete a validity rule');

-- Accounts and reference list
select throws_ok($$insert into public.profiles (id, display_name) values (gen_random_uuid(), 'Nobody (fictional)')$$,
  '42501', null, 'T06: sponsor CRA cannot create a profile');
select throws_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  '42501', null, 'T06: sponsor CRA cannot approve a user');
select throws_ok($$update public.profiles set is_crc_lead = true where id = tests.user_id('sponsor_cra')$$,
  '42501', null, 'T06: sponsor CRA cannot make themselves CRC lead');
select throws_ok($$delete from public.profiles$$, '42501', null, 'T06: sponsor CRA cannot delete a profile');
select throws_ok($$insert into public.record_types (code, name, class, default_tier)
                   values ('cra_x', 'Refused type (fictional)', 'shared_study', 1)$$,
  '42501', null, 'T06: sponsor CRA cannot create a record type');
select throws_ok($$update public.record_types set default_tier = 1$$, '42501', null, 'T06: sponsor CRA cannot change a record type');
select throws_ok($$delete from public.record_types$$, '42501', null, 'T06: sponsor CRA cannot delete a record type');

select tests.clear_authentication();
select results_eq(
  $$select s.status::text,
           (select count(*) from public.records where study_id = s.id),
           (select count(*) from public.signoffs g join public.records r on r.id = g.record_id
            where r.study_id = s.id and g.voided_at is null),
           (select count(*) from public.internal_checks c join public.records r on r.id = c.record_id where r.study_id = s.id),
           (select count(*) from public.memberships where study_id = s.id),
           (select count(*) from public.readiness_signoffs where study_id = s.id and voided_at is null),
           (select validity_days from public.validity_rules where study_id = s.id and record_type = 'cv')
    from public.studies s where s.code = 'NB-101'$$,
  $$values ('active'::text, 9::bigint, 3::bigint, 2::bigint, 7::bigint, 1::bigint, null::integer)$$,
  'T06 (effect): study A is exactly as before');

-- ---------------------------------------------------------------------------
-- T07: study staff and pharmacist do not read each other's personal records.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('study_staff');
select is_empty($$select 1 from public.records where record_type = 'cv' and owner_id = tests.user_id('pharmacist')$$,
  'T07: study staff does not read a colleague''s CV');
select is_empty($$select 1 from public.records where record_type = 'protocol_training' and owner_id = tests.user_id('pharmacist')$$,
  'T07: study staff does not read a colleague''s training');
select is_empty($$select 1 from public.signoffs where record_id = tests.record_id('cv', 'pharmacist-cv-1')$$,
  'T07: study staff does not read the sign-off on a colleague''s CV');
select is_empty($$select 1 from public.readiness_items where owner_id = tests.user_id('pharmacist')$$,
  'T07: study staff does not see a colleague''s items on the board');
select results_eq(
  $$select version_label from public.records where record_class = 'personal' order by version_label collate "C"$$,
  $$values ('nurse-cv-1'::text), ('nurse-gcp-1'), ('nurse-training-1')$$,
  'T07: contrast - study staff reads exactly their own personal records');
select tests.authenticate_as('pharmacist');
select is_empty($$select 1 from public.records where owner_id = tests.user_id('study_staff')$$,
  'T07: pharmacist does not read the nurse''s personal records');

select * from finish();
rollback;
