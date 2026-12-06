# 14 — Parameters (mas_param) and reference / lookup data

> **สรุป (TH):** รวมค่าพารามิเตอร์ (`mas_param`) ทุกตัวที่โค้ดเดิมใช้ และตาราง lookup/ข้อมูลอ้างอิงทั้งหมด ว่าย้ายไปอยู่ service ไหน
> ใครใช้ ค่าเริ่มต้นมาจากไหน — ค่าจริงต้อง export จากฐานข้อมูลเดิม (ไม่ได้อ่านตอนทำชุดนี้) แล้ว diff กับรายการนี้ ห้ามขาด

## 1. Parameters
v2 model: every service owns the parameters it consumes in its own `parameter(id, module, name, value, value_type, description, updated_at, updated_by)` (unique `(module, name)`) table (created by `db/01_common.sql`). `platform` shows all of them in one admin screen (`ParameterService/List|Update` implemented by each service, like jobs). Changes are audited; each service reads its own `parameter` table (in-process cache ≤ 60 s), so no cross-service distribution is needed.
Values are copied from the legacy `mas_param` export (`spec/10 §3.1`). Any legacy row not listed below MUST be added to this table (owner + consumer + meaning) before go-live; unknown rows block the migration report.

| Module / Name | Meaning | Value format | v2 owner (consumers) | Legacy consumer |
|---|---|---|---|---|
| `PERMISSION/LIMIT_ROLE` | max roles per user | integer | identity | authorization-service |
| `INVOICE/COMMON_FEE` | common-fee COA (fine formula branch) | COA code(s) | receivable | invoice fine job |
| `INVOICE/FINE` | fine COA | COA code | receivable | fine job |
| `INVOICE/COLLECTION_FEE` | collection-fee COA | COA code | receivable | fine job |
| `PO/AUTO_INVOICE` | auto-PO developer invoice COA remap | `src\|dst,src\|dst` (COA ids) | receivable | auto-PO invoice job |
| `PO/SKIP_PM` | COAs that skip the PM approval step | COA list | payable | PO flow |
| `PO/EXCLUDE_VAT` | COAs without VAT on PO | COA list | payable | PO, auto-PO |
| `PO/NO_CAL_DEVELOPER` | COAs billed 100 % to juristic | COA list | payable | PO amounts |
| `PO/EXCLUDE_COA` | COAs not selectable on manual PO | COA list | payable | PO form |
| `PO/MANAGEMENT_FEE` | management-fee COA (PV special legs) | COA | payable | PV GL |
| `PO/HIGH_RISE_BU_ID` (new, legacy hard-coded 3) | BU whose juristic bears all VAT | integer | payable | PO amounts |
| `AUTO_PO/BU_ID` (new, legacy hard-coded 1) | BU of auto-PO candidate projects | integer | payable | auto-PO job |
| `AUTO_PO/WHT_TYPE_CODE` (new, legacy hard-coded `W03031`) | WHT type for auto-PO | WHT code | payable | auto-PO job |
| `PV/WHT` | WHT payable COA on PV | COA | payable | PV GL |
| `PV/GUARANTEE` | retention (guarantee) COA | COA | payable | PV GL |
| `PC/COA_ID` | petty-cash COA used on PV / replenishment | COA | payable | PV, petty cash |
| `PC/WHT` | WHT COA for petty-cash doc 38 | COA | payable | petty cash GL |
| `PETTY_CASH/EMAIL_ALERT_PROJECT_NO_PC` | recipients of the no-petty-cash alert → v2 role list | roles | payable | scheduler job |
| `ADV_PAYMENT/PC` | over-spend share COA on advance clear | COA | payable | advance clear GL |
| `ADV_PAYMENT/COMMITTEE_LIMIT` (new, legacy hard-coded 300,000) | committee advance limit per project | amount | payable | advance payment |
| `TAX_TRANSFER/DIFF_AMOUNT` | VAT difference COA (exactly one) | COA | payable | tax transfer |
| `CHEQUE/*`, `CONTRACT_AP/*`, `CONTRACT_AR/*`, `ACCOUNTING_PERIOD/AUTO_CLOSE_SPECIAL`, `ADVANCE_PAYMENT/ADVANCE_NOTICE_DAY`, `REPORT/*` | thresholds / notice days / flags read by jobs (e.g. cheque low-stock threshold, contract expiry notice days) | per row | owner of the job (`spec/08`) | scheduler, AP, GL |
| `RECEIPT/MPAY_PROJECT_NO_AUTO` | projects excluded from mPay auto-clear | project list | receivable | receipt auto-clear |
| `RECEIPT/EMPLOYEE_SIGN_PDF` | signature shown on receipts | user/flag | receivable | receipt PDF |
| `RECEIPT_GL/VAT`, `WHT`, `DISCOUNT`, `RETURN`, `OVERPAY_VAT`, `OVERPAY_NONVAT`, `CREDIT_CARD_FEE`, `ADVANCE`, `REVENUE_VAT`, `PENDING_TRANSFER_VAT`, `PENDING_TRANSFER_NONVAT`, and other `RECEIPT_GL/*` rows | receipt / auto-clear / pending-transfer COAs | COA | receivable (+ ledger reads `PENDING_TRANSFER_*` through RPC) | receipt GL, auto-clear, pending-transfer import |
| `COA/COA_BANK_GROUP_3` | cash & bank COA group id | group id | ledger | COA rules, reports |
| `EMAIL/BOC`, `EMAIL/IT` | legacy e-mail recipient lists | e-mails | **dropped** → notification targets by role | AP mails |
| `*/FILE_PATH` (`COA_BOOK_BANK`, `SUBMIT_REPORT`, `UPLOAD_STATEMENT`, `IMPORT_PROJECT`, `PO_EVIDENCE`, `PETTY_CASH`, `ADVANCE_PAYMENT`, `ADVANCE_PAYMENT_CLEAR`, …) | MinIO folder per module | path | **dropped** → file purposes (`spec/06 §2`) | file uploads |
| `VAT/RATE` (new name; legacy VAT master) | default VAT rate 7 | percent | master (all) | all |

## 2. Reference / lookup tables
All lookups keep legacy ids (stable for traceability, reports and migration): dedicated lookup tables store the legacy id in their `id` column (e.g. `invoice_status.id`, `wht_type.id`); the generic `master.lookup_value` table has a surrogate `id` and keeps the legacy id in `value_id`, unique per `lookup_type` — other tables reference the legacy id (e.g. `unit.unit_status_id` = `value_id` of type `UNIT_STATUS`). Thai names come from the legacy export; the values written below are the ones confirmed in legacy **code**. Owner service seeds them in a migration from the export file; AdminAF can edit names only (ids are fixed) unless marked "editable".

| Lookup (legacy table / endpoint) | v2 owner | Known values from code | Notes |
|---|---|---|---|
| VAT types `mas-vat` | master | — | vendor VAT type drives PO VAT |
| WHT types `mas-wht` | master | `W03031` used by auto-PO | code, name, rate, form ภ.ง.ด.3/53 |
| Banks `mas-bank`, bank types, bank service types (per bank), bank fee types, bank alert types, credit fee types, barcode generation types (`mas-genbarcode-type`) | master | text-file banks KBANK, SCB; cheque layouts BAY, BBL, GSB, KBANK, KTB, LH, SCB, TMB/TTB, UOB | editable (AdminAF) |
| Bank branches | master | — | `spec/13 §2` |
| Fines `mas-fine` | master | F01–F09 | filtered by `is_common_fee` + dimension (`spec/11 §2.5`) |
| Billing periods `mas-period`, discounts `mas-discount`, payment terms | master | — | project accounting tab |
| Provinces, districts, sub-districts, zip codes | master | — | address master `spec/12 §4` |
| Customer types (`CUSTOMER_TYPE`, attrs.code `CTYPE_1` ลูกบ้าน / `CTYPE_2` ลูกค้าทั่วไป — rules use the code), titles (`TITLE`, attrs.`is_space` = space between title and first name), identity types (1/2/3), unit statuses (1 AVAILABLE, 4 SHOP_AP; 6 excluded from the invoice unit picker), unit-customer types (1 owner UCT_1, 2 UCT_2, 3 UCT_3, 4 Migrate UCT_4, 5 AP Owner UCT_5), address types (1–4) | master | as listed | `spec/12` |
| Business units `mas-bu` | master | 1 Low Rise AP, 3 high-rise (code constants) | project scope + rules |
| Project statuses (4 = juristic), project types, dimensions (1 low-rise, 2 high-rise), account systems, board positions, phone types, contract statuses / payment types | master | as listed | `spec/11`, `spec/13` |
| Brands `mas_brand`, developers `mas_developer` — own tables `master.brand` / `master.developer` (legacy ids kept, soft delete), maintained on their own screens | master | — | `spec/13 §2.1` |
| Work categories `mas_work_category` (code, name, COA) | master | `S001`, `R001` | auto-PO `spec/24 §7` |
| COA request statuses, project COA options | master | DRAFT/PENDING/APPROVED/REJECTED | `spec/11 §2.6` |
| Document types (`INVOICE, RECEIPT, PO, PV, PA, JV, PC, ADV`), account types GL, monthend ids (4 = AMORTIZE) | ledger | as listed | `spec/28`, `spec/29` |
| COA statuses (1–5), COA groups (levels 0–4) | ledger | as listed | `spec/29 §2` |
| Document number profiles + prefixes | each owner | `spec/07 §3` | |
| Invoice statuses (1–7), invoice types (2?, 5, 6, 7, 8 …), project income categories, AR types, prosecute statuses (1, 2), invoice detail types | receivable | as listed | `spec/20` |
| Receipt statuses (1–3), receipt types (1–3), payment types (1, 2, 3, 4, 7) | receivable | as listed | `spec/22` |
| AP document types `mas-ap-doc-type`, PO statuses, PA statuses/types, PV statuses (1–3), petty-cash statuses (1–12), advance statuses (1–13), cheque item statuses (1–4) | payable | as listed | `spec/24–27` |
| Employee advance credit per role `map-role-adv-payment` | identity | — | `spec/27 §2` |
| Report types / templates `mas-report` | ledger | — | `spec/29 §4` |
| Holidays | master | — | working-day calculations (mPay +1 working day); editable by AdminAF |

## 3. Acceptance
1. Migration report lists 0 unknown `mas_param` rows and 0 unmapped lookup values.
2. Changing `PO/SKIP_PM` in the admin screen changes the next PO approval path within 60 s and writes an audit row.
3. Every lookup used by a form loads from its owner service; no lookup values hard-coded in the web app except enum ids.
