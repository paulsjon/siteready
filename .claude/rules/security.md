# Security rules (always loaded)
- Only the publishable key may reach the browser; the secret key is for CI and local scripts only.
- Never print, log or commit keys; gitleaks runs before every commit and in CI – do not bypass it (`--no-verify` is forbidden).
- Prefer refusing in the database over hiding in the UI.
- Report any rule you cannot satisfy instead of weakening it.
