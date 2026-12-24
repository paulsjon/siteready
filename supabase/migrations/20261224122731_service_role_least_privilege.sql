-- The secret key (role service_role) can do exactly what scripts/seed-demo.mjs needs, on
-- the local stack and in a hosted project alike (T18).
--
-- Until now its rights came from Supabase's default privileges, which differ: everything on
-- the local stack, no select or update in the hosted project. service_role bypasses RLS, so
-- these privileges are its only limit. Everything else in the script runs as a signed-in user.
--
-- Usage on schema app and execute on app.is_crc_lead() stay as granted in
-- 20261224112938_service_role_first_crc_lead.sql. Nothing changes for anon and authenticated.

revoke all on all tables    in schema public from service_role;
revoke all on all sequences in schema public from service_role;
revoke execute on function public.pending_users() from service_role;

-- Objects created later get no automatic rights either: a migration grants explicitly.
alter default privileges for role postgres in schema public revoke all on tables    from service_role;
alter default privileges for role postgres in schema public revoke all on sequences from service_role;
alter default privileges for role postgres in schema public revoke all on functions from service_role;

-- Before the first write: the demo studies do not exist yet, all record types do.
grant select (code) on public.studies to service_role;
grant select (code) on public.record_types to service_role;
-- The first CRC lead: found by id, id returned as proof that one row changed.
grant select (id), update (status, is_crc_lead) on public.profiles to service_role;
