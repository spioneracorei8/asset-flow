# 02 — Engineering conventions

> **สรุป (TH):** กติกาเขียนโค้ดที่ทุก service ต้องทำเหมือนกัน — โครงสร้าง Go แบบ clean architecture (4 ชั้น ห้าม import ย้อนชั้น), ทุกตารางมี PK ชื่อ `id`, เงินใช้ decimal ปัดเศษแบบเดียวกับระบบเดิม,
> วันที่เก็บแบบ ค.ศ. แสดงแบบ พ.ศ., ข้อความ error ภาษาไทยตรงตัวอักษร, ทุกการแก้ข้อมูลมี audit, ทุก list มี index รองรับ

## 1. Go service structure — clean architecture (owner requirement)

### 1.1 Layout (every service; names are fixed so any AI produces the same tree)
```
services/<svc>/
  cmd/<svc>/main.go          composition root: config → infrastructure (pgxpool, franz-go clients, connect server, cron)
                             → adapters → use cases → delivery; graceful shutdown. Constructor injection by hand
                             (NewXxx(...) as in legacy main.go). No business logic, no DI framework.
  internal/
    entity/                  RING 1 — enterprise rules: entities, value objects, enums with legacy ids, status machines,
                             calculations (VAT, fines, rounding, document-number format, Thai baht text), domain events
                             (plain Go structs), domain errors with stable reason codes + exact Thai messages (messages.go)
    usecase/                 RING 2 — application rules: one interactor per use case (CreateInvoices, CancelInvoice,
                             RunFineJobItem, ApplyProjectSnapshot, ConfirmPosting …), input/output DTOs, project-scope
                             authorization decisions, transaction boundaries, which events to publish
      port/                  interfaces owned by the use cases: repositories, gateways to other services (LedgerGateway,
                             MasterGateway, FileGateway …), EventPublisher, TxManager, DocNumberAllocator, Clock,
                             IDGenerator, Authorizer
      porttest/              in-memory fakes of every port (used by use-case tests)
    adapter/                 RING 3 — interface adapters
      grpc/                  connect-go handlers: proto ↔ DTO mapping, shape validation, error → gRPC status
                             (ErrorInfo / BadRequest), allowed_actions presenter
      consumer/              Kafka handlers: EventEnvelope → use case (spec/15 §5); one file per consumed message type
      job/                   cron entry points and fan-out work-item handlers → use cases (spec/08, spec/15 §7)
      repository/postgres/   port implementations with sqlc (generated code in repository/postgres/sqlc), TxManager,
                             row ↔ entity mapping, doc_sequence allocator
      gateway/               gRPC clients of other services implementing gateway ports (posting via pkg/posting)
      publisher/             EventPublisher: maps domain events to proto messages + topics and inserts outbox rows in the
                             current transaction (pkg/outbox)
    infrastructure/          RING 4 — frameworks & drivers: config (env), database pool, Kafka clients, connect server and
                             interceptors (authn, authz, request id, logging, tracing, recovery, idempotency), cron runner,
                             outbox relay process, consumer runners, health/metrics, MinIO client (platform only)
  db/migrations/*.sql   db/queries/*.sql   sqlc.yaml   testdata/
```

### 1.2 Dependency rule (checked in CI, §1.4)
| Package | May import | Must NOT import |
|---|---|---|
| `internal/entity/...` | Go standard library, `pkg/money`, `pkg/thaidate`, `pkg/errorsx` | anything else in `internal/`, generated proto code, pgx, franz-go, connect, net/http, os/exec |
| `internal/usecase/...` (incl. `port`) | `internal/entity/...`, `pkg/{money,thaidate,errorsx,docno}` | `internal/adapter/...`, `internal/infrastructure/...`, generated proto code, pgx, franz-go, connect |
| `internal/adapter/<x>/...` | `internal/usecase/...`, `internal/entity/...`, generated proto code, pgx/sqlc, franz-go, connect, `pkg/*` | `internal/infrastructure/...`, another adapter package (e.g. `adapter/grpc` must not import `adapter/repository/postgres`) |
| `internal/infrastructure/...` | anything except `internal/usecase/porttest` | — |
| `cmd/<svc>` | everything (wiring only) | — |

Consequences: use cases never see proto types, SQL or Kafka records; the outbox publisher adapter owns the mapping "domain event → proto message → topic/key" (`spec/15 §6`); the gateway adapters own "domain request → gRPC call".

### 1.3 Transactions and events
- `port.TxManager.WithinTx(ctx, func(ctx) error) error` is implemented in `adapter/repository/postgres` (`pgx.BeginTxFunc`); the transaction travels in `ctx`; repositories and the outbox publisher use it, so the business rows and the outbox rows commit together. Nested `WithinTx` reuses the outer transaction.
- One use case = one transaction, except where a spec requires per-item isolation (jobs, bulk actions): then the use case opens one `WithinTx` per item.
- Synchronous calls inside a transaction are limited to the ledger posting protocol (`Prepare`/`PrepareReversal`, `spec/01 §4.4`) and reads/validations listed in `spec/15 §1`; everything else that affects another service is an event or command published through `port.EventPublisher` (`spec/15`).

### 1.4 Enforcement
- `pkg/testkit/archtest`: a Go test in every service (`internal/arch_test.go`) loads `./...` with `golang.org/x/tools/go/packages` and fails on any import that breaks §1.2 (the table above is encoded as allow/deny prefix lists). CI runs it with the unit tests.
- `golangci-lint` (govet, staticcheck, errcheck, gosec, revive, sqlclosecheck, bodyclose, depguard for banned libraries such as ORMs and float-money helpers). `go test -race ./...` in CI.

### 1.5 Mapping from the legacy hexagonal layout (so legacy code is easy to find)
| Legacy (`api/apis/<svc>/internal/...`) | v2 |
|---|---|
| `core/domain` | `entity` |
| `core/services` | `usecase` (business rules that are pure move down to `entity`) |
| `core/ports` | `usecase/port` |
| `adapters/handlers`, `adapters/router`, `adapters/server` | `adapter/grpc` + `infrastructure` (server, interceptors) |
| `adapters/repositories` | `adapter/repository/postgres` (sqlc) and `adapter/gateway` (the legacy Resty HTTP clients to other services) |
| `adapters/kafka` (external Smart World / asset-management topics — cut) | `adapter/consumer`, `adapter/publisher` (internal Kafka only) |
| `config`, `middleware` | `infrastructure/config`, `infrastructure/interceptor` |

### 1.6 Rules kept from earlier drafts
- Business rules live in `entity` and are pure functions with table-driven tests. Golden vectors from the specs MUST be copied into tests verbatim.
- Use-case tests use the fakes in `usecase/porttest`; adapter tests use real PostgreSQL / Kafka in testcontainers (§9).

## 2. Money and numbers
| Rule | Detail |
|---|---|
| Type | Go `decimal.Decimal`; SQL `NUMERIC(18,2)` for amounts, `NUMERIC(9,4)` for rates/percent, `NUMERIC(12,4)` for area (ตร.ม./ตร.วา) and meter units; proto `string` (`"1234.50"`) |
| Rounding | **round half away from zero to 2 dp** (`decimal.Round(2)` — matches legacy `math.Round(v*100)/100`) at the points the spec says; never round intermediate products unless the spec says so. Exceptions kept from legacy and named in their specs: PO developer/juristic split uses banker's rounding (`RoundBank(2)`, `spec/24 §3`); petty-cash VAT rounds to 3 dp then 2 dp (`spec/27 §1`) |
| Tolerance | equality of totals uses `abs(a-b) < 0.005` (legacy epsilon) only where the spec names it; balanced JV requires exact equality after rounding |
| VAT | 7 % default from parameter `VAT/RATE`; per-module inclusive/exclusive rules in module specs |
| Display | `#,##0.00`; negative shown as `-1,234.00` (red text + minus sign, never colour only) |
| Thai baht text | `pkg/money.BahtText` (e.g. `หนึ่งพันสองร้อยบาทถ้วน`) with golden tests |

## 3. Dates and time
- Timezone everywhere: `Asia/Bangkok` (set `TZ` in containers, `timezone` on DB role). Store `timestamptz`; business dates as `date`.
- API/proto: dates `YYYY-MM-DD` Gregorian (`google.type.Date` or string), timestamps RFC 3339.
- UI: Buddhist era `dd/MM/yyyy` (e.g. `02/12/2569`), date-time `dd/MM/yyyy HH:mm`. Month names Thai full (`มกราคม`) or short (`ม.ค.`) per screen spec.
- Fiscal/period year is Buddhist era integer (2500–2700) where legacy stored it that way (`period_year`).
- `pkg/thaidate` provides parse/format, last day of month, working-day helpers (holiday table in `master.holiday`).

## 4. Database conventions
- Naming: `snake_case`, singular table names in v2 (`invoice`, `invoice_line`).
- **Primary key: every table has exactly one primary-key column and it is named `id`** (owner requirement; same as most legacy tables). Types: `uuid` (`DEFAULT uuidv7()`) for business documents, their lines, mappings and history rows; `integer`/`smallint` for masters and lookups whose legacy ids are business-visible (project, COA, COA group, bank, branch, bank account, role, menu, permission, status tables, WHT type, fine master, work category, document profile — legacy values are kept on migration); `bigint GENERATED ALWAYS AS IDENTITY` for technical tables (outbox, inbox, idempotency keys, job schedule/items, parameters, document sequences, lookup values, small mapping tables).
- Former composite or natural keys are `UNIQUE` constraints (give the constraint a name when code uses `ON CONFLICT ON CONSTRAINT`, e.g. `doc_sequence_key_uniq`). The name `id` is never used for anything except the table's own key (per-type legacy lookup ids live in `lookup_value.value_id`).
- FK columns are `<entity>_id` and keep legacy-recognisable names (`project_id`, `coa_id`, `pa_id`, `pv_id`, `invoice_id`); a table referring to the same parent twice prefixes the role (`source_invoice_id`, `replaced_pv_id`). Proto entity messages expose `id`; requests reference other entities with `<entity>_id`.
- Required columns on mutable business tables: `created_at`, `created_by`, `updated_at`, `updated_by`, `row_version` (int, optimistic lock: `UPDATE … WHERE id=$1 AND row_version=$2` → 0 rows ⇒ `Aborted` "ข้อมูลถูกแก้ไขโดยผู้ใช้อื่น กรุณาโหลดใหม่").
- Soft delete only where legacy had it; queries filter with partial indexes `WHERE deleted_at IS NULL`.
- Status columns are `smallint` referencing a small lookup table (ids identical to legacy) **plus** a `CHECK` constraint; code uses typed enums.
- Every FK has an index. Every list filter/sort combination in a spec has an index or is justified in the PR.
- No triggers for business logic (only `updated_at` maintenance is allowed). No stored procedures except the reporting views.
- `audit_log` table per service: `(id uuidv7, entity, entity_id, action, actor_id, actor_role, at, before jsonb, after jsonb, reason, request_id)` written in the same transaction. Append-only (revoke UPDATE/DELETE from runtime role).

## 5. API conventions (proto)
- Package `assetflow.<svc>.v1`; services named `<Thing>Service`; methods `Get/List/Create/Update/Delete/<Verb>`.
- Lists: `page_size` (default 20, max per spec), `page_token` (keyset) **or** `page` (offset) as the screen requires; response has `total_count` when the legacy screen showed totals.
- Filters as explicit fields, never free SQL. Sort: enum of allowed columns (whitelist).
- Mutations carry `row_version` and the idempotency key header.
- Bulk actions (approve/cancel many) return per-item results `{id, ok, code, message_th}` unless the spec says all-or-nothing.

## 6. Error messages
- User-facing Thai messages in specs are **exact strings**; keep them in `internal/entity/messages.go` (one constant each) and test them.
- Stable `reason` codes (UPPER_SNAKE) for programmatic handling; reuse legacy codes where they existed (e.g. `PRIOR_PERIOD_NOT_CLOSED`, `CHEQUE_RANGE_OVERLAP`).
- Never leak SQL, stack traces or internal hosts in messages.

## 7. Validation
- Validate at the gRPC adapter (shape) and in domain (business). Frontend mirrors shape rules with Zod but the server is authoritative.
- Text inputs: trim; reject control characters; max lengths as in DDL; Thai and English allowed.
- Uploads: see `spec/06 §2` (magic bytes, size, type per purpose, AV scan).

## 8. Concurrency
- Optimistic locking with `row_version` for edits by people.
- `SELECT … FOR UPDATE` (ordered by id to avoid deadlocks) for balance-changing operations (receipt against invoices, cheque allocation, clearing open items, sequence allocation).
- Jobs: advisory lock per job (`pg_try_advisory_lock(hashtext('<svc>:<job>'))`).

## 9. Testing pyramid (required for "done")
| Level | Tool | Must cover |
|---|---|---|
| Unit | `go test`, table-driven | every formula, state transition, validation message, golden vector |
| Repository | testcontainers PostgreSQL 18 | every query incl. scope filtering and soft delete |
| Service/contract | in-process gRPC with bufconn | authz denies, idempotency, error codes, posting protocol |
| E2E | Playwright against compose stack | each module's acceptance tests listed in its spec |
| Load | k6 | list/detail/post targets in `spec/01 §6.2` with 1,100 projects / 240 k units / 260 k customers synthetic data |
| Messaging | `kfake` (unit), testcontainers `apache/kafka:4.4.x` (integration) | `spec/15 §11` for every produced/consumed message |
| Architecture | `pkg/testkit/archtest` | §1.2 dependency rule |
| Security | ZAP baseline, `govulncheck`, `npm audit`, Trivy image scan | zero high/critical |

## 10. Frontend conventions (summary — `spec/05` has the design system)
- Next.js App Router, TypeScript strict, Tailwind CSS 4, React Hook Form + Zod, TanStack Query only for client-side refresh of server data, Zustand only for UI state.
- All data access through server code (`app/**/actions.ts`, route handlers). Generated TS clients from protos live in `web/src/gen`.
- No business calculations in the browser except previews that the server recomputes.
- Accessibility WCAG 2.2 AA; keyboard operable; visible focus.

## 11. Definition of Done (every prompt)
1. Code + migrations + protos compile; `buf lint`, `buf breaking`, `golangci-lint`, `eslint`, `tsc` clean.
2. All acceptance tests of the touched spec sections pass (unit + integration + e2e where listed).
3. Permissions enforced server-side and tested for allow + deny.
4. Audit rows written for every mutation.
5. Thai messages match spec strings.
6. `docs/CHANGELOG.md` and traceability matrix row updated.
7. No TODO left for required behaviour; any deviation recorded in `docs/DEVIATIONS.md` with reason.
8. Architecture test green (§1.4); every new topic/message is in `spec/15 §6` and `deploy/kafka/topics.yaml`, with its producer/consumer tests (`spec/15 §11`).
