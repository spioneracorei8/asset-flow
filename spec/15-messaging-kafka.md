# 15 — Messaging with Apache Kafka (message broker and work queues)

> **สรุป (TH):** v2 ใช้ Apache Kafka เป็น message broker ภายในระบบ เพราะธุรกรรมถี่มาก (ลงบัญชีทุกเอกสาร, แจ้งเตือน, audit, งานรอบเดือนหลายแสนรายการ)
> ทุก service เขียน event ลงตาราง `outbox` ใน transaction เดียวกับข้อมูลธุรกิจ แล้วตัวส่ง (relay) ส่งเข้า Kafka — ข้อมูลไม่หาย ไม่ซ้ำ
> ฝั่งรับใช้ตาราง `inbox` กันประมวลผลซ้ำ งานหนัก (สร้างใบแจ้งหนี้ทั้งเดือน, รายงานใหญ่) กระจายเป็นคิวให้หลายเครื่องช่วยกันทำ
> gRPC ยังใช้สำหรับการอ่านข้อมูลและการตรวจสอบที่ผู้ใช้ต้องรอผลทันที (เช่น `PostingService/Prepare`)
> Kafka นี้อยู่ **ภายใน** Asset Flow เท่านั้น — การส่งข้อมูลออกระบบอื่นแบบเดิม (Smart World, SSM, asset-management) ยังตัดทิ้งทั้งหมด

This document is normative (RFC 2119 words). It replaces the "outbox + gRPC change feed, no broker" design of earlier drafts (ADR 4 in `spec/01 §12`).

---

## 1. What travels over Kafka and what stays on gRPC

| Interaction | Transport | Why |
|---|---|---|
| Reads (lists, details, lookups) and validations whose answer the user waits for (`PostingService/Prepare`, `PrepareReversal`, `Preview`, `PeriodService/ValidatePostingDate`, `CardRecurringService/CheckBySource`, `FileService/GetFile`, `master` `Get*`/`GetPostingContext`) | **gRPC** (sync) | result needed before the business transaction commits |
| A change in service A that must cause a change in service B (confirm a posting, mark installments billed, mark auto-PO invoiced, create/cancel card recurring, attach files, create notifications) | **Kafka** via outbox (async, at-least-once, idempotent) | decouples availability; no lost updates; absorbs bursts |
| Reference data copies (`ref_*` tables) | **Kafka compacted topics** | new consumers bootstrap from the topic; no polling |
| Fan-out of heavy batch work (monthly jobs per project, bulk invoice create/cancel/print, report runs) | **Kafka work topics** (competing consumers) | parallel processing across replicas |
| Live push (notification bell, authorization cache eviction) | **Kafka broadcast** (each replica reads without a consumer group) | every replica must see the message |
| Browser ↔ `web` | HTTPS + SSE | unchanged (`spec/01 §4.2`) |

Rule: a service MUST NOT call another service's mutating RPC synchronously inside a user request, except the ledger posting protocol (`Prepare`/`PrepareReversal`/best-effort `Cancel`) and `identity` → Keycloak Admin API. Everything else that mutates another service goes through §4.

---

## 2. Components and versions (pin exact versions in P00 `docs/VERSIONS.md`; baseline checked 2026-12-03)

| Component | Baseline | Rule |
|---|---|---|
| Apache Kafka | **4.4.x** (KRaft only; ZooKeeper no longer exists in 4.x) | official image `apache/kafka:4.4.x` (JVM image; the `kafka-native` GraalVM image is not for production); upgrade within the three supported release lines |
| Go client | `github.com/twmb/franz-go` (`pkg/kgo`, `pkg/kadm`, `pkg/kfake` for tests) **≥ v1.22**, pinned | pure Go; idempotent producer, consumer groups, admin API. Legacy services used `segmentio/kafka-go` only for external sync (cut); v2 standardises on franz-go (deviation logged in `checklists/conflicts-and-decisions.md` B-15) |
| Serialization | Protobuf (buf-managed, same repo as gRPC protos) | no schema registry; compatibility enforced by `buf breaking` |
| Kafka share groups ("Queues for Kafka", KIP-932, production-ready since 4.2) | **not used by default** | allowed later only for work topics where order is irrelevant, after a load test and an ADR |
| Operator UI | optional Kafbat UI (Apache-2.0), read-only, behind Keycloak, admin VPN only | never exposed to end users |

---

## 3. Cluster topology and broker configuration

### 3.1 Environments
| Env | Topology | Listener security | Replication |
|---|---|---|---|
| dev (compose) | 1 combined node (`process.roles=broker,controller`) | PLAINTEXT on the private compose network only | RF 1 |
| UAT | 3 combined nodes | mTLS on every listener (§9) | RF 3, `min.insync.replicas=2` |
| production | 3 dedicated controllers + 3 brokers (SSD, 4 vCPU, 16 GB RAM each; sized for ≥ 5,000 msg/s sustained) | mTLS on every listener (§9) | RF 3, `min.insync.replicas=2`, `broker.rack` set when nodes span zones |

### 3.2 Broker settings (all environments unless noted)
```properties
auto.create.topics.enable=false          # topics exist only through provisioning as code (§3.3)
unclean.leader.election.enable=false
default.replication.factor=3             # dev: 1
min.insync.replicas=2                    # dev: 1
offsets.topic.replication.factor=3       # dev: 1
transaction.state.log.replication.factor=3   # dev: 1
transaction.state.log.min.isr=2          # dev: 1
share.coordinator.state.topic.replication.factor=3   # dev: 1 (only used if share groups are enabled later)
share.coordinator.state.topic.min.isr=2  # dev: 1
message.max.bytes=1048576
log.retention.hours=168                  # default; every topic overrides it explicitly (§6)
group.initial.rebalance.delay.ms=3000    # dev: 0
```
Dev compose service (validated, `checklists/validation-log.md`):
```yaml
kafka:
  image: apache/kafka:4.4.0            # pin the exact patch in P00
  environment:
    KAFKA_NODE_ID: 1
    KAFKA_PROCESS_ROLES: broker,controller
    KAFKA_LISTENERS: PLAINTEXT://:9092,CONTROLLER://:9093
    KAFKA_ADVERTISED_LISTENERS: PLAINTEXT://kafka:9092
    KAFKA_CONTROLLER_LISTENER_NAMES: CONTROLLER
    KAFKA_LISTENER_SECURITY_PROTOCOL_MAP: CONTROLLER:PLAINTEXT,PLAINTEXT:PLAINTEXT
    KAFKA_CONTROLLER_QUORUM_VOTERS: 1@kafka:9093
    KAFKA_AUTO_CREATE_TOPICS_ENABLE: "false"
    KAFKA_OFFSETS_TOPIC_REPLICATION_FACTOR: 1
    KAFKA_TRANSACTION_STATE_LOG_REPLICATION_FACTOR: 1
    KAFKA_TRANSACTION_STATE_LOG_MIN_ISR: 1
    KAFKA_SHARE_COORDINATOR_STATE_TOPIC_REPLICATION_FACTOR: 1
    KAFKA_SHARE_COORDINATOR_STATE_TOPIC_MIN_ISR: 1
    KAFKA_GROUP_INITIAL_REBALANCE_DELAY_MS: 0
  volumes: ["kafka-data:/var/lib/kafka/data"]
  # no ports published to the host except in local debugging profiles
```
The secure listener configuration for UAT/production is in §9.2.

### 3.3 Topics as code
- `deploy/kafka/topics.yaml` lists every topic of §6 with partitions, `cleanup.policy`, `retention.ms`, `min.compaction.lag.ms`, producers and consumers.
- Go tool `cmd/kafka-provision` (uses `kadm`) creates missing topics, raises partition counts (never lowers), applies config drift, and creates the ACLs derived from the producer/consumer columns (§9.3). It is idempotent, runs as an init job in every environment, and prints a diff in `--dry-run` mode (CI runs the dry run against the compose cluster).
- Changing partitions of a keyed topic changes key→partition mapping: allowed only during a maintenance window with producers paused (runbook).

---

## 4. Producing: transactional outbox → relay → Kafka

### 4.1 Writing (inside the business transaction)
- Table `outbox` exists in every service schema (`spec/db/01_common.sql`): `id`, `event_id` (uuidv7), `topic`, `record_key`, `event_type`, `payload` (`EventEnvelope` protobuf bytes, ≤ 256 KiB), `created_at`, `published_at`, `attempts`, `last_error`.
- Use cases publish through the port `EventPublisher.Publish(ctx, topic, key, msg)` (`spec/02 §1`); the adapter inserts the outbox row **using the transaction carried in `ctx`**. Publishing outside a transaction is a bug (the adapter returns an error).
- **Ordering rule:** insert the outbox row *after* the statement that locks/updates the aggregate row in the same transaction. Two transactions on the same aggregate are then serialised by the row lock and their outbox ids follow commit order, so per-key order is preserved.
- After the insert, the adapter executes `SELECT pg_notify('<schema>_outbox', '')` (delivered at commit) to wake the relay.

### 4.2 Relay (one active instance per service)
- Runs inside each service process; the active instance holds `pg_try_advisory_lock(hashtext('<svc>:outbox-relay'))` on a dedicated connection; other replicas retry every 5 s (failover ≤ 5 s).
- Loop: `LISTEN <schema>_outbox` + poll every 500 ms → `SELECT id, event_id, topic, record_key, event_type, payload FROM outbox WHERE published_at IS NULL ORDER BY id LIMIT 500` → produce all records (headers §8.1) → wait for all acks → `UPDATE outbox SET published_at = now() WHERE id = ANY($1)`.
- On a produce error: increment `attempts`, store `last_error`, back off 1 s → 30 s, and **do not skip** the row (skipping would break per-key order). Alert when the oldest unpublished row is older than 60 s.
- Producer settings (franz-go): idempotent producer (default), `RequiredAcks(AllISRAcks)`, `ProducerBatchCompression(ZstdCompression())`, `ProducerLinger(5ms)`, `ProducerBatchMaxBytes(1 MiB)`, record partitioner = default sticky-key hash (murmur2, compatible with the Java client), `RecordDeliveryTimeout(2m)`.
- Throughput target per service relay: ≥ 2,000 records/s sustained (load test in P16).
- A published row is never published again by the relay; duplicates can still reach consumers (producer retry after a lost ack, relay crash between ack and update) — consumers de-duplicate (§5.2).
- Purge job `OUTBOX_PURGE` (every service, daily 03:00): delete rows with `published_at < now() - 7 days`.

### 4.3 Publishing without an outbox
Only two cases may produce directly (no outbox), because no database change accompanies them: broadcast pushes (`platform.notification-push.v1`) and work items enqueued by a scheduler step that has already committed its `job_execution_item` rows (§7.1, the scheduler re-publishes items still `QUEUED` after a crash).

---

## 5. Consuming

### 5.1 Consumer runner (`pkg/kafkax`)
- One `kgo.Client` per consumer group; group name `<svc>.<purpose>` (e.g. `ledger.posting-confirm`). `DisableAutoCommit()`; offsets committed with `CommitMarkedOffsets` every 1 s and on partition revoke (`OnPartitionsRevoked` commits what is marked).
- Records of one partition are processed **sequentially**; different partitions in parallel (one goroutine per assigned partition, `MaxConcurrentFetches` tuned per group).
- Each record: decode headers + `EventEnvelope` → if the consumer does not handle this `event_type` → mark and continue → else run the handler in **one database transaction** that also inserts `inbox(consumer_group, event_id, topic, kafka_partition, kafka_offset)`; a unique violation on `inbox` means "already applied" → roll back, mark, continue → commit → mark offset.
- Handlers call use cases (`spec/02 §1`); they never contain business rules themselves.

### 5.2 Exactly-once effect
At-least-once delivery + `inbox` row in the same transaction as the effect = each event's effect is applied exactly once. Offsets are only marked after the database commit. `INBOX_PURGE` (daily 03:30) deletes inbox rows older than 30 days (topic retention is ≤ 14 days, so older duplicates cannot arrive).

### 5.3 Errors, retries and dead letters
| Error class | How the handler reports it | Behaviour |
|---|---|---|
| Transient (database or network unavailable, deadlock, serialization failure, gRPC `Unavailable`/`DeadlineExceeded`) | ordinary `error` | retry in place with backoff 1 s, 2 s, 5 s, 15 s, 30 s, then every 60 s; the partition waits (keeps order); alert after 5 min |
| Permanent (validation/business rejection, missing referenced data that will not appear, decode failure, unknown schema version) | `kafkax.Permanent(err)` | store a `dead_letter` row (topic, partition, offset, key, headers, payload, error, consumer group) in the consumer's own schema, mark the offset, continue; alert immediately |
| Non-critical consumers (notification creation, audit index, push) | any error | 5 retries, then `dead_letter` |

- Dead letters are listed in the platform admin screen "ข้อความที่ประมวลผลไม่สำเร็จ" (aggregated from every service's `MessagingAdminService/ListDeadLetters`, permission `job-admin:view`). Actions (`job-admin:update`, reason required, audited): **Replay** (the owning service re-runs the same handler with the stored record; inbox de-duplication still applies) or **Discard**.
- A replayed record that fails again stays in `dead_letter` with `attempts + 1`.

### 5.4 Broadcast consumers
Consumers whose every replica must see every record (`identity.authz-change.v1`, `platform.notification-push.v1`) read **without a consumer group** (`kgo.ConsumeTopics` with `ConsumeResetOffset(kgo.NewOffset().AtEnd())`), keep no offsets and no inbox (the effect is in-memory and idempotent).

### 5.5 Reference data consumers (`ref_*`)
`ref_project` is created by the common DDL; every other `ref_*` table is added by the consuming service's own migration with only the snapshot columns it needs (module prompts P05–P11). Handler upserts the row only when `envelope.aggregate_version > ref_x.source_version` (stale or replayed snapshots are ignored). New consumers start from the earliest offset of the compacted topic to bootstrap. A daily `REF_DATA_RECONCILE` job in each owning service (master, ledger, identity) compares counts/hashes per entity type with what consumers report (`MessagingAdminService/GetRefStats`) and re-publishes snapshots of mismatching entities.

---

## 6. Topic catalogue (v1)
Naming: `<owner-service>.<stream>.v<major>`; lowercase, `-` inside a segment (`spec/db/01_common.sql` CHECK). Partitions are a starting point (raise via provisioning). Retention: *events/commands* 14 days, *work* 3 days, *audit* 14 days, *compacted* infinite with `min.compaction.lag.ms=3600000`, `delete.retention.ms=86400000`.

| Topic | Kind | Key | Producer(s) | Messages (`assetflow.<svc>.v1.*`) | Consumer group → effect | Part. | Failure policy | Spec |
|---|---|---|---|---|---|---|---|---|
| `master.project.v1` | compacted | project id | master | `ProjectSnapshot` | `<svc>.ref-sync` in receivable, payable, ledger, identity, platform → `ref_project` | 6 | transient/permanent | 11 |
| `master.unit.v1` | compacted | unit id | master | `UnitSnapshot` | `receivable.ref-sync` → `ref_unit` | 12 | transient/permanent | 12 |
| `master.customer.v1` | compacted | customer id | master | `CustomerSnapshot` (code, name, active — **no PII**) | `receivable.ref-sync` → `ref_customer` | 12 | transient/permanent | 12 |
| `master.vendor.v1` | compacted | vendor id | master | `VendorSnapshot` | `payable.ref-sync`, `ledger.ref-sync` → `ref_vendor` | 6 | transient/permanent | 13 |
| `master.project-coa.v1` | compacted | project COA id | master | `ProjectCoaSnapshot` | `receivable.ref-sync`, `payable.ref-sync` → `ref_project_coa` | 6 | transient/permanent | 11 |
| `master.bank-account.v1` | compacted | bank account id | master | `BankAccountSnapshot` (account no. last 4 only) | `receivable.ref-sync`, `payable.ref-sync`, `ledger.ref-sync` → `ref_bank_account` | 6 | transient/permanent | 11 |
| `ledger.coa.v1` | compacted | COA id | ledger | `CoaSnapshot` | `master.ref-sync`, `receivable.ref-sync`, `payable.ref-sync` → `ref_coa` | 6 | transient/permanent | 29 |
| `identity.user.v1` | compacted | user id | identity | `UserSnapshot` (emp code, display name, active) | every service `<svc>.ref-sync` → `ref_user` (names in lists) | 6 | transient/permanent | 04 |
| `identity.authz-change.v1` | event, 1 day | user id / role id | identity | `AuthzChanged` | broadcast in every service → evict authz cache entries (`spec/04`) | 3 | in-memory | 04 |
| `receivable.invoice.v1` | event | invoice id | receivable | `InvoicePosted`, `InvoiceCancelled`, `AutoPoInvoiceCreated`, `ContractInvoiceCreated` | `ledger.card-recurring` (posted/cancelled → `UpsertFromSource`/`CancelBySource` use cases); `payable.auto-po` (`AutoPoInvoiceCreated` → mark period invoiced); `master.contract` (`ContractInvoiceCreated` → mark installments billed) | 12 | transient/permanent | 20, 21, 31 |
| `payable.purchase-order.v1` | event | PO id | payable | `PurchaseOrderPosted`, `PurchaseOrderUpdated`, `PurchaseOrderCancelled`, `ContractPurchaseOrderCreated` | `ledger.card-recurring` (upsert / cancel the PO's card, `spec/24 §4.1`); `master.contract` | 12 | transient/permanent | 24, 31 |
| `ledger.card-recurring.v1` | event | card id | ledger | `CardRecurringDatesChanged` | `payable.card-dates` → copy the dates to the PO header (emits nothing, so no loop) | 6 | transient/permanent | 31 §7 |
| `payable.auto-po.v1` | event | auto-PO period id | payable | `AutoPoReady` | `receivable.auto-po` → create the developer invoice (`spec/21 §6`) | 6 | transient/permanent | 21, 24 |
| `ledger.posting-command.v1` | command | posting id | receivable, payable, ledger | `ConfirmPostingCommand` | `ledger.posting-confirm` → `Confirm` use case (idempotent) | 12 | transient only (never dead-lettered except decode errors; the sweeper `spec/28 §5` is the safety net) | 28 |
| `platform.notification-command.v1` | command | target user/project | every service | `NotificationRequested` (template code + params, `spec/06 §4.1`) | `platform.notifications` → store + push | 12 | non-critical | 06 |
| `platform.notification-push.v1` | broadcast, 1 day | user id | platform | `NotificationCreated` | every platform replica → `Subscribe` streams → BFF SSE | 3 | in-memory | 06 |
| `platform.file-command.v1` | command | owner id | every service with attachments | `FileAttachRequested`, `FileDetachRequested` | `platform.files` → attach/detach (idempotent) | 6 | transient/permanent | 06 |
| `<svc>.audit.v1` (one per service) | event | entity id | that service (same transaction as `audit_log`) | `AuditRecorded` | `platform.audit-index` → `platform.audit_event` | 6 | non-critical | 06 §5 |
| `<svc>.work.v1` (receivable, payable, ledger, master, report) | work, 3 days | item key (project id / operation id) | that service | `JobWorkItem`, `AsyncOperationItem`, `ReportRunRequested` (report) | `<svc>.worker` → run the item use case | 24 | transient/permanent | 08, 20, 33 |

Topics not in this table MUST NOT be created. Adding a topic = update this table + `deploy/kafka/topics.yaml` + ACLs in the same change.

---

## 7. Work queues

### 7.1 Fan-out jobs
Jobs marked *fan-out* in `spec/08` (per-project monthly/daily billing jobs, card recurring auto-recognize, auto-PO, contract PO/invoice) run like this:
1. Scheduler step (leader, advisory lock as today): create `job_execution` (RUNNING, `total_items`), insert one `job_execution_item` (QUEUED) per candidate key (usually project id) and commit.
2. Publish one `JobWorkItem{job_execution_id, job_code, item_key, params}` per item to `<svc>.work.v1` (key = item key). Items still QUEUED 10 minutes later are re-published by the scheduler (crash recovery).
3. Workers (`<svc>.worker`, every replica) mark the item RUNNING, execute the **same per-item use case as a sequential job** (one transaction per candidate inside the item, legacy per-item isolation and idempotency keys unchanged), store result/error, mark SUCCESS/ERROR/SKIPPED.
4. The worker that finishes the last open item sets the execution to SUCCESS (no item ERROR) or ERROR (≥ 1 item ERROR; the others keep their results) with the aggregated summary — atomically: `UPDATE job_execution … WHERE id = $1 AND status = 'RUNNING' AND NOT EXISTS (open items)`.
Business results are identical to a sequential run because each item is independent in the legacy jobs (per-project loops with per-candidate transactions); the order between projects is not a business rule.

### 7.2 Bulk asynchronous operations
`receivable.async_operation` (bulk invoice create > 50, cancel-all, print) publishes `AsyncOperationItem{operation_id, chunk}` to `receivable.work.v1`; workers process chunks and update `processed`/`heartbeat_at`; the resume jobs (`spec/08` 8, 8b) re-publish chunks of operations whose heartbeat is older than 5 minutes (legacy resume behaviour kept).

### 7.3 Report runs
`ReportService/RunReport` stores the operation and publishes `ReportRunRequested` to `report.work.v1`; report workers render on the read replica, store the file through `platform.FileService/PutObject`, and send `NotificationRequested` (`spec/33`).

---

## 8. Message format

### 8.1 Kafka record
| Part | Content |
|---|---|
| key | `outbox.record_key` UTF-8 (aggregate id / project id / user id as listed in §6) |
| value | `assetflow.common.v1.EventEnvelope`, protobuf binary |
| headers | `event-id` (uuid), `event-type` (proto full name), `source` (service), `traceparent` (W3C), `content-type: application/x-protobuf` |

### 8.2 Envelope and payload rules (`spec/proto/assetflow/common/v1/event.proto`)
- `EventEnvelope{event_id, event_type, source_service, aggregate_type, aggregate_id, aggregate_version, occurred_at, actor_id, project_id, request_id, traceparent, payload (google.protobuf.Any)}`.
- Event messages live in `proto/assetflow/<svc>/v1/events.proto` (owner = producing service; commands live with the **consuming** service, e.g. `ConfirmPostingCommand` in `ledger/v1`). Names: facts in past tense (`InvoicePosted`), commands end with `Command`/`Requested`, snapshots end with `Snapshot`.
- Payloads carry everything the consumer needs for the main path (ids, business keys, document numbers, dates, amounts as decimal strings, line data); consumers must not call back the producer for the main path.
- No personal data beyond names (no national ID, phone, e-mail, bank account number); bank accounts carry the last 4 digits only.
- Size ≤ 256 KiB (DB CHECK); larger data → store a file through `platform` and send its file id.
- Evolution: additive changes only (`buf breaking` FILE rules on every proto); a breaking change creates `<topic>.v2`, dual-published until all consumers moved.

---

## 9. Security

### 9.1 Principles
Kafka is internal infrastructure: no listener is reachable from outside the cluster network; every client authenticates with **mTLS** using the same internal CA as gRPC (`spec/03 §6`); authorization by ACL per service principal; deny by default.

### 9.2 Secure listener configuration (UAT/production; validated in `checklists/validation-log.md`)
```properties
listeners=CLIENT://:9094,BROKER://:9095,CONTROLLER://:9093           # controllers: CONTROLLER only
listener.security.protocol.map=CLIENT:SSL,BROKER:SSL,CONTROLLER:SSL
inter.broker.listener.name=BROKER
controller.listener.names=CONTROLLER
ssl.client.auth=required
ssl.keystore.type=PEM
ssl.keystore.location=/etc/kafka/tls/node.pem                         # PKCS#8 private key + certificate chain
ssl.truststore.type=PEM
ssl.truststore.location=/etc/kafka/tls/ca.pem
ssl.endpoint.identification.algorithm=https
ssl.enabled.protocols=TLSv1.3
ssl.principal.mapping.rules=RULE:^CN=([a-z0-9-]+),OU=assetflow$/$1/,DEFAULT
authorizer.class.name=org.apache.kafka.metadata.authorizer.StandardAuthorizer
allow.everyone.if.no.acl.found=false
super.users=User:kafka-broker;User:kafka-controller;User:kafka-admin
```
- Certificates: subject `CN=<principal>,OU=assetflow` in RFC 2253 form — with OpenSSL create it as `-subj "/OU=assetflow/CN=<principal>"` (RDN order matters: `/CN=…/OU=…` renders as `OU=assetflow,CN=…` and would not match the mapping rule); private key PKCS#8 PEM followed by the certificate chain in one file (principals: `kafka-broker`, `kafka-controller`, `kafka-admin`, and one per service: `identity`, `master`, `receivable`, `payable`, `ledger`, `platform`, `report`); SAN = DNS name of the node/service; validity ≤ 90 days, rotated automatically (cert-manager in Kubernetes); keys never baked into images.
- `kafka-admin` is used only by `cmd/kafka-provision` and break-glass operators (WebAuthn-protected vault access).
- Encryption at rest: broker data volumes on encrypted storage (LUKS / cloud KMS). Kafka is not the system of record; PostgreSQL is.

### 9.3 ACLs (generated by `cmd/kafka-provision` from §6)
| Principal | Topic ACLs | Group ACLs |
|---|---|---|
| producer of a topic | `WRITE`, `DESCRIBE` on that topic (literal) | — |
| consumer of a topic | `READ`, `DESCRIBE` on that topic (literal) | `READ` on its groups (prefixed `<svc>.`) |
| broadcast consumer | `READ`, `DESCRIBE` on that topic | none (no group) |
Everything else is denied, e.g. `receivable` cannot read `identity.user.v1` unless listed, `report` cannot write any topic except `report.work.v1`/`platform.notification-command.v1`.

---

## 10. Operations and observability
- Metrics (Prometheus, per service): `outbox_unpublished_count`, `outbox_oldest_unpublished_seconds`, `kafka_produce_errors_total`, consumer lag per group/partition (`kadm` lag computed every 30 s), `consumer_handler_duration_seconds`, `consumer_retries_total`, `dead_letter_open_count`; broker metrics via the Prometheus JMX exporter.
- Alerts: oldest unpublished outbox row > 60 s; lag > 10,000 records or growing for 10 min; any open dead letter; under-replicated partitions > 0; offline partitions > 0; controller quorum not healthy.
- Runbook (P16, `docs/RUNBOOK.md`): broker restart/upgrade (rolling), partition increase, consumer reset (`kadm` per group, only with the service stopped), **total Kafka loss**: recreate the cluster and topics, set `published_at = NULL` for outbox rows published in the last 24 h (consumers de-duplicate by `event_id`), run `REF_DATA_REPUBLISH` in master/ledger/identity to rebuild compacted topics.
- Backups: none for Kafka data (re-creatable as above); PostgreSQL backups stay authoritative (`spec/01 §10`).

---

## 11. Testing (part of every prompt's Definition of Done when it touches messaging)
| Level | Tool | Must cover |
|---|---|---|
| Unit | `kfake` (in-memory Kafka from franz-go) | handler decode/dispatch, permanent vs transient classification, inbox de-duplication, broadcast consumers |
| Integration | testcontainers `apache/kafka:4.4.x` + PostgreSQL 18 | outbox → relay → topic → consumer → effect; relay failover (kill the leader, another replica continues without loss or reordering per key); redelivery after a crash between DB commit and offset commit applies once |
| Contract | golden binary samples per event message (`testdata/events/*.bin`) | producers and consumers agree; `buf breaking` clean |
| Load (P16) | k6 + a producer harness | relay ≥ 2,000 records/s per service; monthly fan-out for 1,100 projects / 240 k units completes within the legacy job window |
| Chaos (P16) | stop one broker (RF 3) during a fan-out job | no lost or duplicated invoices; job completes |

## 12. Acceptance tests
1. A document saved while Kafka is down is committed; its `ConfirmPostingCommand` is published when Kafka returns, and the journal becomes POSTED (or the sweeper confirms it first) — never twice.
2. The same `InvoicePosted` delivered twice creates one card recurring (inbox).
3. A consumer handler returning a permanent error stores one `dead_letter` row and the partition continues; Replay from the admin screen applies it once after the cause is fixed.
4. Two events for the same invoice are applied in production order (same key → same partition).
5. ACLs: `report` producing to `receivable.invoice.v1` → `TOPIC_AUTHORIZATION_FAILED`; `payable` consuming `identity.authz-change.v1` succeeds (listed), consuming `receivable.work.v1` fails; a client without a certificate signed by the internal CA cannot connect.
6. Fan-out job over 3 projects with one failing project → execution ERROR with 2 SUCCESS items whose invoices exist, 1 ERROR item with the reason; re-running creates nothing new for the successful projects.
7. A new service replica starting with an empty `ref_project` table is fully populated from `master.project.v1` before it reports ready (`/readyz` waits for the initial catch-up).
