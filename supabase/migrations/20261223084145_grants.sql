-- Privileges for the Data API roles. RLS decides which rows; these grants decide
-- which statements may reach RLS at all.
--   anon:          nothing on app tables and views (T01 expects 42501).
--   authenticated: select everywhere; insert on studies; update of the two admin
--                  columns of profiles. Other writes are granted with their ACs.

-- anon: nothing, now and for tables, views, sequences and functions created later.
revoke all on all tables    in schema public from anon;
revoke all on all sequences in schema public from anon;
revoke all on all functions in schema public from anon;
alter default privileges for role postgres in schema public revoke all on tables    from anon;
alter default privileges for role postgres in schema public revoke all on sequences from anon;
alter default privileges for role postgres in schema public revoke all on functions from anon;

-- authenticated: start from nothing, then grant what this slice needs. Tables created
-- later get no automatic grants either: each AC grants explicitly.
revoke all on all tables in schema public from authenticated;
alter default privileges for role postgres in schema public revoke all on tables from authenticated;
grant select on all tables in schema public to authenticated;
grant insert on public.studies to authenticated;
grant update (status, is_crc_lead) on public.profiles to authenticated;
-- No deletes, ever: refused with 42501 (T13). Redundant after the revoke above,
-- kept explicit so a later broad grant cannot reintroduce delete unnoticed.
revoke delete on all tables in schema public from authenticated;

-- Schema app: helpers are called from RLS policies, so authenticated needs them.
-- Functions created later (in any schema) are not executable by public by default.
-- Global form on purpose: per-schema default privileges can only add to the global
-- defaults, and execute for public is granted globally, so
-- `alter default privileges ... in schema app revoke execute ... from public` is a no-op.
revoke all on schema app from public;
alter default privileges for role postgres revoke execute on functions from public;
grant usage on schema app to authenticated;
revoke execute on all functions in schema app from public, anon;
grant execute on function
  app.is_active(),
  app.is_crc_lead(),
  app.my_role(uuid),
  app.is_archived(uuid),
  app.can_see_internal(uuid)
to authenticated;
