---
paths:
  - "supabase/tests/**"
  - "tests/**"
---
# Testing rules
- pgTAP for access rules, one file per acceptance check (`acN_<topic>.test.sql`); Vitest only for functional behaviour in app code.
- Each assertion's description starts with its ID: `T04: sponsor CRA sees no internal checks`.
- Test as the real caller: set `request.jwt.claims` and `role authenticated`; never test as `postgres` and call it an access test.
- Every allowed cell and every refused cell of the access matrix has a test; refused writes use `throws_ok`, hidden rows use `is_empty`.
- Fixtures use the invented site and one user per role; no real names.
