---
paths:
  - "web/**"
---
# Frontend rules
- Only the publishable key reaches the web app, never the secret key. No keys in code, logs or tests; settings come from `web/.env.local`, which stays out of git.
- Access decisions stay in the database. Hiding a link or button is convenience only; when the database refuses something, show a clear message.
- Show names, never user ids.
- Tell study staff and pharmacists that the gap count includes items they cannot see.
- Ask for confirmation before a study status change: it cannot be undone.
- Vitest covers what the app shows and does, never access rules; test names start with their acceptance check (`AC1: …`).
- A new dependency needs a reason in the PR and an exact version in `package.json`.
