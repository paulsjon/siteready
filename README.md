# SiteReady

Inspection-readiness tracker for an academic clinical trial site (capstone project). All data is invented.

## Design docs

- [Brief](docs/brief.md)
- [Spec and acceptance checks](docs/spec.md)
- [Access matrix](docs/access-matrix.md)
- [Architecture](docs/architecture.md)

## Run it locally

Needs Docker, the Supabase CLI and the Node version in `web/.nvmrc`.

1. `supabase start`, then `supabase db reset` to load the demo users and studies.
2. Copy `web/.env.example` to `web/.env.local` and fill in the API URL and the publishable key from `supabase status`. Never the secret key.
3. In `web/`: `npm ci`, then `npm run dev`, and open http://127.0.0.1:3000.

Demo users, all with the password `northbridge-local-demo`: `crc-lead`, `crc`, `pi`, `nurse`, `pharmacist`, `site-monitor`, `site-qm`, `sponsor-cra`, `crc-b` and `pending`, each followed by `@demo.northbridge.invalid`.

The password is public and only for the database on your computer. `supabase/seed.sql` must never be loaded into a hosted project.

Tests: `supabase test db` for the access rules; in `web/`, `npm test` for the app.
