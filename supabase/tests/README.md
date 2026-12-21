# Database tests (pgTAP)

Run with `supabase test db` against the **local** stack only. Rules: `.claude/rules/testing.md`.

## Layout
- `database/000_helpers.test.sql` – test-only helpers in schema `tests` and the shared fixture. Runs first (alphabetical order), is not rolled back and is idempotent, so the helpers exist for every later file.
- `database/acN_<topic>.test.sql` – one file per acceptance check; each runs in `begin … rollback`, calls `tests.seed_northbridge()` and names every assertion with its ID (`T01: …`, `AC4-board: …`).

## Why the helpers are not a migration
Only `supabase test db` executes files here, so `tests.*` never reaches a hosted project or production. `tests.user_id` and `tests.study_id` are `security definer` so they still work after the role is switched; they only exist in test databases.

## Helpers
- `tests.authenticate_as('<handle>')` – role `authenticated` + `request.jwt.claims` with the user's id.
- `tests.authenticate_as_anon()` – role `anon`.
- `tests.clear_authentication()` – back to `postgres`, for setup and preconditions only (never for an access assertion).
- `tests.user_id('<handle>')`, `tests.study_id('<code>')` – fixture lookups.

## Fixture (all invented)
Site: Northbridge Clinical Research Unit. Handles: `crc_lead`, `crc`, `pi`, `study_staff`, `pharmacist`, `site_monitor`, `site_qm`, `sponsor_cra` (study NB-101, active), `crc_b` (study NB-202, start-up, only), `pending` (no access). Emails are `<handle>@northbridge.invalid`.

## Assumptions the schema must meet
- App tables, views and enums live in `public`; the sign-up trigger on `auth.users` creates a `pending` profile.
- `anon` has no privileges on app tables and views (T01 expects `42501`).
- Refused profile changes raise `42501` even when RLS hides the row, e.g. a statement-level `before update of status, is_crc_lead` trigger; it must let `postgres` through (fixture, bootstrap of the first CRC lead).
