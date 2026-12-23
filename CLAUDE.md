# SiteReady – project memory for Claude Code

Inspection-readiness tracker for an academic clinical trial site (capstone). Metadata only; all data invented.

## Source of truth
- What to build: @docs/spec.md
- Who may see and change what: @docs/access-matrix.md
- Tables, functions, tests: @docs/data-model.md
- Components: @docs/architecture.md

## How we work
- Trunk-based: one branch and one pull request per slice; never commit to `main` (it is protected).
- Tests first: write or extend the failing test, then the code. Name every test after its acceptance check (AC1–AC8) and T-number.
- Access rules live in the database (RLS, triggers). Never enforce access only in the UI.
- Small diffs. Explain what changed and which tests prove it in the PR description.
- Write files with the edit tools, one file per edit; keep shell commands short (no heredocs or multi-hundred-line commands).

## Commands
- Start local stack: `supabase start` · stop: `supabase stop`
- Rebuild DB from migrations: `supabase db reset`
- Database tests: `supabase test db`
- New migration: `supabase migration new <name>`
- Web app (run in `web/`): `npm run dev` · tests: `npm test` · types: `npm run typecheck` · build: `npm run build`

## Never
- Invent real people, institutions or patient data; use the invented site only.
- Put keys or tokens in files; `.env*` stays out of git.
- Run anything against a hosted Supabase project unless Jon asks in the chat.
