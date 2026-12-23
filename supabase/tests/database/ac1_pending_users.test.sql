-- AC1 Sign-up: the CRC lead sees who asks for access, with the email address, before
-- approving (T18, docs/access-matrix.md). Nobody else ever gets an email address.
-- The seed has a pending user too, so queries compare with all pending profiles.
begin;
select plan(17);

select tests.seed_northbridge();

select has_function('public', 'pending_users', array[]::text[],
  'T18: the function for pending sign-ups exists');

-- The CRC lead reads the four facts, for pending users only.
select tests.authenticate_as('crc_lead');
select results_eq(
  $$select id, display_name, email, created_at from public.pending_users()
    where id = tests.user_id('pending')$$,
  $$select tests.user_id('pending'), 'Sam Okafor'::text, 'pending@northbridge.invalid'::text, now()$$,
  'T18: CRC lead reads id, name, email and sign-up date of a pending user');
select set_eq(
  $$select id from public.pending_users()$$,
  $$select id from public.profiles where status = 'pending'$$,
  'T18: CRC lead gets every pending user and no active one');

-- Everyone else gets nothing, CRCs included.
select tests.authenticate_as('crc');
select is_empty($$select * from public.pending_users()$$, 'T18: study CRC gets no pending users');
select tests.authenticate_as('crc_b');
select is_empty($$select * from public.pending_users()$$, 'T18: CRC of another study gets no pending users');
select tests.authenticate_as('pi');
select is_empty($$select * from public.pending_users()$$, 'T18: PI gets no pending users');
select tests.authenticate_as('study_staff');
select is_empty($$select * from public.pending_users()$$, 'T18: study staff gets no pending users');
select tests.authenticate_as('pharmacist');
select is_empty($$select * from public.pending_users()$$, 'T18: pharmacist gets no pending users');
select tests.authenticate_as('site_monitor');
select is_empty($$select * from public.pending_users()$$, 'T18: site monitor gets no pending users');
select tests.authenticate_as('site_qm');
select is_empty($$select * from public.pending_users()$$, 'T18: site QM gets no pending users');
select tests.authenticate_as('sponsor_cra');
select is_empty($$select * from public.pending_users()$$, 'T18: sponsor CRA gets no pending users');
select tests.authenticate_as('pending');
select is_empty($$select * from public.pending_users()$$, 'T02: pending user gets no pending users, not even themselves');
select tests.authenticate_as_anon();
select throws_ok($$select * from public.pending_users()$$, '42501', null, 'T01: anonymous visitor is refused pending_users');

-- Once approved, a user's email address is out of reach for the CRC lead as well.
select tests.authenticate_as('crc_lead');
select lives_ok($$update public.profiles set status = 'active' where id = tests.user_id('pending')$$,
  'T18: CRC lead approves the pending user');
select is_empty($$select * from public.pending_users() where id = tests.user_id('pending')$$,
  'T18 (effect): an approved user is no longer listed');

-- A CRC lead whose own account is not active gets nothing.
select tests.clear_authentication();
update public.profiles set status = 'pending' where id = tests.user_id('crc_lead');
select isnt_empty($$select 1 from public.profiles where status = 'pending'$$,
  'T18: precondition - there are pending users');
select tests.authenticate_as('crc_lead');
select is_empty($$select * from public.pending_users()$$, 'T18: a CRC lead without an active account gets no pending users');

select * from finish();
rollback;
