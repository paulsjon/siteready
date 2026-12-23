# SiteReady v1 spec and acceptance checks (step 4, final, 2026-12-20)

Builds on `brief.md` (draft 6), `access-matrix.md` (draft 4) and RACI draft 2 (21 v1 rows). All data in the repo, tests and demo is invented (fictional site, people and studies).

## Screens (4)
1. **Sign-in and site admin** – sign-up, pending state; CRC lead approves users, creates studies, assigns the study CRC.
2. **Readiness board** (per study) – what is missing, outdated or expiring within 30 days, readiness figure, critical-gap flag, study status, PI readiness sign-off; an **internal checks panel** that only site roles see (CRC, PI, site monitor, site QM, CRC lead).
3. **Records** – shared study records and IP records: list, add, new version, close-out items.
4. **Team** – members, their personal records, delegation-log entries and sign-offs.

One screen of slack under the rubric's maximum of five.

## Rules the screens rely on
- **Required:** each record type has a validity rule set by the CRC: in which study statuses it is required, whether it needs an owner sign-off, and how long it stays valid (none, or a period).
- **Missing:** required for the current status and no current version.
- **Outdated:** superseded, past its validity, or protocol training or an ethics approval linked to a protocol version that is no longer current.
- **Expiring:** valid, but its validity ends within 30 days.
- **Readiness figure:** risk-weighted, see below.
- **Study status:** only moves forward: feasibility → start-up → active → close-out → archived. A study that is not pursued may go from feasibility straight to archived. Every other change is refused; open gaps do not block a change.
- **Archived:** once a study is archived, nobody can change anything in it (T25).
- **IP return or destruction:** one required item in close-out, met by either record.
- **Open IP excursions** count as gaps until closed.

## Risk weighting (confirmed by Jon, 2026-12-20)
**Why weight at all.** An unweighted share treats a missing confidentiality agreement like a missing ethics approval. A study at 95 % could still be one record away from a critical inspection finding. ICH E6(R3) asks for proportionate, risk-based quality management around what is critical to participant safety and to reliable results; EU and FDA inspections of investigator sites repeatedly find gaps in delegation, staff training and qualification, and IP management. The weights follow those two lines.

**Tiers** (a field of each record type's validity rule; seeded as below, the CRC may change them per study)
| Tier | Weight | Record types (v1) | Rationale |
|---|---|---|---|
| Critical | 3 | Ethics approval of the current protocol version; delegation-log entries; protocol training on the current version for delegated staff; IP storage/temperature log; open excursions; IP shipment receipt and accountability log | Without them, participants are treated by unqualified or undelegated staff, under an unapproved protocol, or with IP of unknown integrity |
| Major | 2 | Protocol and amendments; CVs; GCP training; contract; IP handling instructions; source-document template; end-of-trial notification; IP return or destruction | Required evidence of qualification and conduct; a gap is serious but rarely harms a participant by itself |
| Standard | 1 | Confidentiality agreement; feasibility documentation | Administrative; matter for completeness |

**Gap states**
| State | Counts as |
|---|---|
| Missing or outdated | full weight lost |
| Present but sign-off missing or void | half the weight lost |
| Expiring within 30 days | no loss; listed as a warning |

**Formula.** Readiness = 1 − (sum of lost weight) / (sum of weights of all records required for the current status), shown as a percentage, with the unweighted count of gaps beside it.

**Critical-gap flag.** Any critical-tier gap turns the board red, whatever the percentage, so a high figure never hides one critical gap.

**Out of scope for v1.** Study-level risk indicators, trends and sponsor key risk indicators (full RBQM); weights do not change by therapeutic area or phase.

**Worked example.** 20 required records, total weight 40. Ethics approval missing (−3), one nurse's protocol training outdated (−3), one CV unsigned (−1), one GCP certificate expiring (0): readiness 33/40 = 82.5 %, 3 gaps, critical-gap flag on. Unweighted it would read 17/20 = 85 %, with no sign that two of the gaps are critical.

## Acceptance checks
| AC | Given / when | Then | Tests |
|---|---|---|---|
| AC1 Sign-up | A new user signs up | They see nothing until the CRC lead approves them and the study CRC adds them to a study; only the CRC lead can approve or create studies | T01, T02, T18 |
| AC2 Study set-up | The CRC lead creates a study and assigns its CRC | The CRC sets status and validity rules and adds members; nobody can change their own role; the CRC lead reads but cannot change studies they are not a member of | T15, T23, T24 |
| AC3 Records | The CRC records a protocol version, ethics approval and staff CVs; the pharmacist records a shipment receipt | Each shows status, version, dates and storage location; the CRC cannot change IP records, the pharmacist cannot change study records, staff cannot edit their own records; nothing can be deleted | T11, T12, T13, T19 |
| AC4 Readiness board | Protocol v3 is current; a nurse's training is on v2; a GCP certificate ends in 20 days; the ethics approval is missing | The board lists the training as outdated, GCP as expiring and ethics approval as missing; the figure drops by the weights above and the critical-gap flag is on | AC4-board, AC4-weighting (functional) |
| AC5 Sign-offs | The nurse signs off her CV; the CRC then records a new CV version | The sign-off is void; only the owner can sign their record; a delegation entry needs CRC, then member and PI; only the PI signs readiness; only the pharmacist signs IP closure | T09, T10, T14, T20, T21, T22 |
| AC6 Internal checks | The site monitor marks the protocol record checked before a CRA visit | CRC, PI, site QM and CRC lead see the check in the board's panel; study staff do not; the site monitor cannot check own records, the site QM can | T08, T16, T17 |
| AC7 CRA view | The sponsor CRA signs in on the visit morning | They see that study's study, IP and personal records, no other study, no internal checks, and cannot change anything | T03, T04, T05, T06, T07 |
| AC8 Lifecycle | The CRC moves the study from active to close-out | End-of-trial notification, IP return or destruction (one item, either record is enough) and closed excursions become required and show as gaps until recorded; the status only moves forward; once archived, every change is refused | AC8-closeout (functional), AC8-status, T25 |

## Demo flow (≤2 min)
CRC opens the board (AC4) → fixes one gap, sign-off voids and is redone (AC5) → site monitor's check (AC6) → CRA signs in, internal checks are empty (AC7, refused user) → GitHub Actions page, green.

## Open questions
None for step 4.
