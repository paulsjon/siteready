---
paths:
  - "supabase/migrations/**"
  - "supabase/seed.sql"
---
# Database rules
- One concern per migration; never edit a migration that is already on `main` – add a new one.
- Every table: RLS enabled, no DELETE policy, `created_by`/`created_at` where the spec needs an audit trail.
- Helper functions in schema `app`: `security definer`, `stable`, `set search_path = ''`, fully qualified names.
- Changes to records are new rows (`supersedes_id`); triggers keep `is_current` and void sign-offs.
- Every write policy checks `not app.is_archived(study_id)`.
- After each change: `supabase db reset && supabase test db` must pass.
