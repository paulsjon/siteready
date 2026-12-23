-- AC5 Sign-offs: T09, T10, T14, T20, T21, T22 (docs/spec.md, docs/access-matrix.md).
-- Checks without a T-number: AC5-reads, AC5-rules, AC5-append.
-- Expected to fail in part until the AC5 schema slice lands (tests first).
--
-- Error codes the schema must raise:
--   42501  wrong person: not the owner, or not the role that gives this signature
--   23514  right person, but wrong order, wrong kind for the record, or an old version;
--          needs_signoff on a shared study type
--   23505  the same person already has an active sign-off of this kind on the record
--
-- Decisions (Jon, 2026-12-23):
--   1. The PI may sign study readiness while gaps are open.
--   2. The readiness sign-off is voided by a new record and by anything that changes what
--      is required: membership added, role changed, validity rule changed, study status.
--      Memberships count only if the old or new role needs personal records, so not for
--      site QM and sponsor CRA.
--   3. The CRC signs their own delegation entry as creator and member, the PI theirs as
--      member and approver.
--   4. The pharmacist may sign any current IP record, in any study status.
begin;
select plan(146);

select tests.seed_northbridge();
select tests.seed_records();
select tests.seed_board();
select tests.create_user('new_staff', 'Jonah Whitlock');
select tests.create_user('new_cra', 'Edda Fairbourne');
update public.profiles set status = 'active' where id in (tests.user_id('new_staff'), tests.user_id('new_cra'));

-- Records to sign in NB-101, entered by the CRC. The nurse is `study_staff`.
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, owner_id, effective_on) values
  (tests.study_id('NB-101'), 'gcp_training', 'own-crc',          tests.user_id('crc'),          current_date - 40),
  (tests.study_id('NB-101'), 'gcp_training', 'own-pi',           tests.user_id('pi'),           current_date - 40),
  (tests.study_id('NB-101'), 'gcp_training', 'own-pharmacist',   tests.user_id('pharmacist'),   current_date - 40),
  (tests.study_id('NB-101'), 'gcp_training', 'own-site_monitor', tests.user_id('site_monitor'), current_date - 40),
  (tests.study_id('NB-101'), 'gcp_training', 'own-site_qm',      tests.user_id('site_qm'),      current_date - 40),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-crc',          tests.user_id('crc'),          current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-pi',           tests.user_id('pi'),           current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-study_staff',  tests.user_id('study_staff'),  current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-pharmacist',   tests.user_id('pharmacist'),   current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-site_monitor', tests.user_id('site_monitor'), current_date - 10),
  (tests.study_id('NB-101'), 'delegation_entry', 'del-site_qm',      tests.user_id('site_qm'),      current_date - 10);

-- Existing signatures, as postgres: five in NB-101.
select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind) values
  (tests.record_id('cv', 'pharmacist-cv-1'),                 tests.user_id('pharmacist'), 'owner'),
  (tests.record_id('delegation_entry', 'del-pi'),            tests.user_id('crc'),        'delegation_creator'),
  (tests.record_id('delegation_entry', 'del-pharmacist'),    tests.user_id('crc'),        'delegation_creator'),
  (tests.record_id('delegation_entry', 'del-site_monitor'),  tests.user_id('crc'),        'delegation_creator'),
  (tests.record_id('delegation_entry', 'del-site_qm'),       tests.user_id('crc'),        'delegation_creator');

-- Board items used below, read as the CRC.
prepare nurse_delegation as
  select state, lost_weight from public.readiness_items
  where study_id = tests.study_id('NB-101') and record_type = 'delegation_entry' and owner_id = tests.user_id('study_staff');
prepare nurse_cv as
  select state, lost_weight from public.readiness_items
  where study_id = tests.study_id('NB-101') and record_type = 'cv' and owner_id = tests.user_id('study_staff');
prepare receipt as
  select state, lost_weight from public.readiness_items
  where study_id = tests.study_id('NB-101') and record_type = 'ip_shipment_receipt';

-- ---------------------------------------------------------------------------
-- Preconditions as postgres, so the checks below are not vacuous.
-- ---------------------------------------------------------------------------
select results_eq(
  $$select st.code, count(*) from public.signoffs s
    join public.records r on r.id = s.record_id join public.studies st on st.id = r.study_id
    where st.code in ('NB-101', 'NB-404') and s.voided_at is null group by st.code order by st.code$$,
  $$values ('NB-101'::text, 5::bigint), ('NB-404', 11)$$,
  'AC5-reads: precondition - 5 active sign-offs in NB-101, 11 in NB-404');
select is_empty(
  $$select 1 from public.signoffs s join public.records r on r.id = s.record_id
    where r.study_id = tests.study_id('NB-101') and r.owner_id = tests.user_id('study_staff')$$,
  'T09: precondition - the nurse''s records in NB-101 are unsigned');
select is_empty(
  $$select 1 from public.readiness_signoffs where study_id = tests.study_id('NB-101')$$,
  'T10: precondition - NB-101 has no readiness sign-off');

-- ---------------------------------------------------------------------------
-- AC5-reads: whoever can read the record can read its sign-offs.
-- Columns: all sign-offs the caller sees, and those on the caller's own records.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select is((select count(*) from public.signoffs), 16::bigint, 'AC5-reads: study CRC reads all sign-offs of their studies');
select tests.authenticate_as('pi');
select is((select count(*) from public.signoffs), 16::bigint, 'AC5-reads: PI reads all sign-offs of their studies');
select tests.authenticate_as('site_qm');
select is((select count(*) from public.signoffs), 16::bigint, 'AC5-reads: site QM reads all sign-offs of their studies');
select tests.authenticate_as('sponsor_cra');
select is((select count(*) from public.signoffs), 16::bigint, 'AC5-reads: sponsor CRA reads all sign-offs of their studies');
select tests.authenticate_as('crc_lead');
select is(
  (select count(*) from public.signoffs s join public.records r on r.id = s.record_id
   where r.study_id in (tests.study_id('NB-101'), tests.study_id('NB-404'))),
  16::bigint, 'AC5-reads: CRC lead reads all sign-offs without being a member');
select tests.authenticate_as('site_monitor');
select is((select count(*) from public.signoffs), 5::bigint, 'AC5-reads: site monitor reads the sign-offs of NB-101, their only study');
select tests.authenticate_as('study_staff');
select results_eq(
  $$select count(*), count(*) filter (where r.owner_id = tests.user_id('study_staff'))
    from public.signoffs s left join public.records r on r.id = s.record_id$$,
  $$values (3::bigint, 3::bigint)$$,
  'AC5-reads: study staff reads only sign-offs on their own records, none on a colleague''s');
select tests.authenticate_as('pharmacist');
select results_eq(
  $$select count(*), count(*) filter (where r.owner_id = tests.user_id('pharmacist'))
    from public.signoffs s left join public.records r on r.id = s.record_id$$,
  $$values (5::bigint, 5::bigint)$$,
  'AC5-reads: pharmacist reads only sign-offs on their own records, none on a colleague''s');
select tests.authenticate_as('crc_b');
select is_empty($$select 1 from public.signoffs$$, 'AC5-reads: CRC of study B reads no sign-offs of study A');

-- ---------------------------------------------------------------------------
-- T09: only the owner signs their own personal record.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: study CRC cannot sign the nurse''s CV');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: PI cannot sign the nurse''s CV');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: pharmacist cannot sign the nurse''s CV');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: site monitor cannot sign the nurse''s CV');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: site QM cannot sign the nurse''s CV');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: sponsor CRA cannot sign the nurse''s CV');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '42501', null, 'T09: CRC lead cannot sign the nurse''s CV');

select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'pharmacist-cv-1'), 'owner')$$,
  '42501', null, 'T09: study staff cannot sign a colleague''s CV');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'pharmacist-cv-1'), 'delegation_member')$$,
  '42501', null, 'T09: a wrong kind on a colleague''s CV is refused for lack of rights, not for the kind');
select throws_ok($$insert into public.signoffs (record_id, kind, signer_id)
                   values (tests.record_id('cv', 'nurse-cv-1'), 'owner', tests.user_id('pi'))$$,
  '42501', null, 'T09: nobody signs in someone else''s name');
select throws_ok($$insert into public.signoffs (record_id, kind, signed_at)
                   values (tests.record_id('cv', 'nurse-cv-1'), 'owner', now() - interval '30 days')$$,
  '42501', null, 'T09: nobody chooses the date of a sign-off');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'delegation_member')$$,
  '23514', null, 'T09: a CV cannot be signed as a delegation entry');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'owner')$$,
  '23514', null, 'T09: a delegation entry cannot be signed as an ordinary personal record');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  'T09: study staff signs their own CV');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '23505', null, 'T09: a second active sign-off of the same kind by the same person is refused');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('protocol', 'v2'), 'owner')$$,
  '42501', null, 'T09: a shared record has no owner who could sign it');

select tests.authenticate_as('crc');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('gcp_training', 'own-crc'), 'owner')$$,
  'T09: study CRC signs their own record');
select tests.authenticate_as('pi');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('gcp_training', 'own-pi'), 'owner')$$,
  'T09: PI signs their own record');
select tests.authenticate_as('pharmacist');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('gcp_training', 'own-pharmacist'), 'owner')$$,
  'T09: pharmacist signs their own record');
select tests.authenticate_as('site_monitor');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('gcp_training', 'own-site_monitor'), 'owner')$$,
  'T09: site monitor signs their own record');
select tests.authenticate_as('site_qm');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('gcp_training', 'own-site_qm'), 'owner')$$,
  'T09: site QM signs their own record');

select tests.clear_authentication();
select results_eq(
  $$select signer_id, kind::text, voided_at from public.signoffs where record_id = tests.record_id('cv', 'nurse-cv-1')$$,
  $$values (tests.user_id('study_staff'), 'owner'::text, null::timestamptz)$$,
  'T09 (effect): the nurse''s CV has one active owner sign-off, by the nurse');
select is(
  (select count(*) from public.signoffs s join public.records r on r.id = s.record_id
   where r.record_type = 'gcp_training' and r.version_label like 'own-%'
     and s.kind = 'owner' and s.signer_id = r.owner_id and s.voided_at is null),
  5::bigint, 'T09 (effect): the five other records are signed by their owners');

-- ---------------------------------------------------------------------------
-- T20, T22: delegation entry of the nurse, CRC -> member -> PI.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '23514', null, 'T20: PI cannot approve an entry the CRC has not signed as creator');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '23514', null, 'T22: the member cannot acknowledge an entry the CRC has not signed as creator');

-- Creator: the study CRC only.
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: study staff cannot sign as creator');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: PI cannot sign as creator');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: pharmacist cannot sign as creator');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: site monitor cannot sign as creator');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: site QM cannot sign as creator');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: sponsor CRA cannot sign as creator');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: CRC lead cannot sign as creator');
select tests.authenticate_as('crc_b');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '42501', null, 'T20: CRC of study B cannot sign as creator in study A');
select tests.authenticate_as('crc');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  'T20: study CRC signs as creator');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_creator')$$,
  '23505', null, 'T20: study CRC cannot sign twice as creator');

-- Member: the owner of the entry only.
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: study CRC cannot acknowledge the nurse''s entry');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: PI cannot acknowledge the nurse''s entry');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: pharmacist cannot acknowledge the nurse''s entry');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: site monitor cannot acknowledge the nurse''s entry');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: site QM cannot acknowledge the nurse''s entry');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: sponsor CRA cannot acknowledge the nurse''s entry');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  '42501', null, 'T22: CRC lead cannot acknowledge the nurse''s entry');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '23514', null, 'T20: PI cannot approve an entry the member has not acknowledged');
select tests.authenticate_as('study_staff');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_member')$$,
  'T22: the member acknowledges their own entry');

-- Approver: the PI only.
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: study staff cannot approve an entry');
select tests.authenticate_as('crc');
select results_eq('nurse_delegation', $$values ('unsigned'::text, 1.5)$$,
  'T22: the entry stays incomplete until all three have signed');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: study CRC cannot approve an entry');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: pharmacist cannot approve an entry');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: site monitor cannot approve an entry');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: site QM cannot approve an entry');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: sponsor CRA cannot approve an entry');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  '42501', null, 'T20: CRC lead cannot approve an entry');
select tests.authenticate_as('pi');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-study_staff'), 'delegation_approver')$$,
  'T20: PI approves the entry after CRC and member');
select tests.authenticate_as('crc');
select results_eq('nurse_delegation', $$values ('ok'::text, 0::numeric)$$,
  'T22: with all three signatures the entry is complete');
select tests.clear_authentication();
select results_eq(
  $$select kind::text, signer_id from public.signoffs
    where record_id = tests.record_id('delegation_entry', 'del-study_staff') and voided_at is null order by signoffs.kind$$,
  $$values ('delegation_creator'::text, tests.user_id('crc')),
           ('delegation_member', tests.user_id('study_staff')),
           ('delegation_approver', tests.user_id('pi'))$$,
  'T20 (effect): the entry carries the signatures of CRC, member and PI');

-- Own entries: CRC as creator and member, PI as member and approver, the others as member.
select tests.authenticate_as('crc');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-crc'), 'delegation_creator')$$,
  'T20: study CRC signs their own entry as creator');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-crc'), 'delegation_member')$$,
  'T22: study CRC acknowledges their own entry');
select tests.authenticate_as('pi');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-pi'), 'delegation_member')$$,
  'T22: PI acknowledges their own entry');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-pi'), 'delegation_approver')$$,
  'T20: PI approves their own entry');
select results_eq(
  $$select state from public.readiness_items
    where study_id = tests.study_id('NB-101') and record_type = 'delegation_entry' and owner_id = tests.user_id('pi')$$,
  $$values ('ok'::text)$$, 'T20 (effect): the PI''s own entry is complete');
select tests.authenticate_as('pharmacist');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-pharmacist'), 'delegation_member')$$,
  'T22: pharmacist acknowledges their own entry');
select tests.authenticate_as('site_monitor');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-site_monitor'), 'delegation_member')$$,
  'T22: site monitor acknowledges their own entry');
select tests.authenticate_as('site_qm');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('delegation_entry', 'del-site_qm'), 'delegation_member')$$,
  'T22: site QM acknowledges their own entry');

-- ---------------------------------------------------------------------------
-- AC5-rules, T21: needs_signoff on shared types, IP closure by the pharmacist.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pi');
select throws_ok($$update public.validity_rules set needs_signoff = true
                   where study_id = tests.study_id('NB-101') and record_type = 'contract'$$,
  '42501', null, 'AC5-rules: PI changing the sign-off rule is refused for lack of rights');
select tests.authenticate_as('crc');
select throws_ok($$update public.validity_rules set needs_signoff = true
                   where study_id = tests.study_id('NB-101') and record_type = 'contract'$$,
  '23514', null, 'AC5-rules: a shared study type cannot need a sign-off');
select lives_ok($$update public.validity_rules set needs_signoff = true
                  where study_id = tests.study_id('NB-101') and record_type = 'ip_shipment_receipt'$$,
  'AC5-rules: an IP type can need a sign-off');
select results_eq('receipt', $$values ('unsigned'::text, 1.5)$$,
  'AC5-rules: the board lists the unsigned receipt');

select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: study CRC cannot sign an IP record');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: PI cannot sign an IP record');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: study staff cannot sign an IP record');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: site monitor cannot sign an IP record');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: site QM cannot sign an IP record');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: sponsor CRA cannot sign an IP record');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '42501', null, 'T21: CRC lead cannot sign an IP record');

select tests.authenticate_as('pharmacist');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  'T21: pharmacist signs an IP record');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('ip_shipment_receipt', 'shipment-1'), 'ip_closure')$$,
  '23505', null, 'T21: pharmacist cannot sign the same IP record twice');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('protocol', 'v2'), 'ip_closure')$$,
  '23514', null, 'T21: a protocol cannot be signed as an IP record');
select tests.authenticate_as('crc');
select results_eq('receipt', $$values ('ok'::text, 0::numeric)$$,
  'T21: the board counts the pharmacist''s sign-off');
select tests.clear_authentication();
select results_eq(
  $$select signer_id, kind::text, voided_at from public.signoffs where record_id = tests.record_id('ip_shipment_receipt', 'shipment-1')$$,
  $$values (tests.user_id('pharmacist'), 'ip_closure'::text, null::timestamptz)$$,
  'T21 (effect): the receipt has one active sign-off, by the pharmacist');

-- ---------------------------------------------------------------------------
-- T10: only the PI signs study readiness.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('crc');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: study CRC cannot sign study readiness');
select throws_ok($$insert into public.readiness_signoffs (study_id, signed_by) values (tests.study_id('NB-101'), tests.user_id('pi'))$$,
  '42501', null, 'T10: study CRC cannot sign study readiness in the PI''s name');
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: study staff cannot sign study readiness');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: pharmacist cannot sign study readiness');
select tests.authenticate_as('site_monitor');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: site monitor cannot sign study readiness');
select tests.authenticate_as('site_qm');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: site QM cannot sign study readiness');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: sponsor CRA cannot sign study readiness');
select tests.authenticate_as('crc_lead');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '42501', null, 'T10: CRC lead cannot sign study readiness');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-202'))$$,
  '42501', null, 'T10: PI cannot sign the readiness of a study they are not a member of');
select throws_ok($$insert into public.readiness_signoffs (study_id, signed_at) values (tests.study_id('NB-101'), now() - interval '30 days')$$,
  '42501', null, 'T10: PI cannot choose the date of the readiness sign-off');
select lives_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  'T10: PI signs study readiness, open gaps included');
select throws_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  '23505', null, 'T10: a second active readiness sign-off is refused');
select tests.clear_authentication();
select results_eq(
  $$select signed_by, voided_at from public.readiness_signoffs where study_id = tests.study_id('NB-101')$$,
  $$values (tests.user_id('pi'), null::timestamptz)$$,
  'T10 (effect): NB-101 has one active readiness sign-off, by the PI');

-- Everyone in the study and the CRC lead read it.
prepare readiness_signers as
  select signed_by from public.readiness_signoffs where study_id = tests.study_id('NB-101');
select tests.authenticate_as('crc');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: study CRC reads the readiness sign-off');
select tests.authenticate_as('pi');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: PI reads the readiness sign-off');
select tests.authenticate_as('study_staff');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: study staff reads the readiness sign-off');
select tests.authenticate_as('pharmacist');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: pharmacist reads the readiness sign-off');
select tests.authenticate_as('site_monitor');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: site monitor reads the readiness sign-off');
select tests.authenticate_as('site_qm');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: site QM reads the readiness sign-off');
select tests.authenticate_as('sponsor_cra');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: sponsor CRA reads the readiness sign-off');
select tests.authenticate_as('crc_lead');
select results_eq('readiness_signers', $$values (tests.user_id('pi'))$$, 'T10: CRC lead reads the readiness sign-off');
select tests.authenticate_as('crc_b');
select is_empty($$select 1 from public.readiness_signoffs where study_id = tests.study_id('NB-101')$$,
  'T10: CRC of study B does not read the readiness sign-off of study A');

-- ---------------------------------------------------------------------------
-- AC5-append: no update, no delete (deleting record sign-offs: T13 in ac3_records).
-- ---------------------------------------------------------------------------
select tests.authenticate_as('study_staff');
select throws_ok($$update public.signoffs set voided_at = now() where record_id = tests.record_id('cv', 'nurse-cv-1')$$,
  '42501', null, 'AC5-append: the signer cannot void their own sign-off');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: study staff cannot delete a readiness sign-off');
select tests.authenticate_as('crc');
select throws_ok($$update public.signoffs set voided_at = now() where record_id = tests.record_id('cv', 'nurse-cv-1')$$,
  '42501', null, 'AC5-append: study CRC cannot void a sign-off');
select throws_ok($$update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101')$$,
  '42501', null, 'AC5-append: study CRC cannot void the readiness sign-off');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: study CRC cannot delete a readiness sign-off');
select tests.authenticate_as('pi');
select throws_ok($$update public.signoffs set voided_at = now() where record_id = tests.record_id('cv', 'nurse-cv-1')$$,
  '42501', null, 'AC5-append: PI cannot void a sign-off');
select throws_ok($$update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101')$$,
  '42501', null, 'AC5-append: PI cannot void the readiness sign-off by hand');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: PI cannot delete a readiness sign-off');
select tests.authenticate_as('pharmacist');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: pharmacist cannot delete a readiness sign-off');
select tests.authenticate_as('site_monitor');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: site monitor cannot delete a readiness sign-off');
select tests.authenticate_as('site_qm');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: site QM cannot delete a readiness sign-off');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: sponsor CRA cannot delete a readiness sign-off');
select tests.authenticate_as('crc_lead');
select throws_ok($$delete from public.readiness_signoffs$$, '42501', null, 'AC5-append: CRC lead cannot delete a readiness sign-off');

-- ---------------------------------------------------------------------------
-- T14: a new record version voids the sign-offs of the old one; a new record voids the
-- readiness sign-off. Counts are (all, void): void sign-offs are kept.
-- ---------------------------------------------------------------------------
prepare readiness_history as
  select count(*), count(voided_at) from public.readiness_signoffs where study_id = tests.study_id('NB-101');

select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
values (tests.study_id('NB-101'), 'cv', 'nurse-cv-2', tests.user_id('study_staff'), tests.record_id('cv', 'nurse-cv-1'));
select results_eq('nurse_cv', $$values ('unsigned'::text, 1::numeric)$$,
  'T14: the new version of the nurse''s CV is unsigned');
select tests.clear_authentication();
select results_eq(
  $$select count(*), count(voided_at) from public.signoffs where record_id = tests.record_id('cv', 'nurse-cv-1')$$,
  $$values (1::bigint, 1::bigint)$$,
  'T14 (effect): the sign-off of the old version is void, but kept');
select results_eq('readiness_history', $$values (1::bigint, 1::bigint)$$,
  'T14 (effect): the new version voids the readiness sign-off');

select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-1'), 'owner')$$,
  '23514', null, 'T14: a superseded version cannot be signed');
select lives_ok($$insert into public.signoffs (record_id, kind) values (tests.record_id('cv', 'nurse-cv-2'), 'owner')$$,
  'T14: the nurse signs the new version');
select tests.authenticate_as('crc');
select results_eq('nurse_cv', $$values ('ok'::text, 0::numeric)$$,
  'T14: with the new sign-off the CV is ok again');

insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
values (tests.study_id('NB-101'), 'delegation_entry', 'del-study_staff-2', tests.user_id('study_staff'),
        tests.record_id('delegation_entry', 'del-study_staff'));
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, supersedes_id)
values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-1b', tests.record_id('ip_shipment_receipt', 'shipment-1'));
select tests.clear_authentication();
select results_eq(
  $$select count(*), count(voided_at) from public.signoffs where record_id = tests.record_id('delegation_entry', 'del-study_staff')$$,
  $$values (3::bigint, 3::bigint)$$,
  'T14 (effect): a new version of a delegation entry voids all three signatures');
select results_eq(
  $$select count(*), count(voided_at) from public.signoffs where record_id = tests.record_id('ip_shipment_receipt', 'shipment-1')$$,
  $$values (1::bigint, 1::bigint)$$,
  'T14 (effect): a new version of an IP record voids the pharmacist''s sign-off');
select results_eq(
  $$select count(*), count(voided_at) from public.signoffs where record_id = tests.record_id('cv', 'pharmacist-cv-1')$$,
  $$values (1::bigint, 0::bigint)$$,
  'T14 (effect): sign-offs of other records stay active');

select tests.authenticate_as('pi');
select lives_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  'T14: PI signs study readiness again');
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label)
values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-2');
select tests.clear_authentication();
select results_eq('readiness_history', $$values (2::bigint, 2::bigint)$$,
  'T14 (effect): a brand-new record voids the readiness sign-off too');
select tests.authenticate_as('pi');
select lives_ok($$insert into public.readiness_signoffs (study_id) values (tests.study_id('NB-101'))$$,
  'T14: PI signs study readiness a third time');

-- A refused insert in NB-101 and a new record in another study change nothing.
select tests.authenticate_as('study_staff');
do $$
begin
  insert into public.records (study_id, record_type, version_label)
  values (tests.study_id('NB-101'), 'contract', 'refused');
exception when insufficient_privilege then null;
end;
$$;
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, supersedes_id)
values (tests.study_id('NB-404'), 'contract', 'b-contract-2', tests.record_id('contract', 'b-contract'));
select tests.clear_authentication();
select is(
  (select count(*) from public.readiness_signoffs where study_id = tests.study_id('NB-101') and voided_at is null),
  1::bigint, 'T14 (effect): a refused insert or a record in another study leaves the readiness sign-off active');
select results_eq('readiness_history', $$values (3::bigint, 2::bigint)$$,
  'T14 (effect): void readiness sign-offs are kept as history');

-- ---------------------------------------------------------------------------
-- T14: changes to what is required void the readiness sign-off. Before each change,
-- postgres makes sure that exactly one readiness sign-off is active.
-- ---------------------------------------------------------------------------
prepare active_readiness as
  select count(*) from public.readiness_signoffs where study_id = tests.study_id('NB-101') and voided_at is null;

update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101') and voided_at is null;
insert into public.readiness_signoffs (study_id, signed_by) values (tests.study_id('NB-101'), tests.user_id('pi'));
select tests.authenticate_as('crc');
insert into public.memberships (study_id, user_id, role)
values (tests.study_id('NB-101'), tests.user_id('new_staff'), 'study_staff');
select tests.clear_authentication();
select results_eq('active_readiness', $$values (0::bigint)$$,
  'T14 (effect): adding a member voids the readiness sign-off');

update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101') and voided_at is null;
insert into public.readiness_signoffs (study_id, signed_by) values (tests.study_id('NB-101'), tests.user_id('pi'));
select tests.authenticate_as('crc');
update public.memberships set role = 'site_qm'
where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_staff');
select tests.clear_authentication();
select results_eq('active_readiness', $$values (0::bigint)$$,
  'T14 (effect): changing a member''s role voids the readiness sign-off');

-- Roles without personal records change nothing that is required. The role is part of the
-- result, so the check also proves that the membership change went through.
update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101') and voided_at is null;
insert into public.readiness_signoffs (study_id, signed_by) values (tests.study_id('NB-101'), tests.user_id('pi'));
select tests.authenticate_as('crc');
insert into public.memberships (study_id, user_id, role)
values (tests.study_id('NB-101'), tests.user_id('new_cra'), 'sponsor_cra');
select tests.clear_authentication();
select results_eq(
  $$select m.role::text, (select count(*) from public.readiness_signoffs r where r.study_id = m.study_id and r.voided_at is null)
    from public.memberships m where m.study_id = tests.study_id('NB-101') and m.user_id = tests.user_id('new_cra')$$,
  $$values ('sponsor_cra'::text, 1::bigint)$$,
  'T14 (effect): adding a sponsor CRA leaves the readiness sign-off active');

select tests.authenticate_as('crc');
update public.memberships set role = 'sponsor_cra'
where study_id = tests.study_id('NB-101') and user_id = tests.user_id('new_staff');
select tests.clear_authentication();
select results_eq(
  $$select m.role::text, (select count(*) from public.readiness_signoffs r where r.study_id = m.study_id and r.voided_at is null)
    from public.memberships m where m.study_id = tests.study_id('NB-101') and m.user_id = tests.user_id('new_staff')$$,
  $$values ('sponsor_cra'::text, 1::bigint)$$,
  'T14 (effect): changing a site QM to sponsor CRA leaves the readiness sign-off active');

update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101') and voided_at is null;
insert into public.readiness_signoffs (study_id, signed_by) values (tests.study_id('NB-101'), tests.user_id('pi'));
select tests.authenticate_as('crc');
update public.validity_rules set validity_days = 730
where study_id = tests.study_id('NB-101') and record_type = 'cv';
select tests.clear_authentication();
select results_eq('active_readiness', $$values (0::bigint)$$,
  'T14 (effect): changing a validity rule voids the readiness sign-off');

update public.readiness_signoffs set voided_at = now() where study_id = tests.study_id('NB-101') and voided_at is null;
insert into public.readiness_signoffs (study_id, signed_by) values (tests.study_id('NB-101'), tests.user_id('pi'));
select tests.authenticate_as('crc');
update public.studies set status = 'close_out' where id = tests.study_id('NB-101');
select tests.clear_authentication();
select results_eq('active_readiness', $$values (0::bigint)$$,
  'T14 (effect): changing the study status voids the readiness sign-off');

select * from finish();
rollback;
