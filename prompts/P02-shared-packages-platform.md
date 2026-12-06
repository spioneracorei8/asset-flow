# P02 — Shared Go packages, Kafka messaging toolkit and the `platform` service

**Goal:** reusable building blocks for every service (clean-architecture helpers, Kafka outbox/relay/consumer toolkit, posting client, jobs), plus files, notifications & inbox, audit index/search, job, messaging and parameter administration.
**Depends on:** P01.
**Read first:** `prompts/_COMMON.md`, `spec/01` (§4, §7–§9), `spec/02` (all, esp. §1 clean architecture and §4 keys), `spec/03` (§4–§6), `spec/06` (all, incl. §4.1 catalogue and §5 audit), `spec/07`, `spec/08`, `spec/14 §1`, `spec/15` (all), `spec/proto/assetflow/{common,platform}/**`, `spec/proto/assetflow/*/v1/events.proto`, `spec/db/01_common.sql`, `spec/db/60_platform.sql`.
**Legacy sources:** `api/shared-apis/{file-service,notification-service}/**` (behaviour reference only: notification fields, LISTEN/NOTIFY push, file purposes).

## Scope
`pkg/*`, `cmd/kafka-provision` and `services/platform`. **Out of scope:** domain services.

## Deliverables
1. `pkg/authn` (JWT ES256, JWKS cache, audience `assetflow-api`, 30 s skew), `pkg/authz` (interceptor → `AuthzService/Check`, 30 s cache + eviction on `AuthzChanged` broadcast, SQL scope helper), `pkg/errorsx` (connect errors + ErrorInfo + `message_th` + BadRequest), `pkg/money` (decimal helpers, half-away rounding, `RoundBank` for the PO split and PO card amounts, BahtText), `pkg/thaidate` (BE format/parse, last day of month, working days from holiday table), `pkg/docno` (`spec/07` incl. block allocation, `ON CONFLICT ON CONSTRAINT doc_sequence_key_uniq`), `pkg/posting` (client side of `spec/01 §4.4`: Prepare/PrepareReversal/Cancel + `PostingOwnerService` helper; confirmation is the `ConfirmPostingCommand` outbox message), `pkg/jobs` (cron + advisory lock + `job_execution` + manual run + schedules from DB + `JobService` server + **fan-out** support: `job_execution_item`, work-item publishing, re-publish of QUEUED items after 10 min, last-item close, `spec/15 §7.1`), `pkg/params` (typed reader of the service `parameter` table with 60 s cache + `ParameterService` server), `pkg/excel` (streaming read/write, formula-injection guard, Thai headers), `pkg/pdf` (engine chosen in ADR, embedded Thai fonts), `pkg/crypto` (AES-GCM envelope + HMAC blind index + key rotation), `pkg/testkit` (testcontainers PostgreSQL 18 and `apache/kafka:4.4.x`, `kfake` helpers, connect in-memory server, fake Keycloak JWKS, **`archtest`** from P00).
2. **Messaging toolkit** (`spec/15 §4–§5`, franz-go):
   - `pkg/outbox`: `Publisher` adapter for `port.EventPublisher` (domain event → proto → `EventEnvelope` → outbox row in the transaction from `ctx`, `pg_notify`), **relay** (advisory-lock leader, LISTEN + 500 ms poll, batch 500, idempotent producer `acks=all`, zstd, 5 ms linger, headers of §8.1, never skips a failed row, metrics), `OUTBOX_PURGE` job.
   - `pkg/kafkax`: consumer-group runner (manual commits, per-partition sequential processing, `inbox` de-duplication in the handler transaction, `Permanent(err)` classification, retry/backoff policy, `dead_letter` parking), broadcast consumer (no group, from the end), `INBOX_PURGE` job, `MessagingAdminService` server (list/replay/discard dead letters, ref stats), ref-table helper (upsert only when `aggregate_version` is newer), `/readyz` gate until initial catch-up of reference topics.
   - `cmd/kafka-provision`: topics and ACLs from `deploy/kafka/topics.yaml` via `kadm` (create, raise partitions, config drift, literal ACLs per producer/consumer, `--dry-run` diff), used by compose and CI.
3. Interceptors for every service: request id, OTel (also propagated into Kafka `traceparent` headers), Prometheus, panic recovery, default deadlines, authz, audit helper (writes `audit_log` + `AuditRecorded` outbox message).
4. `services/platform`: FileService (`spec/06 §2–3`, ClamAV, magic bytes, purposes table, consumer of `platform.file-command.v1` for attach/detach, GC job `PLATFORM_FILE_GC`), NotificationService (templates seeded from `spec/06 §4.1`; consumer of `platform.notification-command.v1` resolving targets through identity, `dedup_key` handling, one row per user; broadcast of `NotificationCreated` on `platform.notification-push.v1` consumed by every replica for `Subscribe` streams; inbox with attachments; SMTP outbox disabled unless `SMTP_ENABLED=true`), AuditService (consumer `platform.audit-index` of every `<svc>.audit.v1` into `audit_event`; search; Excel ≤ 50,000 rows; job `AUDIT_INDEX_RECONCILE`), JobAdminService (aggregates every service's `JobService` and `MessagingAdminService`: jobs, executions, fan-out items, dead letters with Replay/Discard + reason) and ParameterAdminService (aggregates `ParameterService`).

## Sessions
- A: authn/authz/errorsx/money/thaidate/docno + tests. B: outbox publisher + relay + kafkax consumer runner + dead letters + kafka-provision + tests (kfake and testcontainers). C: posting client/jobs (incl. fan-out)/params + tests. D: excel/pdf/crypto + platform FileService (+ attach consumer). E: NotificationService (command consumer + push broadcast) + Audit index/search + admin aggregators.

## Constraints
Standard. Golden tests: `BahtText(1234.50)` = `หนึ่งพันสองร้อยสามสิบสี่บาทห้าสิบสตางค์`; `RoundBank` vs half-away table test. `pkg/*` packages used by use cases (`money`, `thaidate`, `errorsx`, `docno` formatting) must not import I/O libraries (they are allowed inside `entity`/`usecase`, `spec/02 §1.2`).

## Acceptance
1. `spec/06 §7` items 1–5.
2. `spec/07 §4` items 1–4 (numbering), including block allocation of 10 numbers inside a rolled-back transaction leaving no gap.
3. `spec/08 §3` items 1, 3, 4 and 5 (fan-out) using a sample job in a test service.
4. Messaging (`spec/15 §12` items 1–5 and 7 — a replica with an empty `ref_*` table is not ready until the initial catch-up from the compacted topic, tested with a sample reference topic — and §11 integration rows): 1,000 events committed by concurrent transactions (some deliberately slow) → every event delivered, per-key order kept, applied exactly once by a consumer that is killed and restarted mid-stream; relay leader killed → another replica continues without loss; a permanent handler error parks one dead letter, Replay applies it once; ACL denial reproduced against the `secure` compose profile.
5. Posting client state machine against a fake ledger: prepare-fail rolls back and cancels, commit writes `ConfirmPostingCommand` in the same transaction, confirm lost → resolved by the sweeper's `Resolve`.
6. `spec/03 §8` items 6 (EICAR / fake PDF) and 7 (formula injection).
7. A notification requested inside a rolled-back transaction is never delivered; one requested in a committed transaction reaches the SSE stream of a user connected to another platform replica.

## Definition of Done / Handoff
Standard.
