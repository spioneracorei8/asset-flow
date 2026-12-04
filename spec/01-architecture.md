# 01 — System architecture (v2)

> **สรุป (TH):** Asset Flow เป็น microservices ภาษา Go (โครงสร้าง clean architecture) คุยกันด้วย gRPC (proto) สำหรับงานที่ต้องรอผล และ Apache Kafka สำหรับงาน async ที่ถี่มาก หน้าเว็บ Next.js ทำหน้าที่ BFF
> ฐานข้อมูล PostgreSQL แยก schema ต่อ service (ทุกตารางมี PK ชื่อ `id`) ไฟล์เก็บที่ MinIO ล็อกอินด้วย Keycloak ไม่มีการส่งข้อมูลออกไประบบอื่น (Kafka เป็นของ Asset Flow เองภายในระบบ)
> การลงบัญชี (GL) ใช้โปรโตคอล Prepare → Confirm เพื่อให้ "เอกสารกับบัญชีสำเร็จหรือล้มเหลวพร้อมกัน" เหมือนระบบเดิม

This document is normative. Words **MUST / MUST NOT / SHOULD / MAY** follow RFC 2119.
Every implementation prompt (`prompts/Pxx-*.md`) assumes this document has been read.

---

## 1. Goals and non-goals

### Goals
1. Same business behaviour as legacy NitiFlow (rules are in the module specs `spec/11-…` to `spec/35-…`).
2. Faster and easier to read data: clean relational model, service-owned schemas, reporting views on a read replica.
3. Keycloak authentication with hardened configuration (`spec/03`).
4. Files in MinIO (S3 API).
5. Simple, readable UI with user-selectable theme colour and elderly-friendly typography (`spec/05`).
6. Microservices that talk **proto / gRPC** for synchronous calls and **Apache Kafka** (protobuf payloads) for high-frequency asynchronous messaging (`spec/15`).
7. Phase 2 features designed and ready to build (`spec/40-…`).
8. Go services structured with **clean architecture** (`spec/02 §1`); every table has a primary key named `id` (`spec/02 §4`).

### Non-goals (cut from legacy — MUST NOT be built)
| Legacy integration | v2 replacement (inside Asset Flow) |
|---|---|
| AP SSO / AP OAuth introspection / AP employee API | Keycloak + in-app user, role and project-scope management |
| AP Login signature URL | user uploads own signature image to MinIO |
| CRM, Smart World, Site Service, Smart Core, SSM, asset-management sync over the legacy **external** Kafka / RabbitMQ topics (`invoices`, `receipts`, `bill-invoice`, `ssm-*`, `bill-payment-alert`, …) | masters maintained in Asset Flow screens and imports; resident portal in phase 2. (v2 runs its **own internal** Kafka cluster, `spec/15`; it never connects to another system's broker) |
| Site-Service auto-PO ratio feed | monthly developer/juristic ratio maintained per project in Asset Flow |
| AP Mail API | in-app notification centre and document inbox; optional own SMTP relay, **off by default** |
| BEAM payment link | removed |
| Bank host-to-host | bank text files are generated and downloaded by users only (`spec/26`) |
| **Inbound** pushes from other systems: Smart World receipts (`/sw/post-receipt`, `resend-sw`), invoice sync (`/sync/smartworld`, `/sync/customer`), CRM gateway (`/gateway/api/*`), CRM user/role publishing (`/users/publish-*`), Site Service vendor sync (`/vendors/site-service`), important-phone sync | removed; data is created inside Asset Flow (staff screens, imports, phase-2 resident portal / QR matching) |

No component may open an outbound connection to a third-party system except: the optional SMTP relay, NTP, and OS/package mirrors during build. The internal Kafka cluster is part of Asset Flow (same network, same operators).

---

## 2. Technology baseline

Pin **exact** versions at project start (P00) and record them in `docs/VERSIONS.md` of the new repo. Baseline checked on 2026-12-02:

| Component | Baseline | Rule |
|---|---|---|
| Go | 1.27.x | latest patch; `go.mod` `go 1.27`; `toolchain` line pinned |
| Next.js | 16.4.x (with React 19.3) | latest patch incl. the 2026-11-03 security release; read `node_modules/next/dist/docs/` before writing Next.js code — APIs changed since older training data (`proxy.ts` replaces `middleware.ts`, async request APIs, etc.) |
| Node.js | current LTS (24.x) | |
| PostgreSQL | 18.x latest minor | do not use 19 until GA + one minor |
| Keycloak | 26.8.x latest patch | track security advisories monthly |
| Object storage | MinIO (S3 API) | community edition is archived upstream and no longer publishes images: build the pinned release from source in our own image **or** use a maintained build (e.g. Chainguard); code talks S3 only, so the store is replaceable |
| RPC | Protobuf 3 (`edition 2023` not required), **buf** CLI (≥ 1.75) for lint/breaking/generate, **connect-go v2** server/client using the **gRPC protocol** on the wire | gRPC-compatible: any grpc-go client works |
| Message broker | **Apache Kafka 4.4.x** (KRaft), image `apache/kafka`; Go client **franz-go** (≥ v1.22); protobuf payloads in `EventEnvelope` | details, topics, security: `spec/15` |
| Web RPC client | `@connectrpc/connect` + `@bufbuild/protobuf` used **only on the Next.js server** | browser never calls services directly |
| DB access (Go) | `pgx/v5` + `sqlc` (SQL first) | no ORM |
| Migrations | `goose` (SQL files) | one migration set per service |
| Money | `shopspring/decimal` in Go, `NUMERIC(18,2)` in SQL, string in proto | never float |
| Excel | `excelize` | |
| PDF | server-side HTML→PDF with headless Chromium (`chromedp` worker image) **or** `gopdf`; choose one in P00 and keep it | Thai fonts embedded (Sarabun / TH Sarabun New, OFL) |
| Logs / traces / metrics | `log/slog` JSON, OpenTelemetry SDK, Prometheus | |
| Architecture lint | `golangci-lint` `depguard` rules (`spec/02 §1.4`) | inner layers never import outer layers |
| Container | distroless or Chainguard base, non-root, read-only root FS | |

---

## 3. Service map

```
 Browser ──HTTPS──▶ web (Next.js BFF, session cookie) ──gRPC+mTLS──▶ domain services ──▶ PostgreSQL (schema per service, outbox/inbox)
                     │  OIDC (code+PKCE)                                   │   ▲              └─ read replica ◀── report
                     ▼                                                     │   │ mTLS
                  Keycloak                                                 │   └──── Apache Kafka (KRaft) ◀── outbox relays; consumers (spec/15)
                                                                           ├──▶ MinIO (via platform)
                                                                           └──▶ platform (files, notifications, job/messaging/parameter admin, audit index)
```

| Service | Owns (schema) | Legacy origin |
|---|---|---|
| `identity` | users, roles, permissions, menus, role↔project scopes, user preferences (theme, font size), signatures, access imports, zones | authorization-service |
| `master` | projects (all tabs), units, customers, ownership & transfers, vendors (+approval), contracts AP/AR (+installments, renew, terminate), banks/branches, project bank accounts, address master, income/expense types, reference/lookup data (`spec/14 §2`), phone directory, committees, developer/juristic ratio, master imports | master-service, import-service (master parts) |
| `receivable` | invoices, CN/DN, fines & collection fees, all AR auto jobs, receipts, advance receipts, receipt cancellation, statements, validate-AR, AR imports | invoice-service, receipt-service, import-service (AR parts) |
| `payable` | PO, PA, PV, direct PO, petty cash (+WHT post), advance payment & clearing, WHT certificates, tax transfer, **cheque register & cheque items**, bank text files, auto-PO from contracts | accounts-payable-service |
| `ledger` | chart of accounts, GL config (account pairs), month-end config, accounting periods, posting engine, journal vouchers, adjust entries, open-item clearing, pending transfers, reconcile/auto-clear, card recurring, statement uploads, financial report requests, report templates | gl-service |
| `platform` | file metadata + MinIO, notifications & inbox (SSE), job registry/run log aggregation, audit-log query, parameter admin facade (each service owns its parameters, `spec/14 §1`) | file-service, notification-service, scheduler-service |
| `report` | no tables of its own except report jobs; reads `rpt_*` views of every service on the read replica; renders PDF/Excel/TXT | report-service, report-accounting-service |
| `web` | Next.js app + BFF; no database | web/backoffice |
| Phase 2 | `collection` (debt & legal), `treasury` (bank reconciliation, cash forecast, budget), `asset` (fixed assets), `procurement` (PR/RFQ before PO), `portal` (resident portal) — see `spec/40` | new |

Rules
- Tightly coupled legacy domains that update each other's rows inside one transaction are merged into one service (invoice+receipt → `receivable`; PV+cheque → `payable`). This removes distributed transactions everywhere except GL posting.
- A service MUST NOT read or write another service's schema. The only exception is `report`, which reads published `rpt_*` views (§6.3).
- Services are stateless; scale horizontally; background jobs use leader election (§9).

---

## 4. Communication

### 4.1 gRPC
- All service APIs are defined in `proto/assetflow/<service>/v1/*.proto` (see `spec/09`). `buf lint` (STANDARD rules) and `buf breaking` (FILE) run in CI.
- Wire protocol between services: **gRPC over HTTP/2 with mTLS** (internal CA; certificates rotated ≤ 90 days). Plain h2c is allowed only in local dev compose.
- Every call carries metadata: `authorization: Bearer <JWT>` (user token forwarded by the BFF, or the caller's service-account token for jobs), `x-request-id`, W3C `traceparent`, and `x-idempotency-key` on mutating calls.
- Deadlines: BFF→service 15 s default (exports 120 s, imports async); service→service 5 s; posting calls 10 s.
- Errors use gRPC status codes + `google.rpc.ErrorInfo` (`reason` = stable code such as `PERIOD_LOCKED`, `metadata.message_th` = Thai message shown to the user) + `google.rpc.BadRequest` for field errors. Mapping to HTTP-like semantics: InvalidArgument=400, Unauthenticated=401, PermissionDenied=403, NotFound=404, AlreadyExists/Aborted=409, FailedPrecondition=422, ResourceExhausted=429, Unavailable=503.
- Large downloads (PDF/Excel/TXT) are never streamed through gRPC: the producing service stores the file in MinIO via `platform` and returns a file id; the BFF returns a short-lived download URL (§7).

### 4.2 Web (BFF)
- Browser talks only to `web` over HTTPS. `web` holds the Keycloak session server-side (encrypted, `HttpOnly`, `Secure`, `SameSite=Lax` cookie containing only a session id; tokens stored server-side in Redis-compatible store **or** encrypted cookie chunks — choose Redis/Valkey in P00).
- Server Components, Server Actions and Route Handlers call services with the user's access token. No access token ever reaches browser JavaScript.
- Live notifications: browser opens `GET /api/events` (SSE) on `web`; `web` subscribes to `platform.NotificationService/Subscribe` (server-streaming gRPC).

### 4.3 Asynchronous messaging — Apache Kafka with transactional outbox (`spec/15`)
- Every cross-service change that the user does not wait for goes through Kafka: the use case writes the message to its service's `outbox` table **in the same database transaction** as the business change; a relay (one active instance per service) publishes outbox rows in order to Kafka; consumers apply each message in one database transaction together with an `inbox` row, so every message takes effect exactly once.
- Topic kinds: compacted **reference** topics (master data snapshots → consumers' `ref_*` tables), **event** topics (facts such as `InvoicePosted`), **command** topics owned by the receiving service (`ConfirmPostingCommand`, `NotificationRequested`, `FileAttachRequested`), **work** topics (fan-out of heavy jobs, bulk operations, report runs), **broadcast** topics (notification push, authorization cache eviction). Full catalogue, keys, partitions, retention and failure policies: `spec/15 §6`.
- Ordering: per record key (aggregate id) only. Delivery: at-least-once; effect: exactly-once (inbox). Permanent failures are parked in `dead_letter` and handled from the admin screen.
- Messages are protobuf (`assetflow.common.v1.EventEnvelope` + typed payload); compatibility is enforced by `buf breaking` like the gRPC APIs.

### 4.4 Ledger posting protocol (Prepare → Confirm) — keeps "document and GL succeed or fail together"
Legacy wrote the document and its journal voucher in one database transaction. v2 keeps that guarantee across services:

| Step | Who | Action |
|---|---|---|
| 1 | owner (e.g. `receivable`) | `BEGIN`; validate; allocate document number; write the document (status as final) |
| 2 | owner → `ledger` | `PostingService/Prepare` with idempotency key `<module>:<doc_id>:<version>` → ledger validates (period open, config found, Dr = Cr, limits) and stores the JV(s) with `posting_state = 'PENDING'`; returns `posting_id`, JV numbers |
| 3 | owner | store `posting_id` on the document; write `ConfirmPostingCommand{posting_id}` to the outbox (topic `ledger.posting-command.v1`); `COMMIT` |
| 4 | relay → Kafka → `ledger` consumer | publishes the command (normally < 1 s after commit); ledger confirms idempotently (already POSTED → no-op) |
| 5 | failure before commit | owner calls `Cancel(posting_id)` (best effort) |
| 6 | ledger sweeper (every 1 min) | for PENDING older than 2 min calls owner `PostingOwnerService/Resolve(posting_id, source)`; owner answers `COMMITTED` (document row with that posting id exists) → Confirm, or `ABSENT` → Cancel |

- PENDING and VOIDED journal lines are **excluded** from balances, reports, open items and period-close checks; period close is refused while PENDING postings exist in that period.
- `Prepare` errors map to the legacy Thai messages (e.g. `ไม่สามารถลงบัญชีได้ เนื่องจากไม่มีคู่บัญชี…`, `งวดบัญชีปิดแล้ว`) and abort step 1, so the user sees exactly the legacy behaviour.
- Reversal/cancel of a document uses the same protocol with `PrepareReversal`.
- A shared Go package `pkg/posting` implements steps 2–5 for callers; `ledger` implements 6. Both have contract tests (`spec/28 §7`).

### 4.5 Reads across services
- Synchronous `Get…`/`Batch…` gRPC calls for validation that must be fresh (e.g. customer active).
- Replicated `ref_*` tables (filled by Kafka consumers of the compacted reference topics, `spec/15 §5.5`) for joins in lists and screens (project name, unit house number, vendor name). They are read-only copies; staleness ≤ 5 s is acceptable for display. Snapshots on documents (customer name, house no, account code/name) remain mandatory as in legacy.

---

## 5. Identity and authorization (summary — full detail in `spec/03`, `spec/04`)
- Keycloak realm `assetflow`; OIDC Authorization Code + PKCE for `web`; client-credentials for service accounts; MFA (TOTP/WebAuthn) mandatory for privileged roles.
- Keycloak authenticates. **`identity` service authorises**: roles, permissions per menu, project scope, active role. The access token carries only `sub`, `preferred_username`, `emp_code`, `sid`, `acr`; never permissions (they change often and tokens must stay small).
- Every service enforces authorization with interceptor `authz` that calls `identity.AuthzService/Check` (cached 30 s per `sid`+role, evicted immediately when `identity.authz-change.v1` announces a change for the user or role, `spec/15 §6`) — deny by default.

---

## 6. Data

### 6.1 Database layout
- One PostgreSQL 18 cluster (primary + synchronous standby + async read replica), one database `assetflow`, **one schema per service** (`identity`, `master`, `receivable`, `payable`, `ledger`, `platform`, `report`).
- One login role per service (`svc_identity`, …) owning only its schema; `search_path` set to its schema; no `SUPERUSER`, no `CREATEROLE`. Migration role per service separate from runtime role.
- Conventions (`spec/02 §4`): every table has a single-column primary key named **`id`** — `uuid` v7 for transactional rows, `integer` for masters whose legacy ids are business-visible (project, COA, bank account, status ids; legacy values kept), `bigint` identity for technical and mapping tables; natural or composite keys become `UNIQUE` constraints; `timestamptz` everywhere, `date` for business dates, `NUMERIC(18,2)` money, `NUMERIC(9,4)` rates, soft delete `deleted_at` only where legacy had it, `row_version int` for optimistic locking.
- Full DDL: `spec/db/*.sql` (validated on PostgreSQL 18).

### 6.2 Performance rules
- Every list query MUST be index-backed (keyset pagination for > 10 k rows; offset allowed ≤ 10 k). Targets: list p95 < 300 ms, detail p95 < 200 ms, posting p95 < 800 ms, export ≤ 10 k rows < 5 s.
- Partial indexes for open items (`WHERE is_cleared = false AND deleted_at IS NULL`), status work queues, and to-do counts.
- Heavy reports run on the read replica in `REPEATABLE READ READ ONLY` transactions.

### 6.3 Reporting views
Each service publishes versioned views in a separate schema `rpt_<service>` (e.g. `rpt_ledger.journal_line_v1`). Views expose only posted, non-deleted data and stable column names. `report` has `SELECT` on `rpt_*` only. Changing a view's columns requires a new version (`_v2`) — old versions stay until `report` migrates.

### 6.4 Document numbering
Format identical to legacy: `{projectCode}-{prefix}{YY}{MM}{NNNN}` where `YY` = last two digits of the Buddhist year of the posting date, `MM` = month, `NNNN` = running number zero-padded to at least 4 digits (legacy continues with 5 digits after 9999) per *(profile, prefix, project, YY, MM)* (e.g. `20008-3269060001`). Numbers are allocated by the **owning service inside its business transaction** from its own `doc_sequence` table (`INSERT … ON CONFLICT DO UPDATE … RETURNING`) — gap-free, no network call. Profiles and prefixes: `spec/07`.

---

## 7. Files (MinIO)
- `platform.FileService` is the only component holding MinIO credentials.
- Upload: BFF requests `CreateUpload` → presigned PUT (5 min, exact `Content-Length`, `Content-Type`) → browser uploads → `CompleteUpload` → platform verifies size, SHA-256, magic bytes, allowed type per *purpose*, runs ClamAV scan, then marks `READY`. Owners validate file ids with `FileService/GetFile` before committing and attach them through the Kafka command `FileAttachRequested` written to their outbox (purpose + owner ref, `spec/06 §3`).
- Download: owner checks permission, then asks `platform.GetDownloadUrl(file_id, ttl=5 min, disposition)`; BFF redirects. Buckets are private; SSE-S3 encryption on; versioning on; object lock (governance, 10 years) for purposes marked *archive* in `spec/06 §2`.
- Object key: `<purpose>/<yyyy>/<mm>/<uuidv7>.<ext>` — never the user's file name.

## 8. Notifications
- In-app notification centre + document inbox (persisted in `platform`), live via SSE. Emails only if `SMTP_ENABLED=true` (own relay). Every legacy email becomes a notification with the same Thai subject and body text; attachments become file links.

## 9. Background jobs
- Each service runs its own scheduled jobs (robfig/cron v3, `CRON_TZ=Asia/Bangkok`), with a PostgreSQL advisory lock per job name so only one replica schedules it, a `job_execution` row per attempt (status `RUNNING|SUCCESS|ERROR|SKIPPED`, summary jsonb), per-item isolation (one bad item never stops the batch), and a manual-trigger RPC `JobService/RunJob`.
- Jobs marked *fan-out* in `spec/08` publish one work item per project to the service's Kafka work topic; all replicas process items in parallel and the last item closes the execution (`spec/15 §7.1`).
- `platform` shows all jobs of all services (registry via `JobService/ListJobs` on each service) in one admin screen. Schedules live in DB config (editable by AdminAF) with defaults from `spec/08-jobs-catalogue.md`.

## 10. Observability & operations
- slog JSON with `request_id`, `trace_id`, `user_id` (never tokens, never personal data such as national ID / phone / bank account in clear).
- OTel traces BFF→services→DB and across Kafka (W3C `traceparent` header); Prometheus metrics (`grpc_server_handled_total`, job durations, outbox unpublished age, consumer lag, dead letters, posting PENDING count) — `spec/15 §10`.
- Health: `grpc.health.v1` + HTTP `/livez`, `/readyz`.
- Backups: pgBackRest full weekly + incremental daily + WAL archive; PITR tested monthly. MinIO bucket replication to second site; restore drill quarterly.
- Deployment: Docker Compose for dev and single-node UAT; Kubernetes (Kustomize) for production. Zero-downtime: expand/contract migrations only.

## 11. Repository layout (new monorepo)
```
asset-flow/
  proto/assetflow/<svc>/v1/*.proto      buf.yaml, buf.gen.yaml   (APIs + events.proto)
  services/<svc>/                       clean architecture per service — exact layout and rules in spec/02 §1
    cmd/<svc>/main.go                   composition root
    internal/{entity,usecase,adapter,infrastructure}
    db/migrations/*.sql  db/queries/*.sql  sqlc.yaml
  pkg/{authz,posting,kafkax,outbox,docno,money,thaidate,errorsx,jobs,excel,pdf,testkit}
  cmd/kafka-provision/                  topics + ACLs as code (spec/15 §3.3)
  web/                                  Next.js app
  deploy/{compose,k8s,keycloak,kafka,minio,postgres}
  docs/{VERSIONS.md,RUNBOOK.md,ADR/}
```

## 12. Architecture decisions (ADR summary)
| # | Decision | Why |
|---|---|---|
| 1 | Merge invoice+receipt and PV+cheque into one service each | legacy updates them in one transaction; avoids sagas |
| 2 | Schema-per-service in one cluster | operational simplicity at this scale (≈1,100 projects, 240 k units) with real isolation via DB roles |
| 3 | Prepare/Confirm posting | preserves atomic document+GL behaviour across services |
| 4 | Apache Kafka (internal, KRaft, mTLS) fed by transactional outboxes; inbox de-duplication | owner requirement: transaction volume is high; decouples services, absorbs month-end bursts, parallel job processing; outbox keeps document and message atomic (`spec/15`) |
| 5 | Permissions in `identity`, not in tokens | instant revocation, small tokens |
| 6 | Report service on read replica views | fast, consistent financial reports without loading OLTP |
| 7 | Numbers allocated locally | gap-free, no cross-service call |
| 8 | Clean architecture inside every Go service (entity → usecase → adapter → infrastructure) | owner requirement; testable business rules independent of gRPC, Kafka and PostgreSQL (`spec/02 §1`) |
| 9 | Primary key column named `id` in every table | owner requirement; same convention as most legacy tables; FK columns keep `<entity>_id` names (`spec/02 §4`) |
