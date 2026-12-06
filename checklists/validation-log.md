# Validation log (what was actually executed while writing this package)

Each entry: date, artefact, environment, commands, result. Anything not listed here was **not** executed and must be verified by the implementation prompts.

## 2026-12-02 — Keycloak realm `spec/keycloak/realm-nitiflow.json`
- Environment: `quay.io/keycloak/keycloak:26.8.2`, `start-dev --import-realm` (Docker 29.7.2).
- Import: `Realm 'nitiflow' imported`, `Import finished successfully`, no warnings after fix.
- Fix applied: a top-level `clientScopes` array replaced Keycloak's built-in scopes (`basic`, `profile`, …), so tokens would have lost `sub`. Mappers moved onto each client; default scopes reference built-ins.
- Runtime checks (realm `sslRequired` temporarily set to `none` for plain-HTTP localhost test only):
  - client-credentials token for `svc-master`: header `alg=ES256`; claims `aud=nitiflow-api`, `sub` present, `azp=svc-master`, lifetime 300 s.
  - user created with attribute `emp_code=E12345` (declarative user profile accepted it); password-grant token through a temporary test client: `aud=nitiflow-api`, `emp_code=E12345`, `preferred_username=e12345`, `expires_in=300`, `refresh_expires_in=1800`.
  - password `short1A` rejected by policy (HTTP 400).
  - 5 wrong passwords → 6th attempt with the **correct** password still rejected (temporary lockout active).
  - realm read-back: `browserFlow=nitiflow-browser`, brute force on, failureFactor 5, policy as specified.
- Not verified here: interactive browser login through `nitiflow-browser` (conditional OTP/WebAuthn) — covered by P02 e2e tests; `client-jwt` authentication of `nitiflow-web` (needs the BFF JWKS endpoint).

## 2026-12-02 — DDL `spec/db/*.sql`
- Environment: `postgres:18` image → PostgreSQL 18.7 (Debian 18.7-1.pgdg13+5).
- Executed in order: `00_roles_schemas.sql` (superuser), `01_common.sql`, then each service file under `SET ROLE mig_<svc>`: identity, master, receivable, payable, ledger, platform — all exit 0.
- Ownership: every table owned by its `mig_<svc>` role (identity 23, master 29, receivable 24, payable 26, ledger 32, platform 14 tables); `rpt_*` views created (ledger 2, receivable 2, payable 1).
- Behaviour checks (as runtime roles):
  - accounting period overlap in the same project → rejected by EXCLUDE constraint.
  - second financial report request for the same project/month → rejected; a REJECT (status 4) row for the same month → accepted.
  - cheque range 100040–100060 overlapping 100001–100050 on the same bank account → rejected; same range on another account → accepted.
  - second open petty cash in a project → rejected.
  - unbalanced journal (Dr 100 / Cr 99) → rejected; journal line with both Dr and Cr → rejected.
  - outbox change-feed visibility query (`tx_id < pg_snapshot_xmin(pg_current_snapshot())`) returns committed rows.
  - `svc_report` reads `rpt_ledger.journal_line_v1`: POSTED lines visible (2), PENDING lines hidden (0); `svc_report` and `svc_receivable` get `permission denied for schema ledger` on base tables.
  - 50 concurrent `doc_sequence` allocations → 50 distinct numbers 1…50, no gaps.
- Not covered by these files: descriptive columns and secondary tables listed in module specs (P04–P09 add them from the legacy data dictionaries); seed data.

## 2026-12-02 — Protobuf contracts `spec/proto/`
- Tool: `bufbuild/buf:latest` = buf 1.75.0.
- `buf lint` (STANDARD) → pass after two fixes (PrepareReversal got its own response type; Subscribe stream returns `SubscribeResponse`); `buf build` → pass; `buf format -d` → no diff.
- `buf generate` with remote plugins (protocolbuffers/go, connectrpc/go, bufbuild/es) in a scratch copy → Go + TypeScript generated.
- Generated Go compiled with `golang:1.27` (go1.27.4): `go build ./...` and `go vet ./gen/...` pass; resolved modules `connectrpc.com/connect/v2 v2.0.2`, `google.golang.org/protobuf v1.36.12`. → P00 must pin plugin versions in `buf.gen.yaml` (connect-go **v2** API).
- Only these protos exist so far: common (types, change feed, jobs), identity AuthzService, ledger PostingService/PostingOwnerService/PeriodService, platform FileService/NotificationService, receivable InvoiceService (partial). Other service APIs are written by the module prompts following `spec/09`.

## 2026-12-02 — Seed `spec/db/11_identity_seed.sql`
- PostgreSQL 18 fresh container: bootstrap + common + identity + seed (as `mig_identity`) → OK after fixing one quoting typo.
- Result: 20 roles, 12 hierarchy links, 60 menus (incl. groups and 18 report menus), 254 permission keys (139 mutating).
- Re-running the seed → no errors, counts unchanged (idempotent).

## 2026-12-03 — DDL re-validation after the completeness audit
- Changes: `parameter` table moved into every schema (`01_common.sql`); master: project `bu_id`, `ap_invoice_customer_id`, `water_rate`, brand/developer/account-system ids; unit `unit_status_id`, `ownership_transfer_date`, `water_code`; project COA `is_water`, `is_project_common`, `is_active`; customer address types 1–4; unit-customer legacy type ids, `auto_invoice_date`, `is_transfer_owner`; lookup tables (`lookup_value`, `wht_type`, `fine_master`, `work_category`). receivable: `invoice_customer`, `auto_invoice_history`, `water_meter_reading`, invoice `contract_id` + unique (contract, posting date), water line columns. payable: `auto_po_period.invoice_id`, `purchase_order_evidence`.
- PostgreSQL 18 fresh container: all files incl. seed exit 0; tables identity 23, master 34, receivable 28, payable 28, ledger 33, platform 15; `parameter` exists in all 6 schemas.
- Constraint checks: duplicate active water reading for unit/month → rejected; reading month not first-of-month → rejected; second invoice for same contract + posting date → rejected; duplicate auto-invoice round → rejected; customer address `same_as` pointing to itself → rejected; valid rows accepted.

## 2026-12-03 (round 2) — primary keys named `id`, Kafka messaging tables
- Changes: every table now has a single-column primary key named `id` (former `<table>_id` keys renamed; composite/natural keys became `UNIQUE` constraints with a surrogate `id`; `lookup_value` legacy id moved to `value_id`); common tables: Kafka `outbox` (event id, topic, record key, protobuf payload ≤ 256 KiB), `inbox`, `dead_letter`, `job_execution_item`; `feed_cursor` removed; platform `audit_event`; `row_version` on project COA and project bank account (snapshot versions).
- Script: `_research/audit/validate_ddl.sh` (re-runnable; throw-away `postgres:18` → PostgreSQL 18.7).
- Result: all files + seed exit 0, seed re-run idempotent (20 roles, 12 hierarchy links, 60 menus, 254 permissions); **no table without a single-column `id` primary key** (catalog query over all six schemas); tables identity 25, master 36, receivable 31 (incl. `auto_po_invoice_request`), payable 30, ledger 35, platform 18; 5 `rpt_*` views. (Final run after all round-2 edits, incl. PO `card_recurring_start/end` columns.)
- 53 behaviour checks pass, including: outbox topic-name CHECK and 256 KiB payload limit; inbox duplicate `(consumer_group, event_id)` rejected; dead letter cannot be closed without handler/reason; job item duplicate key rejected; invoice status FK; contract + posting-date uniqueness; water reading rules; auto-invoice round uniqueness; co-owner seq uniqueness; customer address uniqueness/self reference; lookup `(lookup_type, value_id)` uniqueness; vendor code prefix; cheque range exclusion; one open petty cash; auto-PO period uniqueness; period overlap exclusion; financial report month rule; unbalanced journal and two-sided line rejected; journal ref uniqueness; role-permission and preference uniqueness; `svc_report` sees only POSTED lines and cannot read base tables; cross-schema access denied; audit index re-delivery is idempotent; 50 concurrent `doc_sequence` allocations (`ON CONFLICT ON CONSTRAINT doc_sequence_key_uniq`) → 1…50 gap-free.

## 2026-12-03 (round 2) — Protobuf after the Kafka change
- Removed `common/v1/changefeed.proto`; added `common/v1/event.proto` (EventEnvelope, JobWorkItem, AuditRecorded), `common/v1/messaging_admin.proto` (MessagingAdminService), `events.proto` for master, identity, ledger, receivable, payable, platform, report; `NotificationService/Publish` and `FileService/Attach` removed (replaced by Kafka commands); entity messages expose `id` (`InvoiceSummary`, `InvoiceLine`, `NotificationMessage`, `Journal`).
- Later in the round: `PurchaseOrderUpdated` (payable), `CardRecurringDatesChanged` and `CardRecurringSource.ref_coa_id/ref_coa_ids` (ledger) added after the code check of the PO card flow; everything below was re-run after that change.
- buf 1.75.0: `lint` (STANDARD) pass, `build` pass, `format -d` no diff; `buf generate` (remote plugins) → 25 Go + 17 TS files; `golang:1.27` (go1.27.4): `go build ./...`, `go vet` pass; a round-trip test packing `InvoicePosted` (with `CardRecurringSource`) into `EventEnvelope.payload` (`Any`) and back succeeded (233 bytes). Modules: `connectrpc.com/connect/v2 v2.0.2`, `google.golang.org/protobuf v1.36.12`.

## 2026-12-03 (round 2) — Apache Kafka 4.4.0 broker configuration (`spec/15 §3.2`, `§9.2`)
- Image `apache/kafka:4.4.0` (`kafka-topics.sh --version` → 4.4.0), KRaft combined single node.
- Dev settings of `spec/15 §3.2` (PLAINTEXT, auto-create off, RF 1 internals): broker ready in ~4 s; topics created with catalogue configs (compacted `master.project.v1` 6 partitions with `min.compaction.lag.ms`/`delete.retention.ms`; `receivable.invoice.v1` 12; `receivable.work.v1` 24); keyed produce/consume round trip OK; producing to an undeclared topic → `UNKNOWN_TOPIC_OR_PARTITION` (not auto-created).
- Secure settings of `spec/15 §9.2` (all listeners SSL, `ssl.client.auth=required`, PEM keystores with unencrypted PKCS#8 EC keys, TLSv1.3, principal mapping rule, StandardAuthorizer, deny by default) with a throw-away CA: broker ready in ~4 s; `kafka-admin` created a topic and literal ACLs; `receivable` (cert `CN=receivable,OU=nitiflow` → `User:receivable`) produced successfully; `report` producing → `TOPIC_AUTHORIZATION_FAILED`; `receivable` consuming without READ ACL → `GroupAuthorizationException`; certificate with `OU=other` → `TOPIC_AUTHORIZATION_FAILED`; client without certificate → `SslAuthenticationException` (`certificate_required`). Finding written into the spec: the certificate subject must be created as `/OU=nitiflow/CN=<principal>` to render as `CN=<principal>,OU=nitiflow`.
- Not executed here: multi-node UAT/production cluster, franz-go client code (`pkg/kafkax`), relay failover and throughput — covered by P01/P02/P16 tests listed in `spec/15 §11`.

## 2026-12-04 — final re-run after the line-by-line spec audit (round 2)
- DDL changes since the previous entry: master `project` rebuilt from legacy columns (collection periods, water fees, deposits, remarks, `source` incl. `CRM`), `project_coa` mirrors `map_project_coa`, new `project_coa_request`, `coa_template` mirrors `mas_coa_template`, vendor approval/one-time/bank-file columns, `contract` / `contract_installment` / `contract_request` rebuilt (legacy status codes `inprogress|completed|cancel`, request actions `CREATE|UPDATE|DELETE|CANCEL|RENEW`), PO `payee_type` + `customer_id` and `card_recurring_start/end`, `ref_project` collection-period months; uniqueness that legacy data might violate moved from constraints to use cases. Seed: permission keys `project:coa:direct_create`, `project:coa:direct_update`, `vendor:delete` added, `validate-ar:delete` removed (no such legacy function).
- `_research/audit/validate_ddl.sh` on `postgres:18` (PostgreSQL 18.7): all files + seed exit 0, seed re-run idempotent (20 roles, 12 hierarchy links, 60 menus, **256** permission keys); 0 tables without a single-column `id` primary key; tables identity 25, master 37, receivable 31, payable 30, ledger 35, platform 18; 5 `rpt_*` views; 53 behaviour checks pass; 50 concurrent document numbers gap-free.
- Protobuf after `ProjectSnapshot` (collection-period months, source) and `ProjectCoaSnapshot` (legacy flags) changes: buf 1.75.0 lint/format/build/generate pass (25 Go + 17 TS files); `golang:1.27` (go1.27.4) build + vet pass; round trip of `InvoicePosted` (202 bytes) and `ProjectSnapshot` (160 bytes) through `EventEnvelope` succeeded.
- Package consistency: cross-references 0 broken (`_research/audit/check_refs.py`); every `Service/Method` reference in specs/prompts matches the protos (remaining hits are historical notes in this log); every message named in `spec/15 §6` exists in the protos.

## 2026-12-04 — rename to Asset Flow, message/code audit, re-validation
- Rename: product name Asset Flow; proto packages `assetflow.<svc>.v1` (directory `spec/proto/assetflow/`), Go module `assetflow`, Keycloak realm `assetflow` (`spec/keycloak/realm-assetflow.json`, clients `assetflow-web`, `svc-*`, audience `assetflow-api`, flow `assetflow-browser`), procedure `af_create_common_tables`, buckets `af-*`, cookie `__Host-af_session`, role `AdminAF`, Kafka certificate OU `assetflow`. Legacy references (role codes `SSM_NitiFlow_*`, legacy paths) unchanged.
- DDL (`_research/audit/validate_ddl.sh`, container `af-ddl-test`, PostgreSQL 18.7): all files + seed exit 0, idempotent seed (20 roles incl. `AdminAF`, 12 links, 60 menus, 256 keys), 0 tables without an `id` primary key, 53 behaviour checks pass, 50 concurrent numbers gap-free. Change since the previous entry: `doc_sequence.last_no` has no upper bound any more (legacy continues past 9999).
- Protobuf: buf 1.75.0 lint/format/build/generate pass on `assetflow/**`; `golang:1.27` (go1.27.4) build + vet pass; envelope round trips of `InvoicePosted` (204 bytes) and `ProjectSnapshot` (162 bytes).
- Keycloak 26.8.2: `realm-assetflow.json` imported (`Realm 'assetflow' imported`, `Import finished successfully`); client-credentials token for `svc-master` (secret generated by Keycloak on import, read with kcadm; realm `sslRequired` set to NONE for the plain-HTTP localhost test only): `alg=ES256`, `aud=assetflow-api`, `azp=svc-master`, lifetime 300 s; realm read-back: brute force on, failure factor 5, password policy unchanged, browser flow `assetflow-browser`.
- Kafka 4.4.0 secure profile with the mapping rule copied from `spec/15 §9.2` (`OU=assetflow`): authorised produce OK; `report` → `TOPIC_AUTHORIZATION_FAILED`; a certificate with the old `OU=nitiflow` → `TOPIC_AUTHORIZATION_FAILED`; no client certificate → `SslAuthenticationException` / `certificate_required`. (Kafka 4.4 CLI note: `--consumer.config` is deprecated, use `--command-config`.)
- Message/code audit (script in the 2026-12-04 round log): 676 quoted Thai messages / error codes and 27 English messages across all specs checked against the legacy Go/TS code; every miss was classified (v2 identifiers such as job, template, purpose codes) or fixed in the specs.

## 2026-12-06 — round 4: legacy drift after 2026-11-28, re-validation
- DDL changes: `master.customer` keeps legacy `customer_type_id` / `title_id` (was text type/title) and no longer requires an inactivation reason; new `master.brand`, `master.developer`; `payable.petty_cash_one_open` unique index replaced by a plain index (rule in the use case, legacy now allows a draft with an approved WHT request); `ledger.journal.is_cross_bank`. Seed: menus `brand`, `developer`; keys `invoice:post_gl`, `brand:*`, `developer:*`, `project:income_type:approval|reject`, `project:expense_type:approval|reject` (generic `project:approval` removed); RM legacy alias `SMN-Regionalmg`.
- `_research/audit/validate_ddl.sh` on `postgres:18` (PostgreSQL 18.7): all files + seed exit 0, seed re-run idempotent (20 roles, 12 hierarchy links, **62 menus, 268 permission keys**); 0 tables without a single-column `id` primary key; tables identity 25, master **39**, receivable 31, payable 30, ledger 35, platform 18; 5 `rpt_*` views; **56** behaviour checks pass (new: customer inactive without reason, brand, developer; "second open petty cash" now accepted by the DDL); 50 concurrent document numbers gap-free.
- Protobuf after the `CustomerSnapshot` change (`customer_type_id`, `title_id`, `customer_type_code`, `display_name`): buf 1.75.0 lint pass, format pass (after `buf format -w`), build pass, generate 25 Go + 17 TS files; `golang:1.27` (go1.27.4) build + vet pass; `CustomerSnapshot` marshal/unmarshal round trip equal (98 bytes).
- Legacy drift: `_research/audit/legacy_drift.sh` against the new baseline (`checklists/legacy-baseline.md`) → exit 0 on all 16 repos; with an older gl-service baseline (3 commits back) → exit 1 listing exactly those 3 commits and their files.
- Package consistency: cross-references 0 broken (`check_refs.py .`); legacy `page.tsx` routes at the web baseline `d79b9973` = 115 = rows of `checklists/traceability.md` (exact diff, 0 missing, 0 extra); markdown tables of specs/checklists have consistent column counts (two pre-existing unescaped `|` fixed).
