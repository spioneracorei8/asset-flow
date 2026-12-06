# 10 — Data model and legacy data migration

> **สรุป (TH):** โครงสร้างตารางใหม่แยกตาม service (DDL ที่ทดสอบแล้วอยู่ใน `spec/db/`) พร้อมแผนย้ายข้อมูลจากระบบเดิม
> แบบตรวจยอดได้ทุกขั้น (จำนวนแถว, ยอดเงินรวม, ยอดคงเหลือลูกหนี้/เจ้าหนี้/บัญชี ต้องตรงกัน 100%)

## 1. DDL files (validated — see `checklists/validation-log.md`)
| File | Content |
|---|---|
| `db/00_roles_schemas.sql` | extensions (`btree_gist`, `pgcrypto`), schemas, `mig_*`/`svc_*` roles, default privileges, `rpt_*` schemas |
| `db/01_common.sql` | procedure creating, in every schema: Kafka `outbox`, `inbox`, `dead_letter` (`spec/15`), idempotency keys, job schedule/execution/execution items, audit log, doc sequence/profile, **parameter**, `ref_project` |
| `db/10_identity.sql` | users, roles, hierarchy, menus, permissions, role-permission (+log), user roles + scopes, preferences, advance credit, import log |
| `db/11_identity_seed.sql` | system user, 20 canonical roles, hierarchy, 62 menus, 268 permission keys (no role→permission matrix) |
| `db/20_master.sql` | company, project (+ratio month), COA template, project COA, fines, banks/branches, project bank accounts, unit, customer (+address, encrypted PII), unit-customer, vendor (+bank accounts), contracts (+installments, change requests), phone directory, lookups (`lookup_value`, `wht_type`, `fine_master`, `work_category`), holidays |
| `db/30_receivable.sql` | invoice (+customers, lines, carry-forward, notes, history, auto-invoice history, water-meter readings), advance balances/usages, receipts (+items, payments, differences), AR import, async operations, `rpt_receivable` views |
| `db/40_payable.sql` | PO (+items, history, evidence), PA (+docs, active mapping), PV, cheque register/items/lot counter, petty cash (+vouchers), advance payment, direct PO, auto-PO payments/periods/items, `rpt_payable` view |
| `db/50_ledger.sql` | COA (+groups, statuses, book-bank files), GL config (+lines), month-end config, periods (+history, overlap exclusion), posting state, journal (+lines, refs), clearing, pending transfers, card recurring (+periods, audit), statements, financial report requests, report templates, `rpt_ledger` views |
| `db/60_platform.sql` | files (+access log), notification templates, notifications, e-mail outbox, central audit index `audit_event` |
Every table has a single-column primary key named `id` (`spec/02 §4`; checked by `_research/audit/validate_ddl.sh`). These files define the **core** columns, keys, constraints and indexes. Each module prompt adds descriptive columns and secondary tables from the legacy data dictionaries (`scaffold/docs/01-modules/**/data/data-dictionary.md`) using migrations, never by editing these baseline files after go-live.

## 2. Key modelling changes vs legacy
| Legacy | v2 | Why |
|---|---|---|
| one schema, cross-service joins | schema per service + `ref_*` copies (Kafka compacted topics) + `rpt_*` views | isolation, faster reports on replica |
| PK names mixed (`id`, `project_id`, `import_ar_id`, …) | PK always `id`; composite/natural keys → `UNIQUE` | one convention, easier reading (owner requirement) |
| services polling each other's tables (e.g. invoice job reading `trans_auto_po`) and HTTP calls after commit | events/commands through Kafka with outbox + inbox | no cross-schema reads, no lost updates |
| `trans_journal_voucher*` posted immediately inside callers' transactions | `journal` with `posting_state` + `posting` table (Prepare/Confirm) | atomicity across services |
| `map_project_fine.coa_id` → `map_project_coa.id` indirection | `project_fine.project_coa_id` FK | clarity |
| `mas_doc_no` running rows via HTTP | local `doc_sequence` | gap-free, no network |
| PII in clear | encrypted + blind index | PDPA |
| status names in several spellings | lookup tables with legacy ids + CHECK | same ids for traceability |
| `mas_customer.customer_type_id`, `title_name_id` (no inactive reason column) | `customer.customer_type_id`, `title_id` (legacy ids, lookups `CUSTOMER_TYPE` with the code, `TITLE` with `is_space`); `inactive_reason` NULL for migrated rows | invoice rules use `CTYPE_1/2` and the display-name rule (`spec/12 §2`) |
| `mas_brand`, `mas_developer` (legacy 2026-12-04, soft delete) | `master.brand`, `master.developer` with legacy ids; rows with `deleted_at` migrated as deleted | project references keep working (`spec/13 §2.1`) |
| `trans_journal_voucher.is_cross_bank` (legacy 2026-12-04) | `journal.is_cross_bank` | partial use of cross-bank deposits (`spec/22 §4.1`) |
| floats in fine calculation | NUMERIC everywhere | exactness |

## 3. Migration plan (executed by P15; rehearsed ≥ 3 times)
1. **Freeze window** announced; legacy put in read-only mode; final incremental export.
2. **Export** legacy tables with the queries below (read-only role on legacy DB) to CSV with checksums (`sha256sum`).
3. **Transform** with a Go tool `cmd/migrate` (idempotent, re-runnable): maps ids (keep legacy integer ids for projects, COA, bank accounts; legacy UUIDs kept as v2 UUIDs), encrypts PII, maps role codes (`spec/04 §1`), maps permission keys, sets posting_state = POSTED for all legacy journals (posting rows created with `owner_service='legacy-migration'`).
4. **Load** per service in dependency order: identity → master → ledger (COA, config, periods, journals) → receivable → payable → platform (file metadata; objects copied bucket-to-bucket with `mc mirror`, then SHA-256 verified). Legacy ids are written into the `id` columns (integer masters keep legacy integers; legacy UUIDs stay UUIDs; tables whose legacy key was composite get new `id` values and keep the legacy key in their `UNIQUE` columns); identity sequences are reset to `max(id)+1` afterwards. Loading writes **no** outbox rows (consumers are not running yet).
4b. **Messaging bootstrap**: provision topics and ACLs (`cmd/kafka-provision`), start the services, run `REF_DATA_REPUBLISH` in master, ledger and identity so every `ref_*` table is filled from the compacted topics, then check `MessagingAdminService/GetRefStats` counts = source counts before opening the system.
5. **Reconcile** (must be 100 % before go-live):
   - row counts per table vs legacy;
   - Σ debit = Σ credit per project and per month; trial balance per project per month equals legacy report-6;
   - AR outstanding per invoice and per unit equals legacy; advance balances equal; AP open PO/PA/PV amounts equal; cheque item status counts equal; card recurring remaining amounts equal;
   - document number continuation: next numbers > legacy max per (profile, project, YY, MM).
6. **Parallel run** (≥ 1 month-end): both systems process the same month; reports compared (`spec/33 §3`).
7. Go/no-go checklist (`checklists/go-live.md`).

### 3.1 Legacy export helpers (read-only; adapt column lists to the legacy schema)
```sql
-- profiles and running numbers
SELECT * FROM mas_doc_no_profile;
SELECT * FROM mas_doc_no;                       -- running table (name as in legacy)
-- roles & permissions
SELECT * FROM mas_role; SELECT * FROM permission; SELECT * FROM mas_menu; SELECT * FROM mas_menu_detail;
SELECT * FROM role_has_permission; SELECT * FROM model_role_project; SELECT * FROM mas_user;
-- parameters
SELECT * FROM mas_param ORDER BY param_module, param_name;
-- every other table: COPY (SELECT * FROM <table>) TO STDOUT WITH CSV HEADER
```
The person running the migration MUST have the business owner's written approval to read the legacy production database. (While writing this package the legacy `database/` folder was **not** read, at the owner's request.)
