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

The app offers sign-up only if `VITE_ALLOW_SIGNUP` is exactly `true` when it is built or started. To try sign-up locally, add `VITE_ALLOW_SIGNUP=true` to `web/.env.local`.

Tests: `supabase test db` for the access rules; in `web/`, `npm test` for the app; `node --test scripts/` for the demo data and keep-alive scripts.

## Demo data in a hosted project

`scripts/seed-demo.mjs` builds the same invented users, studies and records as `supabase/seed.sql`, with a new random password for each user. It needs Node 26.0.0 or newer (CI uses the version in `web/.nvmrc`) and no packages. Use a project for the demo only: the script refuses to run if any account has an address that does not end in `.invalid`, or if the demo users already exist.

### Before

- All migrations are applied to the project. Never add the seed file.
- New sign-ups are turned off in the project's Auth settings. Leaving `VITE_ALLOW_SIGNUP` unset only hides the form; the Auth API would still accept sign-ups. The script works with sign-ups turned off.
- You have created a secret key for this one run in the dashboard (API keys).

### Run

In a terminal of its own (zsh), in the project folder:

1. `export SUPABASE_URL=https://<project-ref>.supabase.co`
2. `read -rs "SUPABASE_SECRET_KEY?Secret key: " && export SUPABASE_SECRET_KEY`, then paste the key. It is not shown and does not reach the shell history.
3. `node scripts/seed-demo.mjs`, and type the host name when asked.
4. Copy the passwords to a password manager. They are shown once and stored nowhere.
5. `unset SUPABASE_SECRET_KEY`, clear the terminal (Cmd+K) and close it.
6. Delete the one-time secret key in the dashboard.

At the end the script checks the NB-601 board: 86.7 %, 4 gaps, critical-gap flag on.

**The board ages by design.** The pharmacist's GCP certificate ends 20 days after seeding. From day 21 it is a gap instead of a warning, and the board shows 84.0 % and 5 gaps. Seed shortly before the demo.

### If the run fails halfway

The script does not clean up, and a second run is refused while demo users exist. If it says that nothing was changed, fix the cause and run it again. Otherwise choose one way:

**A. Empty the project** (steps tested on the local stack, with the users deleted through the Auth admin API; the dashboard clicks are not tested)

Only for a project that holds nothing but demo data: step 1 empties all studies, records, sign-offs, checks and profiles.

1. Run this in the dashboard's SQL editor. It comes first, because a user with a profile cannot be deleted. It stops if there is an account outside `.invalid`.

   ```sql
   do $$
   begin
     if exists (select 1 from auth.users where email is null or email not like '%.invalid') then
       raise exception 'this project has other users: nothing was removed';
     end if;
     truncate public.internal_checks, public.signoffs, public.readiness_signoffs, public.records,
              public.validity_rules, public.memberships, public.studies, public.profiles;
   end;
   $$;
   ```

2. In Authentication > Users, delete all users ending in `@demo.northbridge.invalid`.
3. Run the script again. It creates new passwords; the old ones are void.

**B. Start with a new project** (not tested)

1. Delete the hosted project in the dashboard and create a new one.
2. Connect it: `supabase link --project-ref <new-project-ref>`.
3. Apply the migrations again: `supabase db push --remote`, without the seed file.
4. Turn off new sign-ups again, and build the web app with the URL and publishable key of the new project.
5. Run the script with the new URL and a new secret key.

## Security

Who may see and change what is defined in the [access matrix](docs/access-matrix.md) and enforced in the database, not in the app.

- **Row level security** is on for every table, and views run with the rights of the caller. `ac1_security_defaults.test.sql` fails if a later migration breaks this.
- **Keys:** only the publishable key reaches the browser. A secret key is needed only to create the demo data and is to be deleted right after ([steps](#demo-data-in-a-hosted-project)).
- **Least privilege for `service_role`:** the secret key bypasses row level security, so its rights are cut down to the few columns the demo data script needs.
- **Hosted demo:** self sign-up is turned off, and all data is invented.
- **Secret scanning:** gitleaks runs before every commit and in CI, and GitHub push protection is on. Turn the commit hook on once per clone: `git config core.hooksPath .githooks`.
- **Branch protection:** `main` changes only through a pull request with green `secret-scan`, `db-tests` and `web` checks. Force pushes and deletion are blocked.
- **Keep-alive:** the password of the read-only sponsor CRA is stored only as a GitHub Actions secret, see [Keep-alive](#keep-alive).

Two warnings of the Supabase security advisor are accepted:

- **Signed-in users can execute `pending_users()`, a `security definer` function:** by design. It returns rows only to the active CRC lead, who needs them to approve sign-ups.
- **Leaked-password protection is off:** it needs the Pro plan. Sign-up is off and the demo passwords are random.

## Live demo

https://siteready.paulsjon.workers.dev

- Frontend: Cloudflare Workers static assets, built from main (web/wrangler.jsonc). Database and Auth: hosted Supabase, Frankfurt.
- Invented demo data only, created with scripts/seed-demo.mjs. Self sign-up is turned off.
- Demo sign-in details are given with the submission, not in this repository.

## Keep-alive

Supabase pauses a free project after about a week without activity. Every 8 hours, `.github/workflows/keepalive.yml` runs `scripts/keepalive.mjs`: it signs in as the read-only sponsor CRA and reads one record type through the normal API. The job fails if the sign-in or the read is refused, or if no row comes back.

Set-up, once, in the project folder:

1. `gh variable set SUPABASE_URL --body https://<project-ref>.supabase.co`
2. `gh variable set SUPABASE_PUBLISHABLE_KEY --body <publishable key>`. Address and publishable key are public, the web app contains them. Never use the secret key.
3. `gh secret set KEEPALIVE_CRA_PASSWORD`, then paste the password of `sponsor-cra` when asked. The input is hidden; do not use `--body`, which puts it in the shell history.
4. Once the workflow is on `main`: `gh workflow run keepalive.yml`, then check the run in the Actions tab.

Set the secret again whenever that password changes, for example after seeding again.

- GitHub disables scheduled workflows in a public repository after 60 days without repository activity. Turn it on again with `gh workflow enable keepalive.yml`.
- Supabase does not guarantee that a few requests a day prevent a pause. If its warning email arrives, open the project in the dashboard. A paused project is restored there too.
