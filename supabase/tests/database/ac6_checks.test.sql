-- AC6 Internal checks: T08, T16, T17 (docs/spec.md, docs/access-matrix.md).
-- Checks without a T-number: AC6-version, AC6-record, AC6-append, AC6-panel.
-- Expected to fail in part until the AC6 schema slice lands (tests first).
--
-- Error codes: 42501 for a caller who may not check this record, 23514 for a check on a
-- superseded version by someone who may.
--
-- Decisions (Jon, 2026-12-23):
--   1. A record may be checked repeatedly. All checks are kept, the panel shows the latest.
--   2. A check counts for the version it was made on; a new version is unchecked.
--   3. A site monitor checks everything but their own records, another monitor's included.
--      The site QM checks the records of the study's site monitors and nothing else.
begin;
select plan(57);

select tests.seed_northbridge();
select tests.seed_records();

-- Personal records of the site monitor (GCP in two versions) and the site QM.
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, owner_id, effective_on) values
  (tests.study_id('NB-101'), 'cv',           'monitor-cv-1',  tests.user_id('site_monitor'), current_date - 90),
  (tests.study_id('NB-101'), 'gcp_training', 'monitor-gcp-1', tests.user_id('site_monitor'), current_date - 400),
  (tests.study_id('NB-101'), 'cv',           'qm-cv-1',       tests.user_id('site_qm'),      current_date - 90);
insert into public.records (study_id, record_type, version_label, owner_id, effective_on, supersedes_id)
values (tests.study_id('NB-101'), 'gcp_training', 'monitor-gcp-2', tests.user_id('site_monitor'), current_date - 30,
        tests.record_id('gcp_training', 'monitor-gcp-1'));

-- As postgres: a record in study B, and four earlier checks in study A. now() is the same
-- throughout the transaction, so earlier checks need an earlier date.
select tests.clear_authentication();
insert into public.records (study_id, record_type, version_label, effective_on, created_by)
values (tests.study_id('NB-202'), 'protocol', 'nb202-v1', current_date - 50, tests.user_id('crc_b'));
insert into public.internal_checks (record_id, checked_by, checked_at, note) values
  (tests.record_id('protocol', 'v2'),        tests.user_id('site_monitor'), now() - interval '10 days', 'Before CRA visit (fictional)'),
  (tests.record_id('cv', 'nurse-cv-1'),      tests.user_id('site_monitor'), now() - interval '5 days',  null),
  (tests.record_id('cv', 'pharmacist-cv-1'), tests.user_id('site_monitor'), now() - interval '5 days',  null),
  (tests.record_id('cv', 'monitor-cv-1'),    tests.user_id('site_qm'),      now() - interval '3 days',  null);

-- Reads the panel view with the caller's rights. A direct query on a missing view would
-- abort the file, so before the schema slice this returns no rows. Rolled back at the end.
create function tests.panel(study_code text)
returns table (record_type text, version_label text, checked_by uuid, checked_at timestamptz)
language plpgsql
stable
set search_path = ''
as $$
begin
  return query execute
    'select p.record_type, p.version_label, p.checked_by, p.checked_at
     from public.internal_check_panel p where p.study_id = $1'
    using tests.study_id(study_code);
exception
  when undefined_table then return;
end;
$$;
grant execute on function tests.panel(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Preconditions as postgres, so the checks below are not vacuous.
-- ---------------------------------------------------------------------------
select results_eq(
  $$select count(*), count(*) filter (where r.owner_id in (tests.user_id('study_staff'), tests.user_id('pharmacist')))
    from public.internal_checks c join public.records r on r.id = c.record_id
    where r.study_id = tests.study_id('NB-101')$$,
  $$values (4::bigint, 2::bigint)$$,
  'T08: precondition - four checks exist, two on records of study staff and pharmacist');
select results_eq(
  $$select count(*) filter (where is_current), count(*) filter (where not is_current)
    from public.records where study_id = tests.study_id('NB-101')$$,
  $$values (10::bigint, 2::bigint)$$,
  'AC6-panel: precondition - NB-101 has 10 current and 2 superseded records');

-- ---------------------------------------------------------------------------
-- T16, T08: who reads checks.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('site_monitor');
select is((select count(*) from public.internal_checks), 4::bigint, 'T16: site monitor reads the checks of the study');
select tests.authenticate_as('crc');
select is((select count(*) from public.internal_checks), 4::bigint, 'T16: study CRC reads the checks of the study');
select tests.authenticate_as('pi');
select is((select count(*) from public.internal_checks), 4::bigint, 'T16: PI reads the checks of the study');
select tests.authenticate_as('site_qm');
select is((select count(*) from public.internal_checks), 4::bigint, 'T16: site QM reads the checks of the study');
select tests.authenticate_as('crc_lead');
select is(
  (select count(*) from public.internal_checks c join public.records r on r.id = c.record_id
   where r.study_id = tests.study_id('NB-101')),
  4::bigint, 'T16: CRC lead reads the checks without being a member');

select tests.authenticate_as('study_staff');
select is_empty($$select 1 from public.internal_checks$$, 'T08: study staff reads no checks, not even on their own records');
select tests.authenticate_as('pharmacist');
select is_empty($$select 1 from public.internal_checks$$, 'T08: pharmacist reads no checks, not even on their own records');
select tests.authenticate_as('sponsor_cra');
select is_empty($$select 1 from public.internal_checks$$, 'T08: sponsor CRA reads no checks');
select tests.authenticate_as('crc_b');
select is_empty($$select 1 from public.internal_checks$$, 'T08: CRC of study B reads no checks of study A');

-- ---------------------------------------------------------------------------
-- T16: the site monitor records checks on study, IP and other people's personal records.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('site_monitor');
select lives_ok($$insert into public.internal_checks (record_id, note)
                  values (tests.record_id('protocol', 'v2'), 'Checked again before CRA visit (fictional)')$$,
  'T16: site monitor checks the protocol, a second time');
select lives_ok($$insert into public.internal_checks (record_id) values (tests.record_id('ip_shipment_receipt', 'shipment-1'))$$,
  'T16: site monitor checks an IP record');
select lives_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'nurse-cv-1'))$$,
  'T16: site monitor checks the nurse''s CV');
select lives_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'qm-cv-1'))$$,
  'T16: site monitor checks the site QM''s CV');

prepare new_monitor_checks as
  select r.version_label, c.checked_by
  from public.internal_checks c join public.records r on r.id = c.record_id
  where c.checked_at = now() and c.checked_by = tests.user_id('site_monitor')
  order by r.version_label collate "C";
select tests.authenticate_as('crc');
select results_eq('new_monitor_checks',
  $$values ('nurse-cv-1'::text, tests.user_id('site_monitor')), ('qm-cv-1', tests.user_id('site_monitor')),
           ('shipment-1', tests.user_id('site_monitor')), ('v2', tests.user_id('site_monitor'))$$,
  'T16: study CRC reads the new checks with checker and date');
select tests.authenticate_as('pi');
select results_eq('new_monitor_checks',
  $$values ('nurse-cv-1'::text, tests.user_id('site_monitor')), ('qm-cv-1', tests.user_id('site_monitor')),
           ('shipment-1', tests.user_id('site_monitor')), ('v2', tests.user_id('site_monitor'))$$,
  'T16: PI reads the new checks with checker and date');

-- ---------------------------------------------------------------------------
-- T17: nobody checks their own records; the site QM checks the site monitor's, only those.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'monitor-cv-1'))$$,
  '42501', null, 'T17: site monitor cannot check their own CV');
select tests.authenticate_as('site_qm');
select lives_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'monitor-cv-1'))$$,
  'T17: site QM checks the site monitor''s CV');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'qm-cv-1'))$$,
  '42501', null, 'T17: site QM cannot check their own CV');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'nurse-cv-1'))$$,
  '42501', null, 'T17: site QM cannot check the nurse''s CV');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T17: site QM cannot check a shared study record');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('ip_shipment_receipt', 'shipment-1'))$$,
  '42501', null, 'T17: site QM cannot check an IP record');
select tests.clear_authentication();
select results_eq(
  $$select checked_by, checked_at = now() from public.internal_checks
    where record_id = tests.record_id('cv', 'monitor-cv-1') order by checked_at$$,
  $$values (tests.user_id('site_qm'), false), (tests.user_id('site_qm'), true)$$,
  'T17 (effect): the site monitor''s CV has an earlier and a new check, both by the site QM');

-- ---------------------------------------------------------------------------
-- AC6-version: only the current version can be checked.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v1'))$$,
  '23514', null, 'AC6-version: site monitor cannot check a superseded protocol version');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('gcp_training', 'monitor-gcp-1'))$$,
  '42501', null, 'AC6-version: an old version of an own record is refused for lack of rights');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('gcp_training', 'monitor-gcp-1'))$$,
  '23514', null, 'AC6-version: site QM cannot check a superseded record of the site monitor');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v1'))$$,
  '42501', null, 'AC6-version: study CRC checking an old version is refused for lack of rights');

-- ---------------------------------------------------------------------------
-- AC6-record: nobody else records a check.
-- ---------------------------------------------------------------------------
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: study CRC cannot record a check');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: PI cannot record a check');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: study staff cannot record a check');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: pharmacist cannot record a check');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: sponsor CRA cannot record a check');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: CRC lead cannot record a check');
select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'AC6-record: CRC of study B cannot record a check in study A');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'nb202-v1'))$$,
  '42501', null, 'AC6-record: site monitor cannot check a record of a study they are not a member of');

-- ---------------------------------------------------------------------------
-- AC6-append: checker and date are set by the database; no update (no delete: T13 in
-- ac3_records).
-- ---------------------------------------------------------------------------
select throws_ok($$insert into public.internal_checks (record_id, checked_by)
                   values (tests.record_id('protocol', 'v2'), tests.user_id('site_qm'))$$,
  '42501', null, 'AC6-append: site monitor cannot record a check in someone else''s name');
select throws_ok($$insert into public.internal_checks (record_id, checked_at)
                   values (tests.record_id('protocol', 'v2'), now() - interval '30 days')$$,
  '42501', null, 'AC6-append: site monitor cannot choose the date of a check');
select throws_ok($$update public.internal_checks set note = 'Changed (fictional)'$$,
  '42501', null, 'AC6-append: site monitor cannot change a check');
select tests.authenticate_as('site_qm');
select throws_ok($$update public.internal_checks set note = 'Changed (fictional)'$$,
  '42501', null, 'AC6-append: site QM cannot change a check');
select tests.authenticate_as('crc');
select throws_ok($$update public.internal_checks set note = 'Changed (fictional)'$$,
  '42501', null, 'AC6-append: study CRC cannot change a check');
select tests.authenticate_as('pi');
select throws_ok($$update public.internal_checks set note = 'Changed (fictional)'$$,
  '42501', null, 'AC6-append: PI cannot change a check');

-- ---------------------------------------------------------------------------
-- AC6-panel: one row per current record with its latest check, for site roles only.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('site_monitor');
select is((select count(*) from tests.panel('NB-101')), 10::bigint, 'AC6-panel: site monitor sees all current records');
select tests.authenticate_as('crc');
select is((select count(*) from tests.panel('NB-101')), 10::bigint, 'AC6-panel: study CRC sees all current records');
select tests.authenticate_as('pi');
select is((select count(*) from tests.panel('NB-101')), 10::bigint, 'AC6-panel: PI sees all current records');
select tests.authenticate_as('site_qm');
select is((select count(*) from tests.panel('NB-101')), 10::bigint, 'AC6-panel: site QM sees all current records');
select tests.authenticate_as('crc_lead');
select is((select count(*) from tests.panel('NB-101')), 10::bigint, 'AC6-panel: CRC lead sees all current records');

select tests.authenticate_as('study_staff');
select is_empty($$select 1 from tests.panel('NB-101')$$, 'AC6-panel: study staff gets no rows');
select tests.authenticate_as('pharmacist');
select is_empty($$select 1 from tests.panel('NB-101')$$, 'AC6-panel: pharmacist gets no rows');
select tests.authenticate_as('sponsor_cra');
select is_empty($$select 1 from tests.panel('NB-101')$$, 'AC6-panel: sponsor CRA gets no rows');
select tests.authenticate_as('crc_b');
select is_empty($$select 1 from tests.panel('NB-101')$$, 'AC6-panel: CRC of study B gets no rows of study A');
select tests.authenticate_as_anon();
select throws_ok($$select * from public.internal_check_panel$$,
  '42501', null, 'AC6-panel: anonymous visitor is refused the panel');

select tests.authenticate_as('crc');
select results_eq(
  $$select version_label, checked_by, checked_at from tests.panel('NB-101') where record_type = 'protocol'$$,
  $$values ('v2'::text, tests.user_id('site_monitor'), now())$$,
  'AC6-panel: a record checked twice has one row, with the latest check');
select results_eq(
  $$select checked_by, checked_at from tests.panel('NB-101') where version_label = 'monitor-cv-1'$$,
  $$values (tests.user_id('site_qm'), now())$$,
  'AC6-panel: the site monitor''s CV shows the site QM''s check');
select results_eq(
  $$select version_label, checked_by, checked_at from tests.panel('NB-101') where record_type = 'ethics_approval'$$,
  $$values ('ethics-1'::text, null::uuid, null::timestamptz)$$,
  'AC6-panel: a record never checked is listed without checker and date');

insert into public.records (study_id, record_type, version_label, supersedes_id)
values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v2'));
select results_eq(
  $$select version_label, checked_by, checked_at from tests.panel('NB-101') where record_type = 'protocol'$$,
  $$values ('v3'::text, null::uuid, null::timestamptz)$$,
  'AC6-panel: a new version is unchecked');
select tests.clear_authentication();
select is(
  (select count(*) from public.internal_checks where record_id = tests.record_id('protocol', 'v2')),
  2::bigint, 'AC6-panel (effect): the checks of the old version are kept');

select * from finish();
rollback;
