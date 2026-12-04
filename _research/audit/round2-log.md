# Audit round 2 (2026-12-03) — working log

Owner request (verbatim intent):
1. Re-read the first prompt of the chat and check every item in detail, fix gaps.
2. Check the remaining specs against legacy code sentence by sentence.
3. Use Apache Kafka as message broker / message queue (transactions are very frequent).
4. Primary keys in the form `id`.
5. Go back-end structure: clean architecture.

## Done
- Kafka: new `spec/15-messaging-kafka.md` (transport rules, versions, topology, outbox/relay, consumers/inbox/dead letters, topic catalogue, fan-out work queues, envelope, mTLS/ACL, ops, tests, acceptance). Specs updated: 00, 01, 02, 03, 04, 06, 07, 08, 09, 10, 13, 14, 20, 21, 24, 28, 31, 33, 40. DDL: outbox/inbox/dead_letter/job_execution_item (01_common), audit_event (60), auto_po_invoice_request (30). Protos: changefeed removed; event.proto, messaging_admin.proto, events.proto for 7 services; Publish/Attach RPCs removed.
- PK `id`: every table (script `scratchpad/pk_rename.py`, backup of the old DDL in scratchpad); validated by `_research/audit/validate_ddl.sh` (53 checks, catalogue query: 0 tables without single-column `id` PK).
- Clean architecture: `spec/02 §1` rewritten (layout, dependency table, tx/events, archtest enforcement, legacy mapping).
- Master prompt rewritten against the first prompt (§1–§9 role rules: working method 7 steps, 4-way findings, rules 1–13); `_COMMON.md` updated; P00–P16 + P2x updated.
- Kafka 4.4.0 dev + secure (mTLS/ACL) configs executed in Docker; proto generate + Go 1.27.4 compile + envelope round trip.
- Code check found (fixed): invoice card recurring rule (draft flow only, project collection periods `common_fee_period_id`/`water_period_id`, not item dates; errors only logged); PO card recurring uses header dates `card_recurring_start/end` (DDL had `contract_*_date`), edit-impact endpoint was missing, legacy returned warning text in the response (→ `CARD_SYNC_FAIL`, B-16), gl-service wrote PO dates directly (→ `CardRecurringDatesChanged`, B-17); glossary still referenced the removed `unit_customer.relation`.

## Line-by-line results
### spec/11 (project) — rewritten from code
Wrong before: project code "immutable only when imported" (legacy: never editable; CRM projects → 403); lock applied to `IMPORTED` (legacy: CRM-origin `crm_data_flg = 1`; imported projects are not locked); "name_en optional" (required); tax-ID checksum (none in legacy); committee "term dates" (do not exist; appointment document required); ใบต้นทาง rule "low-rise public-service fee = common fee" (real rule: type-1 rate = project common-fee rate, type 2 needs type 1 and ≥ it); accounting fields invented (billing period months, cycle, promotion months — promotion is a unit field) and missing (collection periods `common_fee_period_id`/`water_period_id`/free period, water fees, deposits, oil fee, discount, remarks); COA request rule "no new request while PENDING" (real: per COA + per row update request); `is_open_item`/sort on project COA (not legacy columns; flags is_fines/is_ac/is_petty_cash/is_recurring missing); COA template seeding (legacy: only in CRM sync); direct create/update hard-coded to AccountingManager.
Missing before: area formulas (transferred + remaining = total, ≤ total checks, rooms + shops ≤ units, 2-dp limits), general-info documents (4 kinds, types, 10 MB), juristic name/number required for status 4, accounting periods rules + messages, fine-row rules + messages, bank-information rules (≥ 1 receive/pay, one main each, one credit-card receive account, fee condition, barcode needs another channel).
DDL: project table rebuilt from legacy columns; `project_coa` mirrors `map_project_coa`; new `project_coa_request`; `coa_template` mirrors `mas_coa_template`; no CHECKs that legacy data could violate.

### spec/13 (vendor, contracts, banks) — rewritten from code
Wrong before: vendor code/business type "immutable" (legacy issues a new V0x code when the business type changes); duplicate rule simplified (real: branch vs non-branch rule, all statuses); contract "approval by BocSmart" for everything (real: BOC only for requests submitted by OnsiteAdmin, role id 33 + code + permission + scope); AR renew `-R{n}` suffix, lineage ≤ 100 and `CONTRACT_STATE_CHANGED` (PRD only, not in code); AP amount range/file limits (PRD); invented contract statuses DRAFT/PENDING/ACTIVE/TERMINATED/EXPIRED (legacy codes inprogress/completed/cancel).
Missing before: vendor form rules and messages (Thai ID checksum, passport, phones, e-mail, VAT/WHT required), vendor bank files (book bank required), soft delete, one-time flag, customer vendor bridge (+ PO customer payee with VAT fixed 7 %, added to spec/24 §3), AP request model (every change is a request, 202 messages, conflicts on number and date overlap, linked installments locked), AR field rules + extend ≤ 1 year, bank branch rules.
DDL: vendor (approval columns, one-time, bank files), contract / contract_installment / contract_request rebuilt; uniqueness moved to use cases (no constraints legacy data may violate); PO `payee_type` + `customer_id`.

### spec/23, 25, 27, 29, 30, 32 — checked against code (messages and codes grep-verified, rules read in code)
- spec/23 §3: legacy Validate-AR has **no delete** (PRD only) → removed + `validate-ar:delete` key removed; export file name is `error_{original}_{yyyyMMdd_HHmmss}.xlsx` (not `error_items_{id}`); legacy messages/codes added.
- spec/25: every quoted code/message exists except "delete lot when unused" — legacy has no lot delete → removed; lot/item duplicate codes, deactivate reason `ปิดการใช้งาน Lot`, permission messages added.
- spec/27: `PETTY_CASH_PROJECT_NOT_ALLOWED` is a v2 code (legacy English text only) → stated as such; 60 % rule = strictly greater; direct PO cancel roles confirmed in `directPOCancelAuthorized` (→ permission `direct-po:cancel`), error codes added.
- spec/29: periods are the 12 calendar months of the year (not the project accounting-period config); default locks = all except current month.
- spec/30: project-COA `is_open_item` does not exist (open items use COA `is_clear_item`); no 1,000-row cap on pending-transfer import (only 10 MB).
- spec/32: download error text corrected to the legacy fallback `ไม่สามารถเปิดไฟล์รายงานได้`; other messages/limits confirmed (≤ 50 ids, reason ≤ 500, offline ≤ 50 MB, 2 draft workers).
- Also fixed on the way: spec/12 unit promotion fields; spec/24 §3 customer payee + VAT 7 % + vendor bridge (was missing); seed keys `project:coa:direct_*`, `vendor:delete`.

## Final checks (2026-12-04)
DDL 53/53 checks + `id` PK catalogue check + seed 256 keys; protos lint/format/build/generate + Go 1.27.4 build/vet + envelope round trips; cross-refs 0 broken; RPC names match protos; spec/15 messages exist in protos. Details: `checklists/validation-log.md` (2026-12-04 entry).

## Residual risks
1. Specs 20, 22, 24 (except §3/§4.1), 26, 28, 31, 33–35 were verified in the 2026-12-02/03 rounds (code-derived) but not re-read sentence by sentence in round 2.
2. Values only in the legacy database (lookup names, parameters, document prefixes, role→permission matrix) are still exported in P03/P15 (`develop/database/` not read).
3. Kafka multi-node cluster, franz-go code paths, relay failover/throughput are specified and tested by P01/P02/P16, not executed here.
