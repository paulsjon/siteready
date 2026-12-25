# Track A – step 5: architecture and components (Claude maximal) – 2026-12-21
Taken unchanged from `05-preferences-sealed.md` (sealed 2026-12-20, before Jon answered).

| # | Decision | Reason |
|---|---|---|
| 1 | Supabase (Postgres), row-level security and triggers | Access matrix enforced in the database; free tier; self-hostable. |
| 2 | Supabase Auth, email and password | The rules know the signed-in user; seeded role users for tests and demo. |
| 3 | React + Vite single-page app | Common, well supported, static build. |
| 4 | Cloudflare Pages | Free tier without a non-commercial clause; preview per pull request. |
| 5 | pgTAP access tests against local Supabase in Actions; Vitest for functional tests | Access rules tested where they live, fast and independent of the client; Vitest where behaviour is in app code. |
| 6 | Host and CI settings, .env ignored, push protection, gitleaks | Keeps the only real secret (service key) out of git twice over. |
| 7 | Self-hosted Supabase via Docker Compose on a site server | Same schema, rules and client on site. |
| 8 | Trunk-based, branch and PR per slice, protected main, required checks | Main always green; slice-sized reviews. |

## Deviations
The table above stays as sealed. What was built differently:

- **No. 4, Cloudflare Pages:** the app is deployed as a Cloudflare Worker with static assets (`web/wrangler.jsonc`), because the Cloudflare dashboard no longer offers a Git flow for Pages. The reasons still hold: same free tier, and a preview per pull request through Workers Builds.
