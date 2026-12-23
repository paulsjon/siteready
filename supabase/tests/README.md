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
- `tests.user_id('<handle>')`, `tests.study_id('<code>')`, `tests.record_id('<type>', '<version label>')` – fixture lookups.
- `tests.seed_records()` – records for NB-101; call after `tests.seed_northbridge()`, as `postgres`.
- `tests.seed_board()` – study NB-404 with its records and sign-offs; call after `tests.seed_northbridge()`, as `postgres`.

## Fixture (all invented)
Site: Northbridge Clinical Research Unit. Handles: `crc_lead`, `crc`, `pi`, `study_staff`, `pharmacist`, `site_monitor`, `site_qm`, `sponsor_cra` (study NB-101, active), `crc_b` (study NB-202, start-up, only), `pending` (no access). Emails are `<handle>@northbridge.invalid`.

Records in NB-101, by version label (`tests.seed_records()`): protocol `v1` (superseded) and `v2`, `ethics-1` (for protocol v2), `nurse-cv-1`, `nurse-gcp-1`, `nurse-training-1` (on protocol v1), `pharmacist-cv-1`, `shipment-1`. The nurse is `study_staff`.

Study NB-404 (`tests.seed_board()`, start-up) rebuilds the worked example of `docs/spec.md`: 20 required items, total weight 40, readiness 82.5 %, 3 gaps, critical flag on. Its version labels start with `b-`, personal ones are `b-<handle>-cv`, `-gcp` and `-training`. Missing: ethics approval; outdated: the nurse's training (on `b-v2`, current is `b-v3`); unsigned: the PI's CV; expiring: the pharmacist's GCP certificate.

## Assumptions the schema must meet
- App tables, views and enums live in `public`; the sign-up trigger on `auth.users` creates a `pending` profile.
- `anon` has no privileges on app tables and views (T01 expects `42501`).
- Refused profile changes raise `42501` even when RLS hides the row, e.g. a statement-level `before update of status, is_crc_lead` trigger; it must let `postgres` through (fixture, bootstrap of the first CRC lead).
