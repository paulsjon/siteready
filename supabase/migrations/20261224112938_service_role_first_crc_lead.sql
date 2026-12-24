-- The secret key (role service_role) makes the first CRC lead of a new project (T18): only a
-- CRC lead can make a CRC lead, so the first one cannot come from the app.
--
-- Corrects the comment on app.guard_profile_admin in 20261223084139_profiles.sql, which says
-- that service_role passes the guard. It did not: the guard runs with the caller's rights
-- and calls app.is_crc_lead, and service_role could neither use schema app nor execute that
-- function, so every update of status or is_crc_lead failed with 42501. With these two
-- grants it passes, as intended.
--
-- service_role bypasses RLS anyway. Nothing changes for anon and authenticated.
grant usage on schema app to service_role;
grant execute on function app.is_crc_lead() to service_role;
