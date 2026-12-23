-- AC4 Readiness board: AC4-board, AC4-weighting (docs/spec.md, rules and risk weighting).
-- Data rules the board relies on (protocol link, state) are checked here too.
-- Expected to fail in part until the AC4 schema slice lands (tests first).
--
-- Decisions (Jon, 2026-12-23):
--   1. Ethics approvals and protocol trainings are linked to a protocol of the same study
--      (required for these two types, refused for all others). Linked to a protocol that
--      is no longer current, they are outdated.
--   2. An open IP excursion is an item with state `open` in any study status and counts
--      in both lost and total weight. Closed, it is no item.
--   3. A delegation entry is signed once CRC, member and PI have signed.
--   4. Other multi-instance types make one item per type, showing the worst state.
--   5. A record is valid through its last day; the earlier of expires_on and
--      effective_on + validity_days counts. Period set but no effective_on: outdated.
--   6. Excursions have state open or closed, other types have no state.
-- Order if several apply: missing, outdated, unsigned, expiring, ok.
--
-- The board is always read as a real role. Records are changed by the role that may do so;
-- sign-offs are inserted as postgres, their policies come with AC5.
-- owner_id is read through to_jsonb(): readiness_items lacks the column before the schema
-- slice, and a plain reference would abort the whole file instead of failing cleanly.
begin;
select plan(77);

select tests.seed_northbridge();
select tests.seed_records();

-- Figure, gaps, flag and the unweighted share of items without a gap, for NB-404.
prepare nb404_summary as
  select s.readiness_pct, s.gap_count::bigint, s.critical_gap,
         (select round(100.0 * count(*) filter (where i.state in ('ok', 'expiring')) / count(*), 1)
          from public.readiness_items i where i.study_id = s.study_id)
  from public.readiness_summary s
  where s.study_id = tests.study_id('NB-404');

-- ===========================================================================
-- NB-101: required items, visibility, data rules
-- ===========================================================================
select results_eq(
  $$select (select count(*) from public.records where study_id = tests.study_id('NB-101')),
           (select count(*) from public.signoffs s join public.records r on r.id = s.record_id
            where r.study_id = tests.study_id('NB-101'))$$,
  $$values (8::bigint, 0::bigint)$$,
  'AC4-board: precondition - NB-101 has 8 records and no sign-offs');

-- Required per member: crc, pi, study_staff, pharmacist, site_monitor.
select tests.authenticate_as('crc');
select results_eq(
  $$select count(*), sum(tier)::bigint from public.readiness_items where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 72::bigint)$$,
  'AC4-board: NB-101 requires 30 items (10 shared, 4 for each of 5 members), total weight 72');
select results_eq(
  $$select m.role::text, count(*)
    from public.readiness_items i
    join public.memberships m on m.study_id = i.study_id and m.user_id = (to_jsonb(i) ->> 'owner_id')::uuid
    where i.study_id = tests.study_id('NB-101')
    group by m.role order by m.role$$,
  $$values ('crc'::text, 4::bigint), ('pi', 4), ('study_staff', 4), ('pharmacist', 4), ('site_monitor', 4)$$,
  'AC4-board: personal records are required of five roles, not of the site QM or the sponsor CRA');

-- The summary is the same for every member and the CRC lead:
-- lost 61 of 72 (11 kept: protocol 2, ethics 3, receipt 3, three unsigned records 1 each).
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: study CRC sees 15.3 %, 27 gaps, critical flag');
select tests.authenticate_as('pi');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: PI sees the same summary as the CRC');
select tests.authenticate_as('study_staff');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: study staff sees the same summary as the CRC');
select tests.authenticate_as('pharmacist');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: pharmacist sees the same summary as the CRC');
select tests.authenticate_as('site_monitor');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: site monitor sees the same summary as the CRC');
select tests.authenticate_as('site_qm');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: site QM sees the same summary as the CRC');
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: sponsor CRA sees the same summary as the CRC');
select tests.authenticate_as('crc_lead');
select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  $$values (15.3, 27::bigint, true)$$, 'AC4-board: CRC lead sees the same summary as the CRC');

-- Item rows follow the read rights on records: all items, and how many are personal.
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id') from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 20::bigint)$$, 'AC4-board: CRC lead sees all items');
select tests.authenticate_as('crc');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id') from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 20::bigint)$$, 'AC4-board: study CRC sees all items');
select tests.authenticate_as('pi');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id') from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 20::bigint)$$, 'AC4-board: PI sees all items');
select tests.authenticate_as('site_monitor');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id') from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 20::bigint)$$, 'AC4-board: site monitor sees all items');
select tests.authenticate_as('site_qm');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id') from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 20::bigint)$$, 'AC4-board: site QM sees all items');
select tests.authenticate_as('sponsor_cra');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id') from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (30::bigint, 20::bigint)$$, 'AC4-board: sponsor CRA sees all items');

-- All items, personal items, own personal items: nobody else's, not even missing ones.
select tests.authenticate_as('study_staff');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id'),
           count(*) filter (where (to_jsonb(i) ->> 'owner_id')::uuid = tests.user_id('study_staff'))
    from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (14::bigint, 4::bigint, 4::bigint)$$,
  'AC4-board: study staff sees the 10 shared items and only their own 4 personal items');
select tests.authenticate_as('pharmacist');
select results_eq(
  $$select count(*), count(to_jsonb(i) ->> 'owner_id'),
           count(*) filter (where (to_jsonb(i) ->> 'owner_id')::uuid = tests.user_id('pharmacist'))
    from public.readiness_items i where study_id = tests.study_id('NB-101')$$,
  $$values (14::bigint, 4::bigint, 4::bigint)$$,
  'AC4-board: pharmacist sees the 10 shared items and only their own 4 personal items');

select tests.authenticate_as('crc_b');
select is_empty($$select 1 from public.readiness_summary where study_id = tests.study_id('NB-101')$$,
  'AC4-board: CRC of study B sees no summary of study A');
select is_empty($$select 1 from public.readiness_items where study_id = tests.study_id('NB-101')$$,
  'AC4-board: CRC of study B sees no items of study A');

-- ---------------------------------------------------------------------------
-- Data rules: protocol link. Different owners, so no attempt depends on another.
-- ---------------------------------------------------------------------------
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id)
                   values (tests.study_id('NB-202'), 'protocol_training', 'rule-x', tests.user_id('crc_b'), tests.record_id('protocol', 'v2'))$$,
  '23514', null, 'AC4-board: a protocol training cannot be linked to a protocol of another study');
select throws_ok($$insert into public.records (study_id, record_type, version_label, protocol_record_id)
                   values (tests.study_id('NB-202'), 'ethics_approval', 'rule-x', tests.record_id('protocol', 'v2'))$$,
  '23514', null, 'AC4-board: an ethics approval cannot be linked to a protocol of another study');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-202'), 'ethics_approval', 'rule-y')$$,
  '23514', null, 'AC4-board: an ethics approval needs a protocol link');
select tests.authenticate_as('crc');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id)
                   values (tests.study_id('NB-101'), 'protocol_training', 'rule-x', tests.user_id('site_monitor'))$$,
  '23514', null, 'AC4-board: a protocol training needs a protocol link');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id)
                   values (tests.study_id('NB-101'), 'protocol_training', 'rule-y', tests.user_id('pharmacist'), tests.record_id('ethics_approval', 'ethics-1'))$$,
  '23514', null, 'AC4-board: the protocol link must point to a protocol record');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id)
                   values (tests.study_id('NB-101'), 'cv', 'rule-x', tests.user_id('crc'), tests.record_id('protocol', 'v2'))$$,
  '23514', null, 'AC4-board: other record types have no protocol link');
select lives_ok($$insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id)
                  values (tests.study_id('NB-101'), 'protocol_training', 'pi-training-1', tests.user_id('pi'), tests.record_id('protocol', 'v2'))$$,
  'AC4-board: a protocol training linked to a protocol of the same study is accepted');

-- Data rules: state.
select throws_ok($$insert into public.records (study_id, record_type, version_label, state)
                   values (tests.study_id('NB-101'), 'contract', 'rule-x', 'open')$$,
  '23514', null, 'AC4-board: record types other than excursions have no state');
select tests.authenticate_as('pharmacist');
select throws_ok($$insert into public.records (study_id, record_type, version_label, state)
                   values (tests.study_id('NB-101'), 'ip_excursion', 'rule-x', 'pending')$$,
  '23514', null, 'AC4-board: an excursion state other than open or closed is refused');
select throws_ok($$insert into public.records (study_id, record_type, version_label)
                   values (tests.study_id('NB-101'), 'ip_excursion', 'rule-y')$$,
  '23514', null, 'AC4-board: an excursion needs a state');
select lives_ok($$insert into public.records (study_id, record_type, version_label, state)
                  values (tests.study_id('NB-101'), 'ip_excursion', 'exc-open', 'open')$$,
  'AC4-board: an open excursion is accepted');
select lives_ok($$insert into public.records (study_id, record_type, version_label, state)
                  values (tests.study_id('NB-101'), 'ip_excursion', 'exc-closed', 'closed')$$,
  'AC4-board: a closed excursion is accepted');

-- Callers who may not write get 42501 before any data rule can tell them something.
select tests.authenticate_as('study_staff');
select throws_ok($$insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id)
                   values (tests.study_id('NB-101'), 'protocol_training', 'rule-z', tests.user_id('study_staff'), tests.record_id('ethics_approval', 'ethics-1'))$$,
  '42501', null, 'AC4-board: study staff with a wrong protocol link is refused for lack of rights');
select throws_ok($$insert into public.records (study_id, record_type, version_label, state)
                   values (tests.study_id('NB-101'), 'ip_excursion', 'rule-z', 'pending')$$,
  '42501', null, 'AC4-board: study staff with a wrong excursion state is refused for lack of rights');

-- ---------------------------------------------------------------------------
-- Delegation entry: signed only with all three signatures.
-- ---------------------------------------------------------------------------
prepare nurse_delegation as
  select i.state::text, i.lost_weight::numeric
  from public.readiness_items i
  where i.study_id = tests.study_id('NB-101') and i.record_type = 'delegation_entry'
    and (to_jsonb(i) ->> 'owner_id')::uuid = tests.user_id('study_staff');

select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, owner_id, effective_on)
values (tests.study_id('NB-101'), 'delegation_entry', 'nurse-delegation-1', tests.user_id('study_staff'), current_date - 5);

select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('delegation_entry', 'nurse-delegation-1'), tests.user_id('crc'), 'delegation_creator');
select tests.authenticate_as('crc');
select results_eq('nurse_delegation', $$values ('unsigned'::text, 1.5)$$,
  'AC4-board: a delegation entry signed by the CRC only is unsigned, half of 3 lost');

select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('delegation_entry', 'nurse-delegation-1'), tests.user_id('study_staff'), 'delegation_member');
select tests.authenticate_as('crc');
select results_eq('nurse_delegation', $$values ('unsigned'::text, 1.5)$$,
  'AC4-board: a delegation entry without the PI''s approval is unsigned');

select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('delegation_entry', 'nurse-delegation-1'), tests.user_id('pi'), 'delegation_approver');
select tests.authenticate_as('crc');
select results_eq('nurse_delegation', $$values ('ok'::text, 0::numeric)$$,
  'AC4-board: a delegation entry signed by CRC, member and PI is ok');

-- ---------------------------------------------------------------------------
-- Multi-instance types: one item per type, worst state.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, effective_on)
values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-2', current_date - 3);
select results_eq(
  $$select state::text, lost_weight::numeric from public.readiness_items
    where study_id = tests.study_id('NB-101') and record_type = 'ip_shipment_receipt'$$,
  $$values ('ok'::text, 0::numeric)$$,
  'AC4-board: two valid shipment receipts make one item, ok');
insert into public.records (study_id, record_type, version_label, effective_on, expires_on)
values (tests.study_id('NB-101'), 'ip_shipment_receipt', 'shipment-3', current_date - 60, current_date - 1);
select results_eq(
  $$select state::text, lost_weight::numeric from public.readiness_items
    where study_id = tests.study_id('NB-101') and record_type = 'ip_shipment_receipt'$$,
  $$values ('outdated'::text, 3::numeric)$$,
  'AC4-board: one expired receipt among three makes the single item outdated');

-- ===========================================================================
-- NB-404: the spec's worked example, 20 required items with total weight 40
-- ===========================================================================
select tests.clear_authentication();
select tests.seed_board();

select results_eq(
  $$select m.role::text from public.memberships m where m.study_id = tests.study_id('NB-404') order by m.role$$,
  $$values ('crc'::text), ('pi'), ('study_staff'), ('pharmacist'), ('site_qm'), ('sponsor_cra')$$,
  'AC4-weighting: precondition - NB-404 has six members, four of them with personal records');
select results_eq(
  $$select record_type, tier::integer from public.validity_rules
    where study_id = tests.study_id('NB-404') and 'start_up' = any (required_in)
    order by record_type collate "C"$$,
  $$values ('confidentiality_agreement'::text, 1), ('contract', 1), ('cv', 2), ('ethics_approval', 3),
           ('feasibility', 1), ('gcp_training', 2), ('ip_handling_instructions', 2), ('ip_storage_log', 1),
           ('protocol', 2), ('protocol_training', 3), ('source_template', 1)$$,
  'AC4-weighting: precondition - NB-404 requires 8 shared types (weight 12) and 3 personal types (weight 7)');
select results_eq(
  $$select (select count(*) from public.records where study_id = tests.study_id('NB-404') and is_current),
           (select count(*) from public.signoffs s join public.records r on r.id = s.record_id
            where r.study_id = tests.study_id('NB-404') and s.kind = 'owner' and s.voided_at is null)$$,
  $$values (19::bigint, 11::bigint)$$,
  'AC4-weighting: precondition - NB-404 has 19 current records and 11 owner sign-offs');

select tests.authenticate_as('crc');
select results_eq(
  $$select count(*), sum(tier)::bigint from public.readiness_items where study_id = tests.study_id('NB-404')$$,
  $$values (20::bigint, 40::bigint)$$,
  'AC4-board: NB-404 requires 20 items with total weight 40');
select results_eq(
  $$select i.record_type, (to_jsonb(i) ->> 'owner_id')::uuid, i.state::text, i.tier::integer, i.lost_weight::numeric
    from public.readiness_items i
    where i.study_id = tests.study_id('NB-404') and i.state <> 'ok'
    order by i.record_type collate "C"$$,
  $$values ('cv'::text,          tests.user_id('pi'),          'unsigned'::text, 2, 1::numeric),
           ('ethics_approval',   null,                         'missing',        3, 3),
           ('gcp_training',      tests.user_id('pharmacist'),  'expiring',       2, 0),
           ('protocol_training', tests.user_id('study_staff'), 'outdated',       3, 3)$$,
  'AC4-board: lists the unsigned CV, missing ethics approval, expiring GCP and outdated training');
select results_eq(
  $$select count(*), sum(lost_weight)::numeric from public.readiness_items
    where study_id = tests.study_id('NB-404') and state = 'ok'$$,
  $$values (16::bigint, 0::numeric)$$,
  'AC4-board: the other 16 items are ok and lose no weight');
select results_eq(
  $$select record_type, record_id from public.readiness_items
    where study_id = tests.study_id('NB-404') and state in ('missing', 'outdated')
    order by record_type collate "C"$$,
  $$values ('ethics_approval'::text, null::uuid),
           ('protocol_training', tests.record_id('protocol_training', 'b-study_staff-training'))$$,
  'AC4-board: a missing item has no record, an outdated item points to its record');

select results_eq(
  $$select readiness_pct, gap_count::bigint, critical_gap from public.readiness_summary where study_id = tests.study_id('NB-404')$$,
  $$values (82.5, 3::bigint, true)$$,
  'AC4-weighting: worked example - 33 of 40 is 82.5 %, 3 gaps, critical flag on');
select results_eq('nb404_summary', $$values (82.5, 3::bigint, true, 85.0)$$,
  'AC4-weighting: worked example - the unweighted share would be 85 %, so the figures differ');

-- ---------------------------------------------------------------------------
-- AC4-weighting: fix the three gaps, then one gap at a time.
-- ---------------------------------------------------------------------------
insert into public.records (study_id, record_type, version_label, protocol_record_id, effective_on, expires_on)
values (tests.study_id('NB-404'), 'ethics_approval', 'b-ethics-1', tests.record_id('protocol', 'b-v3'), current_date - 10, current_date + 300);
insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'protocol_training', 'b-study_staff-training-2', tests.user_id('study_staff'),
        tests.record_id('protocol', 'b-v3'), current_date, tests.record_id('protocol_training', 'b-study_staff-training'));
select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind) values
  (tests.record_id('protocol_training', 'b-study_staff-training-2'), tests.user_id('study_staff'), 'owner'),
  (tests.record_id('cv', 'b-pi-cv'), tests.user_id('pi'), 'owner');

select tests.authenticate_as('crc');
select results_eq(
  $$select s.readiness_pct, s.gap_count::bigint, s.critical_gap,
           (select count(*) from public.readiness_items i where i.study_id = s.study_id and i.state = 'expiring')
    from public.readiness_summary s where s.study_id = tests.study_id('NB-404')$$,
  $$values (100.0, 0::bigint, false, 1::bigint)$$,
  'AC4-weighting: with only the GCP certificate expiring the figure is 100 %, no gap, flag off');

insert into public.records (study_id, record_type, version_label, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'confidentiality_agreement', 'b-nda-2', current_date - 1, tests.record_id('confidentiality_agreement', 'b-nda'));
select results_eq('nb404_summary', $$values (97.5, 1::bigint, false, 95.0)$$,
  'AC4-weighting: an expired confidentiality agreement costs 1 of 40 and leaves the critical flag off');
insert into public.records (study_id, record_type, version_label, supersedes_id)
values (tests.study_id('NB-404'), 'confidentiality_agreement', 'b-nda-3', tests.record_id('confidentiality_agreement', 'b-nda-2'));

insert into public.records (study_id, record_type, version_label, protocol_record_id, effective_on, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'ethics_approval', 'b-ethics-2', tests.record_id('protocol', 'b-v3'),
        current_date - 200, current_date - 1, tests.record_id('ethics_approval', 'b-ethics-1'));
select results_eq('nb404_summary', $$values (92.5, 1::bigint, true, 95.0)$$,
  'AC4-weighting: an expired ethics approval costs 3 of 40 and turns the critical flag on');

insert into public.records (study_id, record_type, version_label, protocol_record_id, effective_on, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'ethics_approval', 'b-ethics-3', tests.record_id('protocol', 'b-v3'),
        current_date - 200, current_date + 10, tests.record_id('ethics_approval', 'b-ethics-2'));
select results_eq(
  $$select s.readiness_pct, s.gap_count::bigint, s.critical_gap,
           (select i.state::text from public.readiness_items i where i.study_id = s.study_id and i.record_type = 'ethics_approval')
    from public.readiness_summary s where s.study_id = tests.study_id('NB-404')$$,
  $$values (100.0, 0::bigint, false, 'expiring'::text)$$,
  'AC4-weighting: an expiring ethics approval is a warning, not a gap, flag off');

select tests.clear_authentication();
update public.signoffs set voided_at = now()
where record_id = tests.record_id('protocol_training', 'b-study_staff-training-2');
select tests.authenticate_as('crc');
select results_eq('nb404_summary', $$values (96.3, 1::bigint, true, 95.0)$$,
  'AC4-weighting: an unsigned protocol training costs half of 3 and is a critical gap');
select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('protocol_training', 'b-study_staff-training-2'), tests.user_id('study_staff'), 'owner');

-- ---------------------------------------------------------------------------
-- AC4-board: end of validity. Contract (tier 1) by expires_on.
-- ---------------------------------------------------------------------------
prepare nb404_contract as
  select state::text, lost_weight::numeric from public.readiness_items
  where study_id = tests.study_id('NB-404') and record_type = 'contract';
prepare nb404_source as
  select state::text, lost_weight::numeric from public.readiness_items
  where study_id = tests.study_id('NB-404') and record_type = 'source_template';

select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'contract', 'b-contract-2', current_date - 1, tests.record_id('contract', 'b-contract'));
select results_eq('nb404_contract', $$values ('outdated'::text, 1::numeric)$$,
  'AC4-board: a record that ended yesterday is outdated');
insert into public.records (study_id, record_type, version_label, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'contract', 'b-contract-3', current_date, tests.record_id('contract', 'b-contract-2'));
select results_eq('nb404_contract', $$values ('expiring'::text, 0::numeric)$$,
  'AC4-board: a record that ends today is still valid, expiring');
insert into public.records (study_id, record_type, version_label, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'contract', 'b-contract-4', current_date + 30, tests.record_id('contract', 'b-contract-3'));
select results_eq('nb404_contract', $$values ('expiring'::text, 0::numeric)$$,
  'AC4-board: a record that ends in 30 days is expiring');
insert into public.records (study_id, record_type, version_label, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'contract', 'b-contract-5', current_date + 31, tests.record_id('contract', 'b-contract-4'));
select results_eq('nb404_contract', $$values ('ok'::text, 0::numeric)$$,
  'AC4-board: a record that ends in 31 days is ok');

-- Source template (tier 1) by a validity period of 365 days.
update public.validity_rules set validity_days = 365
where study_id = tests.study_id('NB-404') and record_type = 'source_template';
insert into public.records (study_id, record_type, version_label, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'source_template', 'b-source-2', current_date - 366, tests.record_id('source_template', 'b-source'));
select results_eq('nb404_source', $$values ('outdated'::text, 1::numeric)$$,
  'AC4-board: a record past its validity period is outdated');
insert into public.records (study_id, record_type, version_label, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'source_template', 'b-source-3', current_date - 340, tests.record_id('source_template', 'b-source-2'));
select results_eq('nb404_source', $$values ('expiring'::text, 0::numeric)$$,
  'AC4-board: a record whose validity period ends in 25 days is expiring');
insert into public.records (study_id, record_type, version_label, effective_on, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'source_template', 'b-source-4', current_date - 366, current_date + 100, tests.record_id('source_template', 'b-source-3'));
select results_eq('nb404_source', $$values ('outdated'::text, 1::numeric)$$,
  'AC4-board: the earlier end counts - period over, expires_on still ahead');
insert into public.records (study_id, record_type, version_label, supersedes_id)
values (tests.study_id('NB-404'), 'source_template', 'b-source-5', tests.record_id('source_template', 'b-source-4'));
select results_eq('nb404_source', $$values ('outdated'::text, 1::numeric)$$,
  'AC4-board: a validity period without an effective date is outdated');
insert into public.records (study_id, record_type, version_label, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'source_template', 'b-source-6', current_date, tests.record_id('source_template', 'b-source-5'));

-- ---------------------------------------------------------------------------
-- AC4-board: sign-offs, on the PI's CV (tier 2).
-- ---------------------------------------------------------------------------
prepare pi_cv as
  select i.state::text, i.lost_weight::numeric from public.readiness_items i
  where i.study_id = tests.study_id('NB-404') and i.record_type = 'cv'
    and (to_jsonb(i) ->> 'owner_id')::uuid = tests.user_id('pi');

select results_eq('pi_cv', $$values ('ok'::text, 0::numeric)$$,
  'AC4-board: a CV signed by its owner is ok');
select tests.clear_authentication();
update public.signoffs set voided_at = now() where record_id = tests.record_id('cv', 'b-pi-cv');
select tests.authenticate_as('crc');
select results_eq('pi_cv', $$values ('unsigned'::text, 1::numeric)$$,
  'AC4-board: a CV whose sign-off is void is unsigned, half of 2 lost');

select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind)
values (tests.record_id('cv', 'b-pi-cv'), tests.user_id('pi'), 'owner');
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
values (tests.study_id('NB-404'), 'cv', 'b-pi-cv-2', tests.user_id('pi'), tests.record_id('cv', 'b-pi-cv'));
select results_eq('pi_cv', $$values ('unsigned'::text, 1::numeric)$$,
  'AC4-board: a new version is unsigned, the sign-off of the old one does not count');
insert into public.records (study_id, record_type, version_label, owner_id, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'cv', 'b-pi-cv-3', tests.user_id('pi'), current_date + 10, tests.record_id('cv', 'b-pi-cv-2'));
select results_eq('pi_cv', $$values ('unsigned'::text, 1::numeric)$$,
  'AC4-board: unsigned goes before expiring');
insert into public.records (study_id, record_type, version_label, owner_id, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'cv', 'b-pi-cv-4', tests.user_id('pi'), current_date - 1, tests.record_id('cv', 'b-pi-cv-3'));
select results_eq('pi_cv', $$values ('outdated'::text, 2::numeric)$$,
  'AC4-board: outdated goes before unsigned, full weight lost');
insert into public.records (study_id, record_type, version_label, owner_id, supersedes_id)
values (tests.study_id('NB-404'), 'cv', 'b-pi-cv-5', tests.user_id('pi'), tests.record_id('cv', 'b-pi-cv-4'));
update public.validity_rules set needs_signoff = false
where study_id = tests.study_id('NB-404') and record_type = 'cv';
select results_eq('pi_cv', $$values ('ok'::text, 0::numeric)$$,
  'AC4-board: without the sign-off rule an unsigned CV is ok');

-- ---------------------------------------------------------------------------
-- AC4-board: a new protocol version outdates trainings and the ethics approval.
-- ---------------------------------------------------------------------------
select results_eq(
  $$select i.state::text, i.lost_weight::numeric from public.readiness_items i
    where i.study_id = tests.study_id('NB-404') and i.record_type = 'protocol_training'
      and (to_jsonb(i) ->> 'owner_id')::uuid = tests.user_id('study_staff')$$,
  $$values ('ok'::text, 0::numeric)$$,
  'AC4-board: a signed training on the current protocol version is ok');

insert into public.records (study_id, record_type, version_label, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'protocol', 'b-v4', current_date, tests.record_id('protocol', 'b-v3'));
select results_eq(
  $$select count(*), sum(lost_weight)::numeric from public.readiness_items
    where study_id = tests.study_id('NB-404') and record_type = 'protocol_training' and state = 'outdated'$$,
  $$values (4::bigint, 12::numeric)$$,
  'AC4-board: after protocol v4 all four trainings on v3 are outdated');
select results_eq(
  $$select state::text, lost_weight::numeric from public.readiness_items
    where study_id = tests.study_id('NB-404') and record_type = 'ethics_approval'$$,
  $$values ('outdated'::text, 3::numeric)$$,
  'AC4-board: after protocol v4 the ethics approval for v3 is outdated');

-- Everyone is trained on v4 and signs, so only the ethics approval is left.
insert into public.records (study_id, record_type, version_label, owner_id, protocol_record_id, effective_on, supersedes_id)
select r.study_id, r.record_type, 'v4-' || r.version_label, r.owner_id, tests.record_id('protocol', 'b-v4'), current_date, r.id
from public.records r
where r.study_id = tests.study_id('NB-404') and r.record_type = 'protocol_training' and r.is_current;
select tests.clear_authentication();
insert into public.signoffs (record_id, signer_id, kind)
select r.id, r.owner_id, 'owner' from public.records r
where r.study_id = tests.study_id('NB-404') and r.record_type = 'protocol_training' and r.is_current;
select tests.authenticate_as('crc');
select results_eq('nb404_summary', $$values (92.5, 1::bigint, true, 95.0)$$,
  'AC4-board: the ethics approval for v3 alone keeps the critical flag on');

insert into public.records (study_id, record_type, version_label, protocol_record_id, effective_on, expires_on, supersedes_id)
values (tests.study_id('NB-404'), 'ethics_approval', 'b-ethics-4', tests.record_id('protocol', 'b-v4'),
        current_date, current_date + 365, tests.record_id('ethics_approval', 'b-ethics-3'));
select results_eq('nb404_summary', $$values (100.0, 0::bigint, false, 100.0)$$,
  'AC4-board: a new ethics approval linked to v4 closes the gap and turns the flag off');

-- ---------------------------------------------------------------------------
-- AC4-board: open excursions are gaps in any study status.
-- ---------------------------------------------------------------------------
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, state, effective_on)
values (tests.study_id('NB-404'), 'ip_excursion', 'b-exc-1', 'open', current_date);
select results_eq(
  $$select i.state::text, i.lost_weight::numeric, s.readiness_pct, s.critical_gap
    from public.readiness_items i join public.readiness_summary s on s.study_id = i.study_id
    where i.study_id = tests.study_id('NB-404') and i.record_type = 'ip_excursion'$$,
  $$values ('open'::text, 3::numeric, 93.0, true)$$,
  'AC4-board: an open excursion is a critical gap, 40 of 43 is 93 %');
insert into public.records (study_id, record_type, version_label, state, effective_on)
values (tests.study_id('NB-404'), 'ip_excursion', 'b-exc-2', 'open', current_date);
select results_eq(
  $$select count(*), min(s.gap_count)::bigint
    from public.readiness_items i join public.readiness_summary s on s.study_id = i.study_id
    where i.study_id = tests.study_id('NB-404') and i.record_type = 'ip_excursion'$$,
  $$values (2::bigint, 2::bigint)$$,
  'AC4-board: two open excursions are two gaps');
insert into public.records (study_id, record_type, version_label, state, effective_on, supersedes_id)
values (tests.study_id('NB-404'), 'ip_excursion', 'b-exc-1-closed', 'closed', current_date, tests.record_id('ip_excursion', 'b-exc-1'));
select results_eq(
  $$select record_id from public.readiness_items
    where study_id = tests.study_id('NB-404') and record_type = 'ip_excursion'$$,
  $$values (tests.record_id('ip_excursion', 'b-exc-2'))$$,
  'AC4-board: a closed excursion is no longer an item');

-- A study that starts in feasibility: the status only moves forward (AC8).
select tests.clear_authentication();
insert into public.studies (code, title, status, created_by)
values ('NB-405', 'Northbridge CRU: study in feasibility (fictional)', 'feasibility', tests.user_id('crc_lead'));
insert into public.memberships (study_id, user_id, role, added_by) values
  (tests.study_id('NB-405'), tests.user_id('crc'),        'crc',        tests.user_id('crc_lead')),
  (tests.study_id('NB-405'), tests.user_id('pharmacist'), 'pharmacist', tests.user_id('crc'));
select tests.authenticate_as('pharmacist');
insert into public.records (study_id, record_type, version_label, state, effective_on)
values (tests.study_id('NB-405'), 'ip_excursion', 'c-exc-1', 'open', current_date);
select tests.authenticate_as('crc');
insert into public.records (study_id, record_type, version_label, effective_on) values
  (tests.study_id('NB-405'), 'confidentiality_agreement', 'c-nda',         current_date - 5),
  (tests.study_id('NB-405'), 'feasibility',               'c-feasibility', current_date - 5);
select results_eq(
  $$select record_type, state::text from public.readiness_items
    where study_id = tests.study_id('NB-405') order by record_type collate "C"$$,
  $$values ('confidentiality_agreement'::text, 'ok'::text), ('feasibility', 'ok'), ('ip_excursion', 'open')$$,
  'AC4-board: in feasibility, where no IP record is required, the open excursion is still a gap');

select * from finish();
rollback;
