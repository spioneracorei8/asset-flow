# P05 — `master` service + screens (projects, units, customers, vendors, contracts, banks, lookups, imports)

**Goal:** all master data maintained inside Asset Flow with the legacy rules, published to other services as snapshots on compacted Kafka topics (`spec/15 §6`).
**Depends on:** P04.
**Read first:** `prompts/_COMMON.md`, `checklists/legacy-baseline.md`, `spec/11`, `spec/12`, `spec/13`, `spec/14` (lookups + master parameters), `spec/04 §3` (keys incl. per-tab), `spec/05 §5`, `spec/06 §2, §4.1` (`PROJECT_NEW`, `APPROVAL_REQ`, `CONTRACT_EXPIRE`), `spec/08` (job 21), `spec/09`, `spec/10 §1–2`, `spec/15` (§5.5, §6 master rows), `spec/proto/assetflow/master/v1/events.proto`, `spec/db/20_master.sql`.
**Legacy sources:** `api/apis/master-service/**` (routers listed in `_research/audit/legacy-routes.txt`), `api/apis/import-service/**` (master parts), PRDs + data dictionaries `scaffold/docs/01-modules/master/**`, Excel templates (`TemplateMasterProject.xlsx`, `TemplateMigrateData-CUST-UNIT.xlsx`), UI `web/backoffice/src/app/master/**`.

## Scope
master service, its protos, migrations, screens, jobs. **Out of scope:** GL config screen (P06), validate-AR (P08).

## Deliverables
1. Complete schema from the baseline + legacy data dictionaries (descriptive columns only; keep legacy ids for projects, banks, lookups).
2. Lookup seeding from the legacy export (`spec/14 §2`) with a check that every value used in code constants exists.
3. Services: Project (all tabs `spec/11 §2`, PostingContext, ratio month, SetMainResponsible, COA requests), Unit (+ residents, ownership & resident history, export, export deed), Customer (PII encryption, duplicate check, reveal audit, mockup code, invoice-tax address), Ownership transfer, Vendor (approval flow BocSmart), Bank/Branch, Contract AP/AR (requests, approval, installments, terminate, renew, `ListDueInstallments`; installment linking by the Kafka consumer in deliverable 4), PhoneDirectory, Address, Lookup, Brand and Developer masters (`spec/13 §2.1`), MasterImport (flows 1/2; CUSTOMER_UNIT here, AR/ADVANCE forwarded to receivable).
4. Kafka (via outbox, same transaction as the change): snapshots `ProjectSnapshot`, `UnitSnapshot`, `CustomerSnapshot` (no PII), `VendorSnapshot` (no tax id), `ProjectCoaSnapshot`, `BankAccountSnapshot` on the compacted topics of `spec/15 §6`; consumer `master.contract` of `ContractInvoiceCreated` / `ContractPurchaseOrderCreated` linking installments (idempotent); consumer `master.ref-sync` of `ledger.coa.v1`; jobs `REF_DATA_RECONCILE` and `REF_DATA_REPUBLISH` for master entities.
5. Screens (P-LIST/P-DETAIL/P-FORM/P-IMPORT) for every legacy master page (`checklists/traceability.md`), incl. `master/brand` and `master/developer` (`spec/13 §2.1`).
6. Job `ALERT_CONTRACT_EXPIRATION`; notifications `PROJECT_NEW`, `APPROVAL_REQ` (contracts, vendor, COA requests).

## Sessions
- A: project (general, area, committee, ใบต้นทาง, accounting, COA requests, bank, phone, history). B: unit, customer, ownership, address, lookups. C: vendor, bank/branch, contracts + job. D: imports + screens polish + e2e.

## Constraints
Standard. Project `source` rules of `spec/11 §1–2` (`CRM` = legacy `crm_data_flg = 1`; project code never editable; fields CRM used to own are editable with the tab's update key and audited — D-1); unit identity fields of imported units read-only (`spec/12 §1`); PII never logged.

## Acceptance
1. `spec/11 §5`, `spec/12 §6`, `spec/13 §5` (all items).
2. `spec/14 §3` items 1 and 3 for master lookups.
3. Import of the legacy sample templates succeeds; a list of 240 k units filtered by project returns p95 < 300 ms on synthetic data.

## Definition of Done / Handoff
Standard.
