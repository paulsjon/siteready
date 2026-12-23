-- AC8 Lifecycle: AC8-closeout, T25 (docs/spec.md, docs/access-matrix.md).
-- Expected to fail in part until the AC8 schema slice lands (tests first).
--
-- Decisions (Jon, 2026-12-23):
--   1. IP return or destruction is one item in close-out, ok when either is recorded. With
--      neither, it is missing under `ip_return`; otherwise it shows the recorded type.
--   2. An open excursion is a gap in every status, so in close-out it stays one until
--      closed. A study without excursions has no such item.
--   3. The study status only moves forward: feasibility, start_up, active, close_out,
--      archived; feasibility may also go straight to archived (not pursued). Any other
--      change is refused with 23514, after the access check. Open gaps do not block
--      archiving. Out of archived: 42501, the access check refuses it first.
--
-- Every write tried on the archived study is one that person could make before.
begin;
select plan(66);

select tests.seed_northbridge();
select tests.seed_records();
select tests.seed_board();
select tests.create_user('new_staff', 'Jonah Whitlock');
select tests.create_user('new_crc',   'Greta Sandoval');
update public.profiles set status = 'active' where id in (tests.user_id('new_staff'), tests.user_id('new_crc'));

-- ===========================================================================
-- AC8-closeout: NB-404. The real roles close the fixture's gaps, then start the study.
-- ===========================================================================
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, protocol_record_id, effective_on)
values (tests.study_id('NB-404'), 'ethics_approval', 'b-ethics-1', tests.record_id('protocol', 'b-v3'), current_date - 10);
insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'protocol_training', 'b-study_staff-training-2', tests.user_id('study_staff'),
        tests.record_id('protocol', 'b-v3'), current_date, tests.record_id('protocol_training', 'b-study_staff-training'));
update public.studies set status = 'active' where id = tests.study_id('NB-404');
select tests.authenticate_as('study_staff');
insert into public.signoffs (record_id, kind) values (tests.record_id('protocol_training', 'b-study_staff-training-2'), 'owner');
select tests.authenticate_as('pi');
insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'b-pi-cv'), 'owner');
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, state, effective_on) values
  (tests.study_id('NB-404'), 'ip_shipment_receipt',   'b-shipment',       null,   current_date - 5),
  (tests.study_id('NB-404'), 'ip_accountability_log', 'b-accountability', null,   current_date - 5),
  (tests.study_id('NB-404'), 'ip_excursion',          'b-excursion',      'open', current_date - 1);

prepare nb404_summary as
  select readiness_pct, gap_count, critical_gap from public.readiness_summary
  where study_id = tests.study_id('NB-404');

select tests.authenticate_as('crc');
select results_eq('nb404_summary', $$values (93.9, 1::bigint, true)$$,
  'AC8-closeout: while active, the open excursion is the only gap (46 of 49)');
select is_empty(
  $$select 1 from public.readiness_items where study_id = tests.study_id('NB-404')
      and record_type in ('end_of_trial_notification', 'ip_return', 'ip_destruction')$$,
  'AC8-closeout: while active, no close-out record is required');

select lives_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-404')$$,
  'AC8-closeout: study CRC moves the study from active to close-out');
select results_eq(
  $$select record_type, state, lost_weight from public.readiness_items
    where study_id = tests.study_id('NB-404') and state not in ('ok', 'expiring')
    order by record_type collate "C"$$,
  $$values ('end_of_trial_notification'::text, 'missing'::text, 2::numeric),
           ('ip_excursion', 'open', 3), ('ip_return', 'missing', 2)$$,
  'AC8-closeout: gaps are the end-of-trial notification, one item for IP return or destruction, and the open excursion');
select results_eq('nb404_summary', $$values (86.8, 3::bigint, true)$$,
  'AC8-closeout: the figure drops to 46 of 53, 3 gaps');

insert into public.records (study_id, record_type, version_label, effective_on)
values (tests.study_id('NB-404'), 'end_of_trial_notification', 'b-end-of-trial', current_date);
select results_eq('nb404_summary', $$values (90.6, 2::bigint, true)$$,
  'AC8-closeout: recording the end-of-trial notification closes its gap');

select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, effective_on)
values (tests.study_id('NB-404'), 'ip_destruction', 'b-destruction', current_date);
select results_eq(
  $$select record_type, state from public.readiness_items
    where study_id = tests.study_id('NB-404') and record_type in ('ip_return', 'ip_destruction')$$,
  $$values ('ip_destruction'::text, 'ok'::text)$$,
  'AC8-closeout: a destruction certificate alone satisfies IP return or destruction');
select results_eq('nb404_summary', $$values (94.3, 1::bigint, true)$$,
  'AC8-closeout: the open excursion is the last gap');

insert into public.records (study_id, record_type, version_label, state, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'ip_excursion', 'b-excursion-closed', 'closed', current_date, tests.record_id('ip_excursion', 'b-excursion'));
select results_eq('nb404_summary', $$values (100.0, 0::bigint, false)$$,
  'AC8-closeout: with the excursion closed the study is ready, flag off');

-- The better state counts, and only types the study's rules require.
prepare nb404_return as
  select record_type, state from public.readiness_items
  where study_id = tests.study_id('NB-404') and record_type in ('ip_return', 'ip_destruction')
  order by record_type collate "C";
insert into public.records (study_id, record_type, version_label, effective_on, expires_on)
values (tests.study_id('NB-404'), 'ip_return', 'b-return-expired', current_date - 60, current_date - 1);
select results_eq('nb404_return', $$values ('ip_destruction'::text, 'ok'::text)$$,
  'AC8-closeout: beside a valid destruction certificate an expired return is no gap');
select tests.authenticate_as('crc');
update public.validity_rules set required_in = '{}'
where study_id = tests.study_id('NB-404') and record_type = 'ip_destruction';
select results_eq('nb404_return', $$values ('ip_return'::text, 'outdated'::text)$$,
  'AC8-closeout: if the CRC requires only the return, a destruction certificate does not count');

-- NB-101: a return alone, then return and destruction together.
prepare nb101_return as
  select record_type, state from public.readiness_items
  where study_id = tests.study_id('NB-101') and record_type in ('ip_return', 'ip_destruction');

select tests.authenticate_as('crc');
update public.studies set status = 'close_out' where id = tests.study_id('NB-101');
select results_eq('nb101_return', $$values ('ip_return'::text, 'missing'::text)$$,
  'AC8-closeout: with neither return nor destruction there is one missing item');
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, effective_on)
values (tests.study_id('NB-101'), 'ip_return', 'return-1', current_date);
select results_eq('nb101_return', $$values ('ip_return'::text, 'ok'::text)$$,
  'AC8-closeout: an IP return alone satisfies IP return or destruction');
insert into public.records (study_id, record_type, version_label, effective_on)
values (tests.study_id('NB-101'), 'ip_destruction', 'destruction-1', current_date);
select results_eq(
  $$select count(*), min(state) from public.readiness_items
    where study_id = tests.study_id('NB-101') and record_type in ('ip_return', 'ip_destruction')$$,
  $$values (1::bigint, 'ok'::text)$$,
  'AC8-closeout: return and destruction together are still one item, ok');

-- ===========================================================================
-- AC8-status, T25: every status change, allowed or refused. Separate studies, so that no
-- other check depends on the outcome. start_up to active, active to close_out and
-- close_out to archived are made with NB-404 and NB-101.
-- ===========================================================================
select tests.clear_authentication();
insert into public.studies (code, title, status, created_by) values
  ('NB-501', 'Northbridge CRU: study in start-up (fictional)',    'start_up',    tests.user_id('crc_lead')),
  ('NB-502', 'Northbridge CRU: study in progress (fictional)',    'active',      tests.user_id('crc_lead')),
  ('NB-503', 'Northbridge CRU: study not pursued (fictional)',    'feasibility', tests.user_id('crc_lead')),
  ('NB-504', 'Northbridge CRU: study in close-out (fictional)',   'close_out',   tests.user_id('crc_lead')),
  ('NB-505', 'Northbridge CRU: study being prepared (fictional)', 'feasibility', tests.user_id('crc_lead'));
insert into public.memberships (study_id, user_id, role, added_by) values
  (tests.study_id('NB-501'), tests.user_id('crc'), 'crc', tests.user_id('crc_lead')),
  (tests.study_id('NB-502'), tests.user_id('crc'), 'crc', tests.user_id('crc_lead')),
  (tests.study_id('NB-502'), tests.user_id('pi'),  'pi',  tests.user_id('crc')),
  (tests.study_id('NB-503'), tests.user_id('crc'), 'crc', tests.user_id('crc_lead')),
  (tests.study_id('NB-504'), tests.user_id('crc'), 'crc', tests.user_id('crc_lead')),
  (tests.study_id('NB-505'), tests.user_id('crc'), 'crc', tests.user_id('crc_lead'));

select tests.authenticate_as('pi');
select throws_ok($$update public.studies set status = 'feasibility' where id = tests.study_id('NB-502')$$,
  '42501', null, 'AC8-status: PI moving a study backwards is refused for lack of rights');

select tests.authenticate_as('crc');
select lives_ok($$update public.studies set status = 'start_up' where id = tests.study_id('NB-505')$$,
  'AC8-status: feasibility to start-up is allowed');
select throws_ok($$update public.studies set status = 'active' where id = tests.study_id('NB-503')$$,
  '23514', null, 'AC8-status: feasibility to active is refused');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-503')$$,
  '23514', null, 'AC8-status: feasibility to close-out is refused');
select throws_ok($$update public.studies set status = 'feasibility' where id = tests.study_id('NB-501')$$,
  '23514', null, 'AC8-status: start-up to feasibility is refused');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-501')$$,
  '23514', null, 'AC8-status: start-up to close-out is refused');
select throws_ok($$update public.studies set status = 'feasibility' where id = tests.study_id('NB-502')$$,
  '23514', null, 'AC8-status: active to feasibility is refused');
select throws_ok($$update public.studies set status = 'start_up' where id = tests.study_id('NB-502')$$,
  '23514', null, 'AC8-status: active to start-up is refused');
select throws_ok($$update public.studies set status = 'feasibility' where id = tests.study_id('NB-504')$$,
  '23514', null, 'AC8-status: close-out to feasibility is refused');
select throws_ok($$update public.studies set status = 'start_up' where id = tests.study_id('NB-504')$$,
  '23514', null, 'AC8-status: close-out to start-up is refused');
select throws_ok($$update public.studies set status = 'active' where id = tests.study_id('NB-504')$$,
  '23514', null, 'AC8-status: close-out to active is refused');
select throws_ok($$update public.studies set status = 'archived' where id = tests.study_id('NB-501')$$,
  '23514', null, 'T25: a study in start-up cannot be archived');
select throws_ok($$update public.studies set status = 'archived' where id = tests.study_id('NB-502')$$,
  '23514', null, 'T25: an active study cannot be archived');
select lives_ok($$update public.studies set status = 'archived' where id = tests.study_id('NB-503')$$,
  'T25: a study in feasibility can be archived, open gaps included');

-- ===========================================================================
-- T25: archived study NB-101. Prepared so that each person has something to write.
-- ===========================================================================
insert into public.records (study_id, record_type, version_label, owner_id, effective_on) values
  (tests.study_id('NB-101'), 'cv',               'monitor-cv-1',   tests.user_id('site_monitor'), current_date - 90),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-nurse',      tests.user_id('study_staff'),  current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-pharmacist', tests.user_id('pharmacist'),   current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-monitor',    tests.user_id('site_monitor'), current_date - 10);
insert into public.signoffs (record_id, kind) values
  (tests.record_id('delegation_entry', 'del-pharmacist'), 'delegation_creator'),
  (tests.record_id('delegation_entry', 'del-monitor'),    'delegation_creator');
select tests.authenticate_as('site_monitor');
insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-monitor'), 'delegation_member');
insert into public.internal_checks (record_id, note) values (tests.record_id('protocol', 'v2'), 'Before archiving (fictional)');
select tests.authenticate_as('pi');
insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'));

select tests.clear_authentication();
select results_eq(
  $$select (select count(*) from public.readiness_signoffs where study_id = tests.study_id('NB-101') and voided_at is null),
           (select count(*) from public.records where study_id = tests.study_id('NB-101')),
           (select count(*) from public.internal_checks where record_id = tests.record_id('protocol', 'v2'))$$,
  $$values (1::bigint, 14::bigint, 1::bigint)$$,
  'T25: precondition - an active readiness sign-off, 14 records and an internal check');

select tests.authenticate_as('crc');
select lives_ok($$update public.studies set status = 'archived' where id = tests.study_id('NB-101')$$,
  'T25: study CRC archives the study from close-out');
select tests.clear_authentication();
select is((select status::text from public.studies where code = 'NB-101'), 'archived',
  'T25 (effect): the study is archived');
select results_eq(
  $$select signed_by, voided_at from public.readiness_signoffs where study_id = tests.study_id('NB-101')$$,
  $$values (tests.user_id('pi'), null::timestamptz)$$,
  'T25 (effect): archiving leaves the PI''s readiness sign-off active');

-- Study status
select tests.authenticate_as('crc');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'T25: study CRC cannot reopen the study to close-out');
select throws_ok($$update public.studies set status = 'active' where id = tests.study_id('NB-101')$$,
  '42501', null, 'T25: study CRC cannot reopen the study to active');
select tests.authenticate_as('crc_lead');
select throws_ok($$update public.studies set status = 'close_out' where id = tests.study_id('NB-101')$$,
  '42501', null, 'T25: CRC lead cannot reopen the study');

-- Memberships and validity rules
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_crc'), 'crc')$$,
  '42501', null, 'T25: CRC lead cannot add a CRC to an archived study');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.memberships (study_id, user_id, role)
                   values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff')$$,
  '42501', null, 'T25: study CRC cannot add a member');
select throws_ok($$update public.memberships set role = 'study_staff'
                   where study_id = tests.study_id('NB-101') and user_id = tests.user_id('pharmacist')$$,
  '42501', null, 'T25: study CRC cannot change a member''s role');
select throws_ok($$update public.validity_rules set validity_days = 730
                   where study_id = tests.study_id('NB-101') and record_type = 'cv'$$,
  '42501', null, 'T25: study CRC cannot change a validity rule');

-- Records
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'contract', 'late-x')$$,
  '42501', null, 'T25: study CRC cannot add a shared study record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'protocol', 'v3', tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T25: study CRC cannot add a new protocol version');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'gcp_training', 'late-x', tests.user_id('pi'))$$,
  '42501', null, 'T25: study CRC cannot add a personal record');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_storage_log', 'late-x')$$,
  '42501', null, 'T25: pharmacist cannot add an IP record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                   values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'late-x', tests.record_id('ip_shipment_receipt', 'shipment-1'))$$,
  '42501', null, 'T25: pharmacist cannot add a new version of an IP record');

-- Sign-offs
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T25: pharmacist cannot sign an IP record');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-pharmacist'), 'delegation_member')$$,
  '42501', null, 'T25: a member cannot acknowledge their delegation entry');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T25: study staff cannot sign their own CV');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-nurse'), 'delegation_creator')$$,
  '42501', null, 'T25: study CRC cannot sign a delegation entry as creator');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-monitor'), 'delegation_approver')$$,
  '42501', null, 'T25: PI cannot approve a delegation entry');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T25: PI cannot sign study readiness');

-- Internal checks
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('protocol', 'v2'))$$,
  '42501', null, 'T25: site monitor cannot record an internal check');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.internal_checks (record_id) values (tests.record_id('cv', 'monitor-cv-1'))$$,
  '42501', null, 'T25: site QM cannot record an internal check');

-- Nothing changed; only this study is locked.
select tests.clear_authentication();
select results_eq(
  $$select s.status::text,
           (select count(*) from public.records where study_id = s.id),
           (select count(*) from public.records where study_id = s.id and is_current),
           (select count(*) from public.signoffs g join public.records r on r.id = g.record_id
            where r.study_id = s.id and g.voided_at is null),
           (select count(*) from public.internal_checks c join public.records r on r.id = c.record_id where r.study_id = s.id),
           (select count(*) from public.memberships where study_id = s.id),
           (select validity_days from public.validity_rules where study_id = s.id and record_type = 'cv')
    from public.studies s where s.code = 'NB-101'$$,
  $$values ('archived'::text, 14::bigint, 13::bigint, 3::bigint, 1::bigint, 7::bigint, null::integer)$$,
  'T25 (effect): the archived study is unchanged after all refused writes');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.studies (code, title, status, created_by)
                   values ('NB-999', 'Refused study (fictional)', 'archived', tests.user_id('crc_lead'))$$,
  '42501', null, 'T25: CRC lead cannot create a study that is already archived');
select tests.authenticate_as('crc');
select lives_ok($$insert into public.records (study_id, record_type, version_label, supersedes_id)
                  values (tests.study_id('NB-404'), 'contract', 'b-contract-2', tests.record_id('contract', 'b-contract'))$$,
  'T25: contrast - the same CRC still adds a record in a study that is not archived');

-- Reads still work.
prepare archived_records as
  select count(*) from public.records where study_id = tests.study_id('NB-101');
select results_eq('archived_records', $$values (14::bigint)$$, 'T25: study CRC still reads all records');
select tests.authenticate_as('pi');
select results_eq('archived_records', $$values (14::bigint)$$, 'T25: PI still reads all records');
select tests.authenticate_as('site_monitor');
select results_eq('archived_records', $$values (14::bigint)$$, 'T25: site monitor still reads all records');
select tests.authenticate_as('site_qm');
select results_eq('archived_records', $$values (14::bigint)$$, 'T25: site QM still reads all records');
select tests.authenticate_as('sponsor_cra');
select results_eq('archived_records', $$values (14::bigint)$$, 'T25: sponsor CRA still reads all records');
select tests.authenticate_as('crc_lead');
select results_eq('archived_records', $$values (14::bigint)$$, 'T25: CRC lead still reads all records');
select tests.authenticate_as('study_staff');
select results_eq('archived_records', $$values (10::bigint)$$, 'T25: study staff still reads shared, IP and their own records');
select tests.authenticate_as('pharmacist');
select results_eq('archived_records', $$values (8::bigint)$$, 'T25: pharmacist still reads shared, IP and their own records');

select tests.authenticate_as('pi');
select is(
  (select count(*) from public.internal_checks where record_id = tests.record_id('protocol', 'v2')),
  1::bigint, 'T25: PI still reads the internal check');
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select (select count(*) from public.readiness_signoffs where study_id = tests.study_id('NB-101') and voided_at is null),
           (select count(*) from public.internal_checks)$$,
  $$values (1::bigint, 0::bigint)$$,
  'T25: sponsor CRA still reads the readiness sign-off, and still no internal checks');
select tests.authenticate_as('crc');
select results_eq(
  $$select (select count(*) from public.readiness_items where study_id = tests.study_id('NB-101')),
           (select count(*) from public.readiness_summary where study_id = tests.study_id('NB-101'))$$,
  $$values (0::bigint, 0::bigint)$$,
  'T25: nothing is required in an archived study, so the board shows no items and no figure');

select * from finish();
rollback;
