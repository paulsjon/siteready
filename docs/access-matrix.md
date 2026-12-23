# SiteReady v1 access matrix (step 3, draft 4, 2026-12-20)

Derived from `brief.md` (draft 5) and RACI draft 2 (21 v1 rows). Every allowed cell and every refused cell becomes an access-rule test; the rules are enforced in the database, not by hiding things in the UI.

## Principles
1. **Membership first.** Every right is per study. A user who is not a member of a study sees nothing of it, whatever their role elsewhere.
2. **Three record classes.** *Shared* study records (whole study team + CRA read), *personal* records (owner + CRC, PI, site monitor, site QM, CRA read), *internal checks* (CRC, PI, site monitor, site QM only; never the CRA, never other staff).
3. **No deletes.** Records are superseded by a new version, never deleted. Sign-offs and internal checks are append-only.
4. **Sign-offs are personal.** Only the owner signs off their own record; only the PI signs off study readiness. Any later change to a signed record voids its sign-off (database rule).
5. **The CRA is read-only** and external: reads all study records and personal records of that study, never internal checks, changes nothing.
6. **Nobody checks their own records.** The site monitor's own records are checked by the site QM (separation of duties, enforced in the database).

## Roles
Account level: **pending** (signed up, no access), **active**, **CRC lead** (site level: approves sign-ups, creates studies, assigns each study's CRC).
Study level (one membership per person and study): **CRC** (study-level; sets up the study, enters team members and their personal records, maintains the delegation log), **PI**, **study staff** (nurse and others), **pharmacist** (IP end to end, set-up to sign-off at closure), **site monitor** (internal QA; also a team member with own records), **site QM** (checks the site monitor's own records), **sponsor CRA** (external).

## Record types in v1
| Class | Record types (TMF RM artifact) |
|---|---|
| Shared study records | Confidentiality agreement (05.01.02), feasibility documentation (05.01.03), protocol and amendments with versions (02.01.02/.04), ethics approval (04.01.02), contract (05.02.12), blank source-document template, end-of-trial notification (04.03.03) |
| Shared IP records (shipment/log level) | Handling instructions (06.01.02), shipment receipt (06.01.04), accountability log as document (06.01.05), return to sponsor (06.01.10), destruction certificate (06.01.11), storage/temperature log (06.04.01), excursion open/closed (06.04.02) |
| Personal records | CV (05.02.04-.06), GCP/qualification (05.02.07), protocol training per protocol version (05.03.03), delegation-log entry (05.02.18) |
| Sign-offs | Owner sign-off of a personal record; PI sign-off of study readiness |
| Internal checks | Site monitor's check of a record before a CRA visit |
| Study setup | Study (with status: feasibility, start-up, active, close-out, archived), memberships, validity rules per record type |

## Matrix (members of the study only)
R = read, C = create, U = update (new version), S = sign off, K = record an internal check, – = refused

| Record class | CRC | PI | Study staff | Pharmacist | Site monitor | Site QM | Sponsor CRA |
|---|---|---|---|---|---|---|---|
| Shared study records | R C U | R | R | R | R | R | R |
| Shared IP records | R | R | R | R C U S (closure) | R | R | R |
| Own personal records | R C U S | R S | R S | R S | R S | R S | – (has none) |
| Others' personal records | R C U | R | – | – | R | R | R |
| Delegation-log entry | R C U S (creator) | R S (approver) | R S (acknowledges own entry) | R S (acknowledges own entry) | R S (acknowledges own entry) | R S (acknowledges own entry) | R |
| PI readiness sign-off | R | R S | R | R | R | R | R |
| Internal checks | R | R | – | – | R K (not on own records) | R K (site monitor's records) | – |
| Study status, memberships | R C U | R | R (own) | R (own) | R (own) | R (own) | R (own) |
| Validity rules | R C U | R | R | R | R | R | R |
| Anything, any class, any role | no delete | no delete | no delete | no delete | no delete | no delete | no delete |

CRC lead (site level, not a study role): approves pending users, creates studies, assigns the study CRC, and reads every study at the site, internal checks included (oversight, read-only). Changes study data only where also a member.

A delegation-log entry is complete only with all three signatures: CRC (creator), the member (acknowledges own entry), PI (approver).

Non-members, pending users and anonymous visitors: – everywhere (they may read only their own profile).

## Access-rule tests this produces (candidates, named by AC later)
| # | Test | Expect |
|---|---|---|
| T01 | Anonymous visitor reads any table | no rows |
| T02 | Pending user reads study records | no rows |
| T03 | Member of study A reads study B | no rows |
| T04 | Sponsor CRA reads internal checks of own study | no rows (refused user in the demo) |
| T05 | Sponsor CRA reads shared and personal records of own study | all rows |
| T06 | Sponsor CRA updates any record | refused |
| T07 | Study staff reads another member's CV or training | no rows |
| T08 | Study staff reads internal checks | no rows |
| T09 | Study staff signs off someone else's record | refused |
| T10 | Non-PI signs off study readiness | refused |
| T11 | Pharmacist updates a protocol record | refused |
| T12 | CRC updates an IP record | refused (pharmacist only) |
| T13 | Anyone deletes a record, sign-off or check | refused / 0 rows |
| T14 | Update of a signed record | sign-off becomes void |
| T15 | User changes own role or membership | refused |
| T16 | Site monitor records a check; CRC and PI can read it | allowed, visible |
| T17 | Site monitor records a check on own record | refused; site QM's check allowed |
| T18 | Non-CRC-lead approves a pending user or creates a study | refused |
| T19 | Study staff creates or edits own personal record | refused (CRC enters; owner signs off) |
| T20 | PI approves a delegation entry the CRC has not signed as creator | refused |
| T21 | Non-pharmacist signs off IP records at closure | refused |
| T22 | Member acknowledges someone else's delegation entry | refused; entry stays incomplete until all three have signed |
| T23 | CRC lead reads a study they are not a member of; tries to change it | read allowed; change refused |
| T24 | Non-CRC member adds a team member to a study | refused (study CRC only) |
| T25 | Anyone changes a record, sign-off, check or membership of an archived study | refused |

## Decisions (Jon, 2026-12-20)
1. CRC lead approves sign-ups, creates studies and assigns the study CRC.
2. The study-level CRC enters team members and their personal records at study set-up; owners sign off.
3. Delegation log: CRC creates and signs as creator (responsible); PI signs off as approver (accountable).
4. Pharmacist is responsible for IP end to end, from set-up to sign-off at closure.
5. The site QM checks the site monitor's own records.

6. Each member acknowledges their own delegation-log entry; the entry is complete with CRC, member and PI signatures.
7. The CRC lead reads all studies at the site (oversight, read-only).
8. The study CRC assigns the other team members of the study.
9. An archived study is read-only for everyone (step 4). The study status only moves forward (feasibility → start-up → active → close-out → archived), so a study can be archived only from close-out, or from feasibility if it is not pursued; open gaps do not block it (2026-12-23).
10. The study CRC may create and update their own personal records (R C U S); otherwise nobody could enter them in a study with one CRC (2026-12-23).
11. Names: an active user reads the names of all members of their studies, whatever the member's account status, so signatures stay attributable (GCP, ALCOA). An active CRC of at least one study also reads the names of all active users, to add members; no other study role does. The CRC lead reads all profiles, pending users only their own (2026-12-23).

## Open questions
None for step 3.
