# Requirements compliance — the owner's original prompt, item by item

Second pass: 2026-12-04 (after the rename to Asset Flow and the delegated decisions).

Source: the first message of the package-building session (role prompt §1–§9 + final objective, followed by the owner's own bullet list) and the owner's additions of 2026-12-03. Each row says where the package satisfies the item and how it was checked. "Rebuild note" marks items written for maintaining the legacy code base that had to be interpreted for a rebuild; the owner's explicit rebuild instructions take precedence (`checklists/conflicts-and-decisions.md` §C 14–16).

## A. Role prompt

### §1 Codebase understanding (study before developing)
| Item | Where satisfied |
|---|---|
| Project structure, languages, frameworks, architecture, patterns | `_research/01–10*.md` (notes from reading the legacy code), `spec/02 §1.5` (legacy folder → v2 mapping), every module spec names its legacy source paths |
| Database schema, tables, relations, constraints | `spec/10`, `spec/db/*.sql` (rebuilt from legacy columns, validated on PostgreSQL 18); legacy `develop/database/` deliberately **not** read (owner instruction) → values that live only in the DB are exported in P03/P15 |
| API structure, routes, controllers, services | `_research/audit/legacy-routes.txt` (732 route lines) → `checklists/traceability.md` (113 screens + route groups, 0 unmapped) |
| Authentication / authorization, middleware, validation | `spec/03`, `spec/04` (legacy AP SSO → Keycloak; legacy role codes mapped), validation messages copied from legacy code into module specs |
| Business logic per module | `spec/11–35`, written from legacy code; the 2026-12-03 audit re-checked specs 11, 13, 21, 23, 25, 27, 29, 30, 32 sentence by sentence against code (`_research/audit/round2-log.md`) |
| Frontend components, state, API integration | `spec/05` (page patterns), labels and UI rules copied from `web/backoffice` components (e.g. vendor form, project tabs) |
| Background jobs, scheduler, queues, external services | `spec/08` (every legacy cron → v2 job or cut), `spec/15` (queues), `spec/01 §1` (every external integration listed as cut) |
| Logging, error handling, transactions | `spec/01 §10`, `spec/02 §1.3, §6, §8` |
| Existing tests and testing convention | master prompt rule 9 (port legacy `*_test.go` cases), `spec/02 §9`, golden vectors in specs |
| Reuse existing implementations; no new patterns without need | master prompt rule 10; `prompts/_COMMON.md` constraint 6 (one shared package per concern) |

### §2 Architecture & coding convention
| Rule | How the package applies it |
|---|---|
| 1 Use the project's architecture | **Rebuild note:** the owner asked for a new architecture (microservices + gRPC, Kafka, clean architecture). It is fixed once in `spec/01` + `spec/02` and every prompt must follow it (ADRs `spec/01 §12`) |
| 2 Keep layers and responsibilities | clean-architecture rings + dependency table + automated archtest (`spec/02 §1.2–§1.4`) |
| 3 Naming convention | legacy-recognisable FK names, status codes and ids kept (`spec/02 §4`), Thai messages copied |
| 4 Error handling | gRPC status + `ErrorInfo` with legacy reason codes and exact Thai text (`spec/01 §4.1`, `spec/02 §6`) |
| 5 Database access | SQL-first (legacy used raw SQL) with sqlc/pgx, no ORM (`spec/01 §2`) |
| 6 Dependency injection | constructor injection in `cmd/<svc>/main.go`, as legacy `main.go` (`spec/02 §1.1`) |
| 7 Transaction management | one use case = one transaction; per-item isolation where legacy had it; outbox in the same transaction (`spec/02 §1.3`, `spec/15 §4`) |
| 8 Shared components / utilities first | `pkg/*`, `web/src/components`; `_COMMON.md` constraint 6 |
| 9 Avoid duplication | master prompt rule 10 |
| 10 No unrelated refactoring | master prompt rule 11 (scope) |

### §3 Business logic understanding
| Item | Where satisfied |
|---|---|
| Business rules, document conditions, module relations | module specs (each lists legacy code paths; code wins over PRD) |
| Workflow, approval, statuses and transitions | status machines with legacy ids/codes in specs 20–32 (e.g. PO `spec/24 §1–2`, contract requests `spec/13 §3`, COA `spec/29 §2`) |
| Money / accounting calculations | `spec/02 §2` (decimal, legacy rounding incl. exceptions), posting engine `spec/28`, golden vectors `spec/21 §4.3` |
| Create/update/delete/cancel conditions | per module spec; cancel flows incl. reversal postings |
| Impact on linked data | Kafka events with consumers listed per topic (`spec/15 §6`), call graph (`spec/09 §4`) |
| Permissions and roles | `spec/04`; hard-coded legacy role checks converted to permission keys with the same default grants (e.g. `spec/11 §2.6`, `spec/27 §3`) |
| External systems | all cut (`spec/01 §1`); the only messaging system is Asset Flow's own Kafka |
| Do not change business logic arbitrarily | master prompt rule 2; every v2 change is listed in `checklists/conflicts-and-decisions.md` (A: PRD vs code, B: legacy issues, C: owner decisions) |

### §4 Database & data integrity
| Item | Where satisfied |
|---|---|
| Check schema / FKs before queries | DDL is the contract (`spec/db`), FK constraints included, validated (`checklists/validation-log.md`) |
| Database conventions | `spec/02 §4` (PK `id`, FK names, audit columns, `row_version`, soft delete where legacy had it) |
| Soft delete and audit fields | same; `audit_log` per service + central `audit_event` |
| Duplicates / wrong-row updates | unique constraints where legacy data cannot violate them, otherwise use-case checks with the legacy messages (e.g. vendor, contract numbers); optimistic locking |
| Transactions for multi-step work | `spec/02 §1.3`; outbox prevents half-done cross-service work |
| Concurrency and race conditions | `row_version`, `SELECT … FOR UPDATE`, advisory locks, gap-free numbering test (50 concurrent), Kafka per-key ordering |
| Old and migrated data | `spec/10 §3` (load, reconcile 100 %, parallel run), no CHECK constraints that legacy rows may break, `source` columns |
| No unnecessary schema change; migrations follow the project pattern | goose migrations per service, expand/contract only (`spec/01 §10`) |

### §5 API & integration
| Item | Where satisfied |
|---|---|
| Check existing APIs; keep request/response standards | traceability legacy endpoint → v2 RPC; proto rules `spec/09 §1` |
| Validation convention | `spec/02 §7`; legacy messages copied |
| Authentication, authorization, permission before data access | `spec/03`, `spec/04`; deny by default; project scope in SQL; Kafka handlers act with the envelope actor |
| Keep API contracts used by the frontend | **Rebuild note:** the frontend is rebuilt with the API; contracts are frozen after first merge by `buf breaking` (APIs and events) |
| External service integration | cut (`spec/01 §1`) |
| Standard error responses | `spec/01 §4.1` |

### §6 Frontend
| Item | Where satisfied |
|---|---|
| Framework/version, component structure, UI library | **Rebuild note:** owner asked for latest Next.js and a simpler UI → `spec/05` design system and page patterns (P-LIST … P-PRINT) |
| Form validation, API service pattern | React Hook Form + Zod mirroring server rules; server-only data access (BFF) (`spec/02 §10`) |
| Loading / error / empty states | `spec/05`; `_COMMON.md` constraint 9 |
| Permission-aware UI | `allowed_actions` from the server (`spec/09 §1`) |
| Consistent UX, no duplicate components | page patterns; shared components |

### §7 Development workflow (7 steps)
Master prompt "Working method for every task" reproduces steps 1–7 (requirement analysis, investigation, impact analysis, plan with file list, implementation, verification checklist, summary) and "Output expected" defines the summary content.

### §8 Important development rules
| # | Rule | Master prompt rule |
|---|---|---|
| 1 | No guessed code or business logic | 2 |
| 2 | No new function/table/column/API without checking it exists | 10 |
| 3 | No overwriting without study | working method step 2 |
| 4 | No changes outside the requirement | 11 |
| 5 | Never remove validation or permission | 7 |
| 6 | No hard-coded business rules | 10 (parameters `spec/14`); legacy hard-coded constants moved to parameters with the same defaults (conflicts B-12) |
| 7 | No data loss or distortion | 8; migration reconciliation |
| 8 | Ask when unclear on business logic | 2 (STOP item + `docs/OPEN_QUESTIONS.md`) |
| 9 | Report legacy problems before fixing outside scope | 11 |
| 10 | State limitations honestly | 9 and "Output expected" |

### §9 Response style
Master prompt "Output expected" item 4 requires four separate lists: facts found in source code, business logic verified by tests, assumptions, questions; explanations short, no basic programming lessons ("Language").

### Final objective
QA gates G1–G10 (`checklists/qa-gates.md`), security checklist, migration rehearsals ×3 and parallel run (`checklists/cutover.md`, `go-live.md`).

## B. Owner's requirements
| # | Requirement | Where satisfied | Check |
|---|---|---|---|
| 1 | Business flow identical | module specs from legacy code; deviations listed (conflicts B/C/D) | 2026-12-03 sentence-by-sentence audit; 2026-12-04 automated check of every quoted Thai/English message and error code in all specs against the legacy code (676 + 27 strings) with each miss resolved; e2e/UAT in P16 |
| 2 | Relationship redesign for speed/readability | `spec/10 §2` (schema per service, `ref_*` via Kafka, `rpt_*` views on replica, indexes) | DDL validated |
| 3 | Keycloak instead of AP auth, very strong security | `spec/03`, realm export | realm imported and tested (validation log) |
| 4 | Prompts "100 % ready" | complete prompt set + QA gates | **Honest limit:** no prompt set can guarantee 100 %; readiness comes from the gates, UAT, 3 migration rehearsals and parallel run (`README.md`) |
| 5 | Files in MinIO | `spec/06`, `spec/01 §7` | MinIO upstream images archived → build from source or maintained build (`spec/01 §2`) |
| 6 | User-selectable theme colour | `spec/05`, `identity.user_preference` | contrast guard in spec |
| 7 | Simpler UX/UI | `spec/05` page patterns | usability test with users 55+ (P16) |
| 8 | Text readable for elderly users | `spec/05` (18 px base, 3 scales, WCAG 2.2 AA) | axe gate G6 |
| 9 | PostgreSQL | PostgreSQL 18 | DDL executed |
| 10 | Next.js latest | Next.js 16.4.x pinned in P00 (re-check latest then) | `spec/01 §2` |
| 11 | Go latest | Go 1.27.x | protos compiled with go1.27.4 |
| 12 | Cut flows that send data to other systems | `spec/01 §1` (outbound **and** inbound), `spec/08` cut jobs | traceability rows marked cut |
| 13 | Phase 2 designed | `spec/40` + `prompts/P2x-phase2-template.md` | — |
| 14 | Microservices with proto/gRPC | `spec/09`, `spec/proto` | buf lint/build + Go compile |
| 15 | Prompts only, covering everything | package contains specs/prompts/checklists and validated DDL/proto/realm snippets only — no application code | 113 screens / 732 routes mapped |
| 16 | Any AI model can follow | master prompt + `_COMMON.md` + session sizing, normative English specs with Thai summaries | — |
| 17 | No rush; collect every detail | two full audits (2026-12-02/03) with findings logs | `_research/audit/findings.md`, `round2-log.md` |
| 18 (2026-12-03) | Apache Kafka as message broker / queue (high transaction volume) | `spec/15`; outbox → Kafka → inbox; fan-out work topics; mTLS + ACL | Kafka 4.4.0 dev and secure configs executed (validation log) |
| 19 (2026-12-03) | Primary key in the form `id` | `spec/02 §4`; every table | catalogue query: 0 tables without a single-column `id` PK |
| 20 (2026-12-03) | Go back end in clean architecture | `spec/02 §1`; archtest; P00/P02 deliverables | enforced by CI test (P00 acceptance 1) |
| 21 (2026-12-04) | Rename the system to Asset Flow | product name Asset Flow; technical id `assetflow` (proto packages, Go module, realm, database, cert OU), prefix `af`, repo `asset-flow/`; legacy references keep NitiFlow (decision C-19) | after the rename: DDL 53 checks, protos generate + Go build, realm import + token (`aud=assetflow-api`), Kafka mTLS with `OU=assetflow` — all re-run |
| 22 (2026-12-04) | Decide open points yourself so they follow the system's flow | all pending owner decisions closed (`checklists/conflicts-and-decisions.md` §D, D-1…D-10) | specs updated accordingly |
