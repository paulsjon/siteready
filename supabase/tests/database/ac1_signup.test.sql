-- AC1 Sign-up: T01, T02, T18 (docs/spec.md, docs/access-matrix.md).
-- Expected to fail until the schema slice lands (tests first).
begin;
select plan(40);

select tests.seed_northbridge();
select tests.seed_records();

-- Preconditions as postgres, so the "no rows" checks below are not vacuous.
select isnt_empty($$select 1 from public.studies$$,      'T02: precondition - fixture has studies');
select isnt_empty($$select 1 from public.memberships$$,  'T02: precondition - fixture has memberships');
select isnt_empty($$select 1 from public.record_types$$, 'T02: precondition - record types are seeded');
select isnt_empty($$select 1 from public.records$$,      'T02: precondition - fixture has records');

-- T01: anonymous visitor is refused every app table and view (no grants to anon).
select tests.authenticate_as_anon();
select throws_ok($$select * from public.profiles$$,           '42501', null, 'T01: anonymous visitor is refused profiles');
select throws_ok($$select * from public.studies$$,            '42501', null, 'T01: anonymous visitor is refused studies');
select throws_ok($$select * from public.memberships$$,        '42501', null, 'T01: anonymous visitor is refused memberships');
select throws_ok($$select * from public.record_types$$,       '42501', null, 'T01: anonymous visitor is refused record_types');
select throws_ok($$select * from public.validity_rules$$,     '42501', null, 'T01: anonymous visitor is refused validity_rules');
select throws_ok($$select * from public.records$$,            '42501', null, 'T01: anonymous visitor is refused records');
select throws_ok($$select * from public.signoffs$$,           '42501', null, 'T01: anonymous visitor is refused signoffs');
select throws_ok($$select * from public.readiness_signoffs$$, '42501', null, 'T01: anonymous visitor is refused readiness_signoffs');
select throws_ok($$select * from public.internal_checks$$,    '42501', null, 'T01: anonymous visitor is refused internal_checks');
select throws_ok($$select * from public.readiness_items$$,    '42501', null, 'T01: anonymous visitor is refused readiness_items');
select throws_ok($$select * from public.readiness_summary$$,  '42501', null, 'T01: anonymous visitor is refused readiness_summary');

-- T02: pending user sees nothing but their own profile.
select tests.authenticate_as('pending');
select is_empty($$select * from public.studies$$,            'T02: pending user reads no studies');
select is_empty($$select * from public.memberships$$,        'T02: pending user reads no memberships');
select is_empty($$select * from public.record_types$$,       'T02: pending user reads no record_types');
select is_empty($$select * from public.validity_rules$$,     'T02: pending user reads no validity_rules');
select is_empty($$select * from public.records$$,            'T02: pending user reads no records');
select is_empty($$select * from public.signoffs$$,           'T02: pending user reads no signoffs');
select is_empty($$select * from public.readiness_signoffs$$, 'T02: pending user reads no readiness_signoffs');
select is_empty($$select * from public.internal_checks$$,    'T02: pending user reads no internal_checks');
select is_empty($$select * from public.readiness_items$$,    'T02: pending user reads no readiness_items');
select is_empty($$select * from public.readiness_summary$$,  'T02: pending user reads no readiness_summary');
select results_eq(
  $$select id, status::text from public.profiles$$,
  $$values (tests.user_id('pending'), 'pending'::text)$$,
  'T02: pending user reads only their own profile, status pending'
);
select throws_ok(
  $$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  '42501', null, 'T02: pending user cannot approve themselves'
);

-- T18: only the CRC lead approves users and creates studies.
select tests.authenticate_as('crc');
select throws_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  '42501', null, 'T18: study CRC cannot approve a pending user');
select tests.authenticate_as('pi');
select throws_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  '42501', null, 'T18: PI cannot approve a pending user');
select tests.authenticate_as('site_monitor');
select throws_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  '42501', null, 'T18: site monitor cannot approve a pending user');
select tests.authenticate_as('sponsor_cra');
select throws_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  '42501', null, 'T18: sponsor CRA cannot approve a pending user');

select tests.authenticate_as('crc');
select throws_ok($$insert into public.studies (code, title, status, created_by)
                   values ('NB-999', 'Refused study (fictional)', 'feasibility', tests.user_id('crc'))$$,
  '42501', null, 'T18: study CRC cannot create a study');
select tests.authenticate_as('pi');
select throws_ok($$insert into public.studies (code, title, status, created_by)
                   values ('NB-999', 'Refused study (fictional)', 'feasibility', tests.user_id('pi'))$$,
  '42501', null, 'T18: PI cannot create a study');
select tests.authenticate_as('pending');
select throws_ok($$insert into public.studies (code, title, status, created_by)
                   values ('NB-999', 'Refused study (fictional)', 'feasibility', tests.user_id('pending'))$$,
  '42501', null, 'T18: pending user cannot create a study');

select tests.authenticate_as('crc');
select throws_ok($$update public.profiles set is_crc_lead = true where id = tests.user_id('crc')$$,
  '42501', null, 'T18: non-CRC-lead cannot make themselves CRC lead');

select tests.clear_authentication();
select is((select status::text from public.profiles where id = tests.user_id('pending')), 'pending',
  'T18 (effect): pending user is still pending after the refused approvals');

select tests.authenticate_as('crc_lead');
select lives_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  'T18: CRC lead approves a pending user');
select tests.clear_authentication();
select is((select status::text from public.profiles where id = tests.user_id('pending')), 'active',
  'T18 (effect): approved user is active');

select tests.authenticate_as('crc_lead');
select lives_ok($$insert into public.studies (code, title, status, created_by)
                  values ('NB-303', 'Northbridge CRU: new feasibility study (fictional)', 'feasibility', tests.user_id('crc_lead'))$$,
  'T18: CRC lead creates a study');
select isnt_empty($$select 1 from public.studies where code = 'NB-303'$$,
  'T18: CRC lead reads the study they created');

select * from finish();
rollback;
