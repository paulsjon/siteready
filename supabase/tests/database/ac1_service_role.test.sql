-- AC1 (T18): the secret key (role service_role) can do exactly what scripts/seed-demo.mjs
-- needs and nothing else. It bypasses RLS, so these privileges are its only limit.
-- Effective privileges are checked, so a right that comes through PUBLIC counts too.
begin;
select plan(17);

select tests.seed_northbridge();
-- service_role has no access to schema tests, so the id travels as a setting.
select set_config('test.pending_id', tests.user_id('pending')::text, true);

-- The exact privilege set.
select is_empty(
  $$select c.relname::text, p.privilege
    from pg_class c
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) as p (privilege)
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f')
      and has_table_privilege('service_role', c.oid, p.privilege)
    order by 1, 2$$,
  'T18: service_role has no privilege on a whole table or view of schema public');
select set_eq(
  $$select c.relname::text, a.attname::text, p.privilege
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) as p (privilege)
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f')
      and has_column_privilege('service_role', c.oid, a.attnum, p.privilege)$$,
  $$values ('studies', 'code', 'SELECT'),
           ('record_types', 'code', 'SELECT'),
           ('profiles', 'id', 'SELECT'),
           ('profiles', 'status', 'UPDATE'),
           ('profiles', 'is_crc_lead', 'UPDATE')$$,
  'T18: service_role has exactly the five column privileges of the demo data script');
select set_eq(
  $$select p.oid::regprocedure::text from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'app'::regnamespace)
      and has_function_privilege('service_role', p.oid, 'EXECUTE')$$,
  $$values ('app.is_crc_lead()')$$,
  'T18: service_role executes only app.is_crc_lead in schemas public and app');

-- What the script does with the secret key works.
select tests.clear_authentication();
discard plans; -- see ac1_first_lead.test.sql
select set_config('role', 'service_role', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select lives_ok($$select code from public.studies where code in ('NB-601', 'NB-602')$$,
  'T18: service_role looks for the demo studies');
select is((select count(code) from public.record_types), 18::bigint,
  'T18: service_role counts the record types');
select lives_ok(
  $$update public.profiles set status = 'pending' where id = '00000000-0000-0000-0000-000000000000'$$,
  'T18: service_role tests its right to change profiles');
select results_eq(
  $$update public.profiles set status = 'active', is_crc_lead = true
    where id = current_setting('test.pending_id')::uuid returning id$$,
  $$select current_setting('test.pending_id')::uuid$$,
  'T18: service_role makes the first CRC lead and gets the id back');

-- Examples of what it does not do.
select throws_ok($$select display_name from public.profiles$$,
  '42501', null, 'T18: service_role cannot read names');
select throws_ok($$select id from public.records$$,
  '42501', null, 'T18: service_role cannot read records');
select throws_ok($$insert into public.studies (code, title) values ('NB-699', 'Not allowed (fictional)')$$,
  '42501', null, 'T18: service_role cannot create a study');
select throws_ok($$delete from public.signoffs$$,
  '42501', null, 'T13: service_role cannot delete sign-offs');
select throws_ok($$truncate public.internal_checks$$,
  '42501', null, 'T13: service_role cannot empty the internal checks');
select throws_ok($$select * from public.pending_users()$$,
  '42501', null, 'T18: service_role cannot execute pending_users');

-- Objects that a later migration creates get no automatic privileges either.
select set_config('role', 'none', true);
select set_config('request.jwt.claims', '', true);
create table public.later_table (id integer);
create sequence public.later_sequence;
create function public.later_function() returns integer language sql as 'select 1';
select is_empty(
  $$select p.privilege
    from unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) as p (privilege)
    where has_table_privilege('service_role', 'public.later_table', p.privilege)$$,
  'T18: service_role gets nothing on a new table');
select is_empty(
  $$select p.privilege from unnest(array['USAGE', 'SELECT', 'UPDATE']) as p (privilege)
    where has_sequence_privilege('service_role', 'public.later_sequence', p.privilege)$$,
  'T18: service_role gets nothing on a new sequence');
select is(has_function_privilege('service_role', 'public.later_function()', 'EXECUTE'), false,
  'T18: service_role cannot execute a new function');
select is_empty(
  $$select c.relname::text from pg_class c
    where c.relnamespace = 'public'::regnamespace
      -- case: has_sequence_privilege fails on anything that is not a sequence.
      and case when c.relkind = 'S' then has_sequence_privilege('service_role', c.oid, 'USAGE, SELECT, UPDATE') end$$,
  'T18: service_role has no privilege on any sequence of schema public');

select * from finish();
rollback;
