-- AC3 Records: T11, T12, T13, T19 (docs/spec.md, docs/access-matrix.md).
-- Checks without a T-number: AC3-reads, AC3-records, AC3-versions, AC3-single.
-- Expected to fail in part until the AC3 schema slice lands (tests first).
--
-- Error codes the schema must raise:
--   42501  the caller may not write this row, or the new version does not match the
--          study, record type and owner of the record it supersedes
--   23514  data rules: owner missing, not allowed, or not a site member of the study;
--          superseding a version that is no longer current; expiring before the
--          effective date
--   23505  a second current record of a single-instance type (per study and type, per
--          owner for personal types). Multi-instance types: ip_shipment_receipt,
--          ip_excursion, ip_return, ip_destruction
begin;
select plan(110);

select tests.seed_northbridge();
select tests.seed_records();

-- Extra rows for T13, as postgres: one sign-off and one internal check.
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('cv', 'nurse-cv-1'), tests.user_id('study_staff'), 'owner');
insert into public.internal_checks (record_id, checked_by, note)
values (tests.record_id('protocol', 'v2'), tests.user_id('site_monitor'), 'Checked before CRA visit (fictional)');

-- ---------------------------------------------------------------------------
-- Preconditions as postgres, so the checks below are not vacuous.
-- ---------------------------------------------------------------------------
select is(
  (select count(*) from public.records where study_id = tests.study_id('NB-101')),
  8::bigint, 'AC3-reads: precondition - NB-101 has 8 records');
select results_eq(
  $$select version_label, is_current, supersedes_id from public.records
    where study_id = tests.study_id('NB-101') and record_type = 'protocol' order by version_label$$,
  $$values ('v1'::text, false, null::uuid),
           ('v2', true, tests.record_id('protocol', 'v1'))$$,
  'AC3-versions: precondition - protocol v2 is current and supersedes v1');
select is(
  (select protocol_record_id from public.records where version_label = 'nurse-training-1'),
  tests.record_id('protocol', 'v1'),
  'AC3-records: precondition - the nurse is trained on protocol v1');
select results_eq(
  $$select (select count(*) from public.signoffs where record_id = tests.record_id('cv', 'nurse-cv-1')),
           (select count(*) from public.internal_checks where record_id = tests.record_id('protocol', 'v2'))$$,
  $$values (1::bigint, 1::bigint)$$,
  'T13: precondition - a sign-off and an internal check exist');

-- ---------------------------------------------------------------------------
-- Reads. Each query is unfiltered, so it also proves no other study leaks in (except for
-- the CRC lead, who reads every study, the demo data of supabase/seed.sql included).
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: study CRC reads all shared, IP and personal records of the study');
select tests.authenticate_as('pi');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: PI reads all shared, IP and personal records of the study');
select tests.authenticate_as('site_monitor');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: site monitor reads all shared, IP and personal records of the study');
select tests.authenticate_as('site_qm');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: site QM reads all shared, IP and personal records of the study');
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: sponsor CRA reads all shared, IP and personal records of the study');
select tests.authenticate_as('crc_lead');
select results_eq(
  $$select version_label from public.records where study_id = tests.study_id('NB-101') order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: CRC lead reads all shared, IP and personal records without being a member');

select tests.authenticate_as('study_staff');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('nurse-cv-1'), ('nurse-gcp-1'), ('nurse-training-1'),
           ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: study staff reads shared and IP records, but only their own personal records');
select tests.authenticate_as('pharmacist');
select results_eq(
  $$select version_label from public.records order by version_label collate "C"$$,
  $$values ('ethics-1'::text), ('pharmacist-cv-1'), ('shipment-1'), ('v1'), ('v2')$$,
  'AC3-reads: pharmacist reads shared and IP records, but only their own personal records');
select tests.authenticate_as('crc_b');
select is_empty($$select 1 from public.records$$,
  'AC3-reads: CRC of study B reads no records of study A');

select tests.authenticate_as('crc');
select results_eq(
  $$select version_label, effective_on, expires_on, storage_location, is_current
    from public.records where record_type = 'ethics_approval'$$,
  $$values ('ethics-1'::text, current_date - 25, current_date + 340, 'ISF binder 1, tab 4 (fictional)'::text, true)$$,
  'AC3-reads: study CRC reads version, dates, storage location and current flag');

-- ---------------------------------------------------------------------------
-- T11: the pharmacist cannot create or change a protocol record.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'protocol', 'v3')$$,
  '42501', null, 'T11: pharmacist cannot create a protocol record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T11: pharmacist cannot add a new protocol version');
select throws_ok($$update public.records set storage_location = 'Moved (fictional)'
                   where id = tests.record_id('protocol', 'v2')$$,
  '42501', null, 'T11: pharmacist cannot update a protocol record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x', tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T11: pharmacist cannot retire a protocol by superseding it with an IP record');

-- ---------------------------------------------------------------------------
-- T12: the CRC cannot create or change an IP record.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-x')$$,
  '42501', null, 'T12: study CRC cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-x', tests.record_id('ip_shipment_receipt', 'shipment-1'))$$,
  '42501', null, 'T12: study CRC cannot add a new version of an IP record');
select throws_ok($$update public.records set storage_location = 'Moved (fictional)'
                   where id = tests.record_id('ip_shipment_receipt', 'shipment-1')$$,
  '42501', null, 'T12: study CRC cannot update an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x', tests.record_id('ip_shipment_receipt', 'shipment-1'))$$,
  '42501', null, 'T12: study CRC cannot retire an IP record by superseding it with a study record');

-- ---------------------------------------------------------------------------
-- T19: personal records are entered by the CRC, not by their owner.
-- (The CRC's own records are the exception: access-matrix decision 10.)
-- ---------------------------------------------------------------------------
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'own-x', tests.user_id('study_staff'))$$,
  '42501', null, 'T19: study staff cannot create their own personal record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
                   values (tests.study_id('NB-101'), 'cv', 'own-x', tests.user_id('study_staff'), tests.record_id('cv', 'nurse-cv-1'))$$,
  '42501', null, 'T19: study staff cannot add a new version of their own CV');
select throws_ok($$update public.records set storage_location = 'Moved (fictional)'
                   where id = tests.record_id('cv', 'nurse-cv-1')$$,
  '42501', null, 'T19: study staff cannot update their own CV');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'own-x', tests.user_id('pharmacist'))$$,
  '42501', null, 'T19: pharmacist cannot create their own personal record');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'own-x', tests.user_id('pi'))$$,
  '42501', null, 'T19: PI cannot create their own personal record');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'own-x', tests.user_id('site_monitor'))$$,
  '42501', null, 'T19: site monitor cannot create their own personal record');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'own-x', tests.user_id('site_qm'))$$,
  '42501', null, 'T19: site QM cannot create their own personal record');

-- ---------------------------------------------------------------------------
-- AC3-records: every other refused create of the access matrix.
-- Per role: a shared study record, an IP record, someone else's personal record.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pi');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: PI cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x')$$,
  '42501', null, 'AC3-records: PI cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: PI cannot create a personal record for someone else');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: study staff cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x')$$,
  '42501', null, 'AC3-records: study staff cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: study staff cannot create a personal record for someone else');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: site monitor cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x')$$,
  '42501', null, 'AC3-records: site monitor cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: site monitor cannot create a personal record for someone else');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: site QM cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x')$$,
  '42501', null, 'AC3-records: site QM cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: site QM cannot create a personal record for someone else');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: sponsor CRA cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x')$$,
  '42501', null, 'AC3-records: sponsor CRA cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: sponsor CRA cannot create a personal record for someone else');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: CRC lead cannot create a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'log-x')$$,
  '42501', null, 'AC3-records: CRC lead cannot create an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: CRC lead cannot create a personal record for someone else');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'other-x', tests.user_id('crc'))$$,
  '42501', null, 'AC3-records: pharmacist cannot create a personal record for someone else');
select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x')$$,
  '42501', null, 'AC3-records: CRC of study B cannot create a record in study A');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.records (study_id, record_type, version_label, created_by)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x', tests.user_id('pi'))$$,
  '42501', null, 'AC3-records: study CRC cannot create a record in someone else''s name');

-- ---------------------------------------------------------------------------
-- AC3-records: data rules on the owner (caller: the CRC, who may create these types).
-- ---------------------------------------------------------------------------
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'gcp_training', 'rule-x')$$,
  '23514', null, 'AC3-records: a personal record needs an owner');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'rule-x', tests.user_id('crc_b'))$$,
  '23514', null, 'AC3-records: the owner must be a member of the study');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'rule-x', tests.user_id('sponsor_cra'))$$,
  '23514', null, 'AC3-records: the sponsor CRA has no personal records');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'contract', 'rule-x', tests.user_id('pi'))$$,
  '23514', null, 'AC3-records: a shared study record has no owner');

-- ---------------------------------------------------------------------------
-- AC3-versions: a new version must match the record it supersedes.
-- ---------------------------------------------------------------------------
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'contract', 'contract-x', tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC3-versions: a record cannot supersede one of another type');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
                   values (tests.study_id('NB-101'), 'cv', 'cv-x', tests.user_id('pharmacist'), tests.record_id('cv', 'nurse-cv-1'))$$,
  '42501', null, 'AC3-versions: a record cannot supersede one of another owner');
select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-202'), 'protocol', 'v3', tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC3-versions: a record cannot supersede one of another study');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v1'))$$,
  '23514', null, 'AC3-versions: a version that is no longer current cannot be superseded again');

-- The same attempt by callers who may not write protocols: 42501, so the error code does
-- not reveal whether the superseded record is current.
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v1'))$$,
  '42501', null, 'AC3-versions: pharmacist superseding an old protocol version learns nothing about it');
select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v1'))$$,
  '42501', null, 'AC3-versions: CRC of study B superseding an old protocol version learns nothing about it');
select tests.authenticate_as('crc');

-- ---------------------------------------------------------------------------
-- AC3-single: at most one current record per single-instance type.
-- ---------------------------------------------------------------------------
select throws_ok($$insert into public.records (study_id, record_type, version_label, protocol_record_id)
                   values (tests.study_id('NB-101'), 'ethics_approval', 'ethics-x', tests.record_id('protocol', 'v2'))$$,
  '23505', null, 'AC3-single: a second current ethics approval is refused');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'cv', 'cv-x', tests.user_id('study_staff'))$$,
  '23505', null, 'AC3-single: a second current CV of the same owner is refused');

select tests.clear_authentication();
select results_eq(
  $$select version_label, is_current, storage_location like '%Moved%' from public.records
    where study_id = tests.study_id('NB-101') order by version_label collate "C"$$,
  $$values ('ethics-1'::text, true, false), ('nurse-cv-1', true, false), ('nurse-gcp-1', true, false),
           ('nurse-training-1', true, false), ('pharmacist-cv-1', true, false),
           ('shipment-1', true, false), ('v1', false, false), ('v2', true, false)$$,
  'AC3-records (effect): the refused attempts changed nothing');

-- ---------------------------------------------------------------------------
-- T13: nobody deletes a record, a sign-off or an internal check.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: study CRC cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: study CRC cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: study CRC cannot delete an internal check');
select tests.authenticate_as('pi');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: PI cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: PI cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: PI cannot delete an internal check');
select tests.authenticate_as('study_staff');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: study staff cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: study staff cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: study staff cannot delete an internal check');
select tests.authenticate_as('pharmacist');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: pharmacist cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: pharmacist cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: pharmacist cannot delete an internal check');
select tests.authenticate_as('site_monitor');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: site monitor cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: site monitor cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: site monitor cannot delete an internal check');
select tests.authenticate_as('site_qm');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: site QM cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: site QM cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: site QM cannot delete an internal check');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: sponsor CRA cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: sponsor CRA cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: sponsor CRA cannot delete an internal check');
select tests.authenticate_as('crc_lead');
select throws_ok($$delete from public.records$$,         '42501', null, 'T13: CRC lead cannot delete a record');
select throws_ok($$delete from public.signoffs$$,        '42501', null, 'T13: CRC lead cannot delete a sign-off');
select throws_ok($$delete from public.internal_checks$$, '42501', null, 'T13: CRC lead cannot delete an internal check');

select tests.clear_authentication();
select results_eq(
  $$select (select count(*) from public.records where study_id = tests.study_id('NB-101')),
           (select count(*) from public.signoffs where record_id = tests.record_id('cv', 'nurse-cv-1')),
           (select count(*) from public.internal_checks where record_id = tests.record_id('protocol', 'v2'))$$,
  $$values (8::bigint, 1::bigint, 1::bigint)$$,
  'T13 (effect): all records, the sign-off and the internal check are still there');

-- ---------------------------------------------------------------------------
-- AC3-records: allowed creates.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select lives_ok($$insert into public.records (study_id, record_type, version_label)
                  values (tests.study_id('NB-101'), 'contract', 'contract-1')$$,
  'AC3-records: study CRC creates a shared study record');
select lives_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                  values (tests.study_id('NB-101'), 'cv', 'pi-cv-1', tests.user_id('pi'))$$,
  'AC3-records: study CRC creates a personal record for a member');
select lives_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                  values (tests.study_id('NB-101'), 'cv', 'crc-cv-1', tests.user_id('crc'))$$,
  'AC3-records: study CRC creates their own personal record');
select tests.authenticate_as('pharmacist');
select lives_ok($$insert into public.records (study_id, record_type, version_label)
                  values (tests.study_id('NB-101'), 'ip_storage_log', 'log-1')$$,
  'AC3-records: pharmacist creates an IP record');

select tests.clear_authentication();
select results_eq(
  $$select owner_id, created_by, is_current from public.records where version_label = 'contract-1'$$,
  $$values (null::uuid, tests.user_id('crc'), true)$$,
  'AC3-records (effect): the contract is current and was created by the CRC');
select results_eq(
  $$select owner_id, created_by, is_current from public.records where version_label = 'pi-cv-1'$$,
  $$values (tests.user_id('pi'), tests.user_id('crc'), true)$$,
  'AC3-records (effect): the CV belongs to the PI and was created by the CRC');
select results_eq(
  $$select owner_id, created_by, is_current from public.records where version_label = 'crc-cv-1'$$,
  $$values (tests.user_id('crc'), tests.user_id('crc'), true)$$,
  'AC3-records (effect): the CV belongs to the CRC and was created by the CRC');
select results_eq(
  $$select owner_id, created_by, is_current from public.records where version_label = 'log-1'$$,
  $$values (null::uuid, tests.user_id('pharmacist'), true)$$,
  'AC3-records (effect): the storage log is current and was created by the pharmacist');

-- ---------------------------------------------------------------------------
-- AC3-single: multi-instance types may have several current records.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pharmacist');
select lives_ok($$insert into public.records (study_id, record_type, version_label)
                  values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-2')$$,
  'AC3-single: pharmacist adds a second shipment receipt');
select tests.clear_authentication();
select results_eq(
  $$select version_label, is_current from public.records
    where record_type = 'ip_shipment_receipt' and study_id = tests.study_id('NB-101') order by version_label$$,
  $$values ('shipment-1'::text, true), ('shipment-2', true)$$,
  'AC3-single (effect): both shipment receipts are current');

-- ---------------------------------------------------------------------------
-- AC3-versions: a change is a new row; the old row stays as it was, no longer current.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select lives_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                  values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v2'))$$,
  'AC3-versions: study CRC adds a new protocol version');
select lives_ok($$insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
                  values (tests.study_id('NB-101'), 'cv', 'nurse-cv-2', tests.user_id('study_staff'), tests.record_id('cv', 'nurse-cv-1'))$$,
  'AC3-versions: study CRC adds a new version of a member''s CV');
select tests.authenticate_as('pharmacist');
select lives_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                  values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-1-corrected', tests.record_id('ip_shipment_receipt', 'shipment-1'))$$,
  'AC3-versions: pharmacist adds a new version of an IP record');

select tests.clear_authentication();
select results_eq(
  $$select version_label, is_current from public.records
    where record_type = 'protocol' and study_id = tests.study_id('NB-101') order by version_label$$,
  $$values ('v1'::text, false), ('v2', false), ('v3', true)$$,
  'AC3-versions (effect): only protocol v3 is current');
select results_eq(
  $$select version_label, is_current from public.records
    where record_type = 'cv' and owner_id = tests.user_id('study_staff') order by version_label$$,
  $$values ('nurse-cv-1'::text, false), ('nurse-cv-2', true)$$,
  'AC3-versions (effect): only the new CV of the nurse is current');
select results_eq(
  $$select version_label, is_current from public.records
    where version_label in ('shipment-1', 'shipment-1-corrected') order by version_label$$,
  $$values ('shipment-1'::text, false), ('shipment-1-corrected', true)$$,
  'AC3-versions (effect): only the corrected receipt is current');

-- No update in place, not even by the role that may add new versions.
select tests.authenticate_as('crc');
select throws_ok($$update public.records set storage_location = 'Moved (fictional)'
                   where id = tests.record_id('ethics_approval', 'ethics-1')$$,
  '42501', null, 'AC3-versions: study CRC cannot update a study record in place');
select throws_ok($$update public.records set is_current = true
                   where id = tests.record_id('protocol', 'v1')$$,
  '42501', null, 'AC3-versions: study CRC cannot make an old version current again');
select tests.authenticate_as('pharmacist');
select throws_ok($$update public.records set storage_location = 'Moved (fictional)'
                   where id = tests.record_id('ip_shipment_receipt', 'shipment-1')$$,
  '42501', null, 'AC3-versions: pharmacist cannot update an IP record in place');
select tests.clear_authentication();
select results_eq(
  $$select version_label, effective_on, storage_location from public.records
    where id = tests.record_id('protocol', 'v2')$$,
  $$values ('v2'::text, current_date - 30, 'ISF binder 1, tab 2 (fictional)'::text)$$,
  'AC3-versions (effect): protocol v2 keeps its version, date and storage location');

-- Dates: a record cannot end before it starts. Two types, so that the checks are independent.
select tests.authenticate_as('crc');
select throws_ok($$insert into public.records (study_id, record_type, version_label, effective_on, expires_on)
                   values (tests.study_id('NB-101'), 'source_template', 'dates-x', current_date, current_date - 1)$$,
  '23514', null, 'AC3-records: a record cannot expire before its effective date');
select lives_ok($$insert into public.records (study_id, record_type, version_label, effective_on, expires_on)
                  values (tests.study_id('NB-101'), 'confidentiality_agreement', 'dates-y', current_date, current_date)$$,
  'AC3-records: a record may be valid for a single day');

select * from finish();
rollback;
