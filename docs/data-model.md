# SiteReady v1 data model (step 6, draft 2, 2026-12-21)

Implements `spec.md` (final) and `access-matrix.md` (draft 4) in Postgres (Supabase). Access rules are row-level security (RLS) plus triggers; the UI never decides access. Metadata only: no documents, no patient data.

## Enums
- `account_status`: pending, active
- `study_status`: feasibility, start_up, active, close_out, archived
- `study_role`: crc, pi, study_staff, pharmacist, site_monitor, site_qm, sponsor_cra
- `record_class`: shared_study, shared_ip, personal
- `signoff_kind`: owner, delegation_creator, delegation_member, delegation_approver, ip_closure

## Tables
| Table | Key columns | Notes |
|---|---|---|
| `profiles` | `id` (= auth user), `display_name`, `status`, `is_crc_lead` | Created by trigger on sign-up with status pending; without a name, `display_name` is "Unnamed user" plus the first 8 characters of the id, never the email address. Only the CRC lead changes status or `is_crc_lead`. Co-members can read every column, so a new column needs a decision first (`team_names.test.sql` checks the list). |
| `studies` | `id`, `code`, `title`, `status`, `created_by` | Created by the CRC lead only (T18). Status only moves forward, one step at a time, plus feasibility → archived; any other change is refused with 23514 after the access check (trigger `check_study_status`, AC8-status). Archived = read-only for all (T25). |
| `memberships` | `study_id`, `user_id`, `role`, `added_by` | One row per person and study. CRC lead adds the study CRC; the study CRC adds everyone else (T24). Nobody changes their own row (T15). |
| `record_types` | `code`, `name`, `tmf_ref`, `class`, `default_tier`, `default_needs_signoff`, `multi_instance` | Seeded reference list: 18 v1 record types covering the 21 RACI artifacts (CV 05.02.04–.06 is one type `cv`; protocol and amendments are one type `protocol` with versions). `multi_instance` (several current records allowed): IP shipment receipt, excursion, return, destruction. Read-only for everyone. |
| `validity_rules` | `study_id`, `record_type`, `required_in study_status[]`, `validity_days`, `tier` (1–3), `needs_signoff` | Seeded from `record_types` when a study is created; CRC edits per study. `needs_signoff` is refused for shared study types, which nobody can sign (trigger `check_needs_signoff`). |
| `records` | `id`, `study_id`, `record_type`, `owner_id` (personal only), `version_label`, `protocol_record_id` (required for protocol training and ethics approval, refused for others: the protocol version they cover, same study), `effective_on`, `expires_on`, `storage_location`, `state` (excursions only: open/closed), `supersedes_id`, `is_current`, `record_class`, `multi_instance` (both copied from `record_types` by trigger), `created_by`, `created_at` | Append-only: a change is a new row that supersedes the old one (trigger `prepare_record` flips `is_current`; same study, type and owner, current version only). Class decides who may insert: CRC for shared study and personal, pharmacist for IP (T11, T12, T19). Personal records need an owner who is a site member of the study, others have none (check constraint, trigger `check_record_owner`). `expires_on` is never before `effective_on`; the same day is allowed (check constraint `records_dates_in_order`, 23514). At most one current record per study, type and owner unless `multi_instance` (unique index `records_one_current_idx`). |
| `signoffs` | `id`, `record_id`, `signer_id`, `kind`, `signed_at`, `voided_at` | Insert only, by the person signing; signer and date are never client-supplied. The policy checks the person (owner, CRC as creator, PI as approver, pharmacist for IP closure), trigger `check_signoff` the rest (current version, kind fits the record, delegation order CRC → member → PI). One active sign-off per record, kind and signer (unique index). A new record version voids the sign-offs of the old one (trigger `void_record_signoffs`; T14, T20–T22). |
| `readiness_signoffs` | `id`, `study_id`, `signed_by`, `signed_at`, `voided_at` | PI only, open gaps allowed (T10). Voided by anything that changes the records or what is required (triggers `void_readiness`): a new record; a member added or changed if the old or new role needs personal records (not site QM or sponsor CRA); a changed validity rule; a changed study status, except to archived. Void sign-offs are kept as history. |
| `internal_checks` | `id`, `record_id`, `checked_by`, `checked_at`, `note` | Insert only: the site monitor checks any record of the study but their own, the site QM only records owned by a site monitor of the study (T16, T17). Checker and date are never client-supplied. Current version only (trigger `check_internal_check`); a record may be checked repeatedly, all checks are kept. Never readable by CRA, study staff or pharmacist, not even on their own records (T04, T08). |

## Helper functions (SQL, `security definer`, `stable`, fixed `search_path`)
- `app.my_role(study uuid) returns study_role` – caller's role in that study, or null
- `app.member_role(study uuid, member uuid) returns study_role` – that person's stored role in the study, or null; lets update checks see the role before the change
- `app.is_active()` – caller's profile is active
- `app.is_crc_lead()` – caller is the site CRC lead
- `app.is_archived(study uuid)`
- `app.can_see_internal(study uuid)` – crc, pi, site_monitor, site_qm, or CRC lead
- `app.required_owners(study uuid)` – members who need personal records: crc, pi, study_staff, pharmacist, site_monitor
- `app.study_readiness(study uuid)` – figure, gap count and critical-gap flag over all items; nothing unless the caller is an active member or the CRC lead
- `app.shares_study(member uuid)` – caller is active and a member of at least one study together with that person
- `app.is_any_study_crc()` – caller is active and CRC of at least one study
- `public.pending_users()` – id, display name, email address and sign-up date of pending users, so the CRC lead can verify who they are before approving; no rows for anyone but the active CRC lead. In `public` because the app calls it. The only place where the app reads email addresses.

## RLS outline (all tables RLS on; no DELETE policy anywhere = T13)
- Read: `app.is_active()` and (`app.my_role(study)` is not null, or `app.is_crc_lead()` for read-only oversight, T23).
- Profiles: own profile; all members of the caller's studies, whatever their account status (`app.shares_study`); all active users for a study CRC (`app.is_any_study_crc`); everyone for the CRC lead.
- Personal records: owner, crc, pi, site_monitor, site_qm, sponsor_cra read; study_staff and pharmacist only their own (T07).
- Sign-offs: whoever can read the record can read its sign-offs. Readiness sign-offs: every member of the study and the CRC lead.
- Internal checks and the panel view: `app.can_see_internal(study)` only.
- Writes: per access matrix; every write policy also requires `not app.is_archived(study)` (T25).
- `sponsor_cra`: select policies only (T05, T06).
- `service_role` (secret key) bypasses RLS, so its grants are its only limit: select on `studies.code`, `record_types.code` and `profiles.id`, update of `profiles.status` and `is_crc_lead`, execute on `app.is_crc_lead()`; nothing else in `public` and `app`, and nothing by default on new objects. That is what `scripts/seed-demo.mjs` needs (T18).

## Readiness views
- `readiness_items` (security invoker): one row per required shared type and per required personal type and owner for the study's current status, plus one row per open excursion in any status. Columns: study, record type, owner, record, tier, state, lost weight. Study staff and the pharmacist see only their own personal items.
- States, first match wins: missing, open (excursion), outdated, unsigned, expiring, ok. A record is valid through its last day; the earlier of `expires_on` and `effective_on` + `validity_days` counts, and a period without `effective_on` is outdated. A delegation entry is signed once CRC, member and PI have signed. Several current records of one type give one item with the worst state.
- IP return and destruction, if both are required, give one item: the type in the better state, `ip_return` if they are equal (so also if both are missing).
- `readiness_summary`: weighted figure, gap count, critical-gap flag (spec, risk weighting) through `app.study_readiness`, so every member and the CRC lead see the same values for a study.

## Internal-checks panel
`internal_check_panel` (security invoker): one row per current record with its latest check (checker, date, note), empty if this version was never checked. The view filters by `app.can_see_internal` itself, because study staff, pharmacist and CRA can read the records.

## Known limitations (v1)
- If the PI signs readiness at the same moment as someone saves a change that would void it, the sign-off can stay active although it did not cover that change (accepted by Jon, 2026-12-23).
- No member removal in v1: a member cannot be taken out of a study, and a CRC's role cannot be changed; a second CRC can be added (accepted by Jon, 2026-12-23).

## Tests (pgTAP, `supabase/tests/database/`)
One file per acceptance check, each test named with its T-number or AC name: `ac1_signup.test.sql`, `ac1_pending_users.test.sql`, `ac1_first_lead.test.sql` and `ac1_service_role.test.sql` (T01, T02, T18), `ac2_setup.test.sql` (T15, T23, T24), `ac3_records.test.sql` (T11, T12, T13, T19), `ac4_board.test.sql` (AC4-board, AC4-weighting), `ac5_signoffs.test.sql` (T09, T10, T14, T20, T21, T22), `ac6_checks.test.sql` (T08, T16, T17), `ac7_cra.test.sql` (T03–T07), `ac8_lifecycle.test.sql` (AC8-closeout, AC8-status, T25). In addition `team_names.test.sql` (NAMES: who reads whose name) and `ac1_security_defaults.test.sql` (AC1/T18: RLS on every table, `security_invoker` on every view, empty `search_path` in every `security definer` function, also for objects added later). Shared fixture: invented site, two studies, one user per role, set as the caller via `request.jwt.claims`.

## Decisions (2026-12-21, Claude's assumptions, Jon may revise)
1. IP excursions are a record type with `state` open/closed.
2. Protocol training and ethics approvals link to the protocol record they cover (`protocol_record_id`); they are outdated when that record is no longer current (ethics approvals: Jon, 2026-12-23).
