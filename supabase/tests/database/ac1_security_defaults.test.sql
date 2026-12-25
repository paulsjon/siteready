-- AC1 (T18): safe defaults that every later migration must keep. Row level security on every
-- table, views that run with the rights of the caller, and a fixed search_path in every
-- SECURITY DEFINER function. The last three tests plant violations and expect the same
-- queries to report them, so a check that finds nothing cannot pass unnoticed.
begin;
select plan(9);

-- The three checks. Temporary, so they are not in schema public themselves.
create temporary view tables_without_rls as
  select c.relname::text as name
  from pg_class c
  where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relrowsecurity;

-- A materialized view cannot be security_invoker, so it is always reported.
create temporary view views_without_invoker as
  select c.relname::text as name
  from pg_class c
  where c.relnamespace = 'public'::regnamespace and c.relkind in ('v', 'm')
    and not exists (
      select 1 from pg_options_to_table(c.reloptions) o
      where o.option_name = 'security_invoker' and o.option_value::boolean
    );

-- Only the empty path counts as fixed: with any schema in it, objects there could be replaced.
create temporary view definers_without_path as
  select p.oid::regprocedure::text as name
  from pg_proc p
  where p.pronamespace in ('public'::regnamespace, 'app'::regnamespace) and p.prosecdef
    and not coalesce('search_path=""' = any (p.proconfig), false);

-- There is something to check.
select isnt_empty(
  $$select 1 from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r', 'p')$$,
  'AC1/T18: precondition - schema public has tables');
select isnt_empty(
  $$select 1 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'v'$$,
  'AC1/T18: precondition - schema public has views');
select results_eq(
  $$select distinct pronamespace::regnamespace::text from pg_proc
    where pronamespace in ('public'::regnamespace, 'app'::regnamespace) and prosecdef order by 1$$,
  $$values ('app'), ('public')$$,
  'AC1/T18: precondition - schemas public and app both have SECURITY DEFINER functions');

-- The rules.
select is_empty('select name from tables_without_rls',
  'AC1/T18: every table in schema public has row level security enabled');
select is_empty('select name from views_without_invoker',
  'AC1/T18: every view in schema public is security_invoker');
select is_empty('select name from definers_without_path',
  'AC1/T18: every SECURITY DEFINER function in schemas public and app has an empty search_path');

-- Violations, removed by the rollback. Each kind also has one correct object that must not be reported.
create table public.planted_table (id integer);
alter table public.planted_table disable row level security;
create table public.planted_table_ok (id integer);
alter table public.planted_table_ok enable row level security;

create view public.planted_view as select 1 as id;
create view public.planted_view_off with (security_invoker = false) as select 1 as id;
create materialized view public.planted_matview as select 1 as id;
create view public.planted_view_ok with (security_invoker = true) as select 1 as id;

create function public.planted_no_path() returns integer
  language sql security definer as 'select 1';
create function app.planted_open_path() returns integer
  language sql security definer set search_path = public as 'select 1';
create function app.planted_ok() returns integer
  language sql security definer set search_path = '' as 'select 1';

select set_eq('select name from tables_without_rls',
  $$values ('planted_table')$$,
  'AC1/T18: a new table without row level security is reported');
select set_eq('select name from views_without_invoker',
  $$values ('planted_view'), ('planted_view_off'), ('planted_matview')$$,
  'AC1/T18: new views without security_invoker are reported');
select set_eq('select name from definers_without_path',
  $$select unnest(array['public.planted_no_path()', 'app.planted_open_path()']::regprocedure[])::text$$,
  'AC1/T18: new SECURITY DEFINER functions without an empty search_path are reported');

select * from finish();
rollback;
