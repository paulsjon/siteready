-- AC1 first CRC lead (T18): only a CRC lead can make a CRC lead, so the first one is made
-- with the secret key (role service_role, scripts/seed-demo.mjs).
begin;
select plan(12);

select tests.seed_northbridge();

-- service_role has no access to schema tests, so the id travels as a setting.
select set_config('test.pending_id', tests.user_id('pending')::text, true);

-- A new project: nobody is CRC lead yet.
update public.profiles set is_crc_lead = false where is_crc_lead;
select is_empty($$select 1 from public.profiles where is_crc_lead$$, 'T18: precondition - there is no CRC lead');

-- Signed-in users and anonymous visitors cannot fill the gap.
select tests.authenticate_as('pending');
select throws_ok($$update public.profiles set status = 'active', is_crc_lead = true where id = tests.user_id('pending')$$,
  '42501', null, 'T18: pending user cannot make themselves the first CRC lead');
select tests.authenticate_as('crc');
select throws_ok($$update public.profiles set is_crc_lead = true where id = tests.user_id('crc')$$,
  '42501', null, 'T18: study CRC cannot make themselves the first CRC lead');
select tests.authenticate_as_anon();
select throws_ok($$update public.profiles set is_crc_lead = true$$,
  '42501', null, 'T18: anonymous visitor cannot make a CRC lead');
select throws_ok($$select app.is_crc_lead()$$,
  '42501', null, 'T18: anonymous visitor cannot execute app.is_crc_lead');

-- authenticated must be able to execute it, because the RLS policies call it as the caller.
-- It takes no argument and answers for the caller only.
select tests.authenticate_as('crc');
select is(app.is_crc_lead(), false, 'T18: app.is_crc_lead tells a study CRC only that they are not CRC lead');

-- The secret key makes the first CRC lead. In real use this is a new connection. Here the
-- guard trigger has already run for other roles, and with its cached plan the schema
-- permission would not be checked again: the test would pass without the grants.
select tests.clear_authentication();
discard plans;
select set_config('role', 'service_role', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select lives_ok(
  $$update public.profiles set status = 'active', is_crc_lead = true where id = current_setting('test.pending_id')::uuid$$,
  'T18: service_role makes the first CRC lead');

select set_config('role', 'none', true);
select set_config('request.jwt.claims', '', true);
select results_eq(
  $$select id, status::text from public.profiles where is_crc_lead$$,
  $$select tests.user_id('pending'), 'active'::text$$,
  'T18 (effect): exactly that user is CRC lead, and active');
select tests.authenticate_as('pending');
select is(app.is_crc_lead(), true, 'T18 (effect): the new CRC lead is recognised');

-- Nothing beyond these two grants.
select tests.clear_authentication();
select results_eq(
  $$select p.proname::text collate "default" from pg_proc p
    where p.pronamespace = 'app'::regnamespace and has_function_privilege('service_role', p.oid, 'execute')$$,
  $$values ('is_crc_lead'::text)$$,
  'T18: service_role executes no other function of schema app');
select is(has_schema_privilege('service_role', 'app', 'create'), false, 'T18: service_role creates nothing in schema app');
select is_empty(
  $$select p.proname from pg_proc p
    where p.pronamespace = 'app'::regnamespace and has_function_privilege('anon', p.oid, 'execute')$$,
  'T18: anonymous visitor executes no function of schema app');

select * from finish();
rollback;
