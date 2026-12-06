# Conflicts (legacy PRD vs legacy code), legacy issues, and decisions needing owner confirmation

Rule used: **legacy code wins** over PRD; each item below is implemented as the "v2 behaviour" column unless the business owner decides otherwise **before** the related prompt starts.

## A. PRD vs code conflicts
| # | Topic | PRD said | Code does (v2 behaviour) | Spec |
|---|---|---|---|---|
| 1 | PV cancel with cheque | cheque returned to available | cheque becomes VOIDED (4) | 25 §2 |
| 2 | Bank period lock | independent lock | derived = AR ∧ AP ∧ GL locked | 29 §1 |
| 3 | Period close guards | blocks if DRAFT/PENDING docs; free reopen | only sequential/adjacency rules (+ v2: PENDING postings) | 29 §1 |
| 4 | Petty cash approval | includes PM step | no PM step in code chain | 27 §1 |
| 5 | Invoice cancel approver | accounting approves | on-site roles request → RM notified; other roles cancel directly | 20 §5 |
| 6 | Receipt differences | not specified | thresholds 0.01 / 10.00 / 100.00 from code | 22 §2 |
| 7 | Card recurring batch | all-or-nothing, 1 JV per card, cancel → DRAFT | per-card partial success, 1 JV per period, cancel → CANCELLED | 31 §12 |
| 8 | COA statuses | 4 statuses | 5 statuses (INACTIVE and CANCEL separate) | 29 §2 |
| 9 | Statement upload size | 10 MB | 15 MB | 30 §5 |
| 10 | Financial report statuses | WAITING_SENDMAIL after APPROVE then back to APPROVE | approve → WAITING_SENDMAIL → (signed package + send) → APPROVE | 32 §1 |
| 11 | Auto-PO (po-auto-invoice-job PRD) | categories ค่ารปภ./ค่าคนกวาด, WHT `W53031`, PO status "อนุมัติโดยบัญชี" | codes `S001`/`R001` (names from work-category master), WHT `W03031`, PO left at "รออนุมัติโดยบัญชี" | 24 §7 |

## B. Legacy issues found (fixed or flagged in v2)
| # | Issue | v2 |
|---|---|---|
| 1 | NextAuth secret hard-coded in `web/backoffice/src/proxy.ts` (value not reproduced) | secrets from store, gitleaks in CI — **rotate the legacy secret now** |
| 2 | Shared `X-Api-Key` between services | mTLS + service JWT |
| 3 | Fine calculation in float64 | decimal; parallel-run comparison |
| 4 | Committee advance limit 300,000 hard-coded | parameter with same default |
| 5 | Text-file file-code sequence hard-coded "01" (two files on one day collide) | v2 increments a 2-digit sequence per project + service type + day (spec/26 §1); **owner to confirm the banks accept seq ≠ 01** |
| 6 | Cheque lot number from `count(*)+1` (race) | locked counter row |
| 7 | Accounting dashboard "advance clear" card hard-coded 0 | implemented (spec/35) |
| 8 | CN/DN: fully settling an OVERDUE invoice sets status PARTIAL (3), not PAID | kept as code (decided 2026-12-04, D-3) (spec/20 §4) |
| 9 | Contract-AR job looks up already generated invoices with invoice type **2** but creates type **8** → the lookup never matches (duplicates prevented only by installment links) | v2 idempotency by installment link + unique (contract, posting date) (spec/21 §5) |
| 10 | Prosecute status labels differ: invoice-service 1 เตรียมฟ้องร้อง / 2 ฟ้องร้อง; receipt-service 1 อยู่ระหว่างฟ้องร้อง / 2 ฟ้องร้องเสร็จสิ้น | behaviour kept (1 blocks receipts, 2 needs `receipt:approval`); **owner to choose the labels** (spec/20 §1) |
| 11 | `UpdateUnitWaterMeter` exists but no caller found — stored meter readings may never advance in legacy | v2 commits readings when the water invoice is created (spec/20 §2.2) — **owner to confirm** |
| 12 | Auto-PO BU (1) and high-rise BU (3), WHT code `W03031` and committee limit 300,000 are hard-coded | moved to parameters with the same defaults (spec/14 §1) |
| 13 | Accounting dashboard: only PO approval, receipt cancel and WHT post cards return real data; other cards fall back to 0 | v2 implements all 8 cards per PRD (spec/35) — owner to confirm the queries in UAT |
| 14 | Vendor code prefix differs by business type (V01/V02/V03) — earlier draft of this package said V01 only | fixed (spec/13 §1) |
| 15 | Legacy Kafka client `segmentio/kafka-go` was used only to push data to external systems (Smart World, asset-management, SSM) | those flows stay cut; v2's internal Kafka uses `franz-go` (idempotent producer, admin API, in-memory test cluster) — spec/15 §2 |
| 16 | PO card recurring: legacy called gl-service after commit (best effort) and showed `สร้าง/แก้ไข Card Recurring ไม่สำเร็จ: …` / `ยกเลิก Card Recurring ไม่สำเร็จ: …` in the approve/edit response | v2 sends the change through Kafka (never lost, retried); a permanent rejection reaches the acting user as notification `CARD_SYNC_FAIL` with the same text a few seconds later — spec/24 §4.1 |
| 17 | Card screen date edits: legacy gl-service updated `trans_purchase_order.card_recurring_start/end` directly in its own transaction | v2 copies them through `CardRecurringDatesChanged` (eventually consistent, normally < 1 s) — spec/31 §7 |
| 18 | Invoice card recurring creation errors were only logged (`[InvoiceCard] … failed`) | v2 parks them as dead letters with an operator alert and a replay action — spec/20 §2 |

## C. Decisions / deviations
**2026-12-04 — the owner delegated the open decisions to the package author ("decide so that it follows the system's flow").** Every item below is therefore **decided** as written (the "v2 behaviour" of each line), with the explicit decisions of section D. Implementation prompts copy this list into `docs/DECISIONS.md` as decided, not pending.
1. Imports accept `.xlsx` only (legacy also `.xls`) — alternative: add a LibreOffice converter container (spec/12 §5).
2. Site Service payments are entered in a new Asset Flow screen for auto-PO (spec/24 §7).
3. All legacy e-mails become in-app notifications / document inbox; SMTP optional and off by default (spec/06 §4).
4. UI font Sarabun instead of SMART_DB_Heavent (licence/readability) (spec/05 §2).
5. Document numbers allocated locally and gap-free (legacy could leave gaps) (spec/07).
6. Legacy roles without a canonical mapping imported as custom roles for review (spec/04 §1).
7. Prefixes of several document profiles and the role-permission matrix exist only in the legacy database (not read while writing this package) → exported during P03/P15 (spec/04 §3.3, spec/07 §3).
8. Petty-cash English error messages shown in Thai with stable codes (spec/27 §1).
9. Delivery of financial report packages to project inbox; e-mail only when SMTP enabled (spec/32).
10. Resident portal OTP channel (phase 2) — choose e-mail via own SMTP or printed activation code (spec/40 P2-8).
11. Customer auto common-fee eligibility used legacy `crm_data_flg = TRUE` (owners that came from CRM). v2 replaces it with `is_transfer_owner` set by the ownership-transfer / import flow (spec/21 §1, spec/12 §3) — confirm that manually added owners must **not** get automatic invoices.
12. Water meter readings: committed when the water invoice is created; cancelling that invoice voids the reading (spec/20 §2.2).
13. Inbound integrations (Smart World receipts and invoice sync, CRM gateway, Site Service vendor sync) are removed, not only outbound ones (spec/01 §1) — until phase 2, online payments are recorded by staff.
14. **Owner requirement (2026-12-03):** Apache Kafka is used inside Asset Flow as message broker / work queue (spec/15). Asynchronous effects (posting confirmation, card recurring, notifications, file attachment, installment links, auto-PO invoices, audit index, reference copies) become eventually consistent within seconds instead of "same request"; business results are unchanged. Kafka is internal — no connection to any other system's broker.
15. **Owner requirement (2026-12-03):** every table's primary key column is named `id` (spec/02 §4). Composite/natural legacy keys become `UNIQUE` constraints; legacy integer ids and UUIDs are kept as values on migration (spec/10 §3).
16. **Owner requirement (2026-12-03):** Go services follow clean architecture (spec/02 §1) instead of the legacy hexagonal layout; legacy folders map 1:1 (spec/02 §1.5).
17. Projects formerly fed by CRM (`crm_data_flg = 1` → `source = CRM`): legacy locked project code (all projects), fund/profit/cost centre and every area field except common area, shop area and total shops, because CRM was their master. With CRM cut nobody can update those fields any more. **Default in this package: keep the legacy lock** (business rule unchanged) **and** let AdminAF create projects on a new create screen (seeded from `coa_template` like the CRM sync did). Owner to decide whether CRM-origin fields become editable in Asset Flow (e.g. permission `project:crm_fields:update`, audited) — spec/11 §1–§2.2.
18. ใบต้นทาง type-1 check message says `ค่าส่วนกลางไม่เท่ากับค่าส่วนกลางจากระบบ CRM AP` although the compared rate now lives in Asset Flow's accounting tab — keep the legacy text (default) or change the wording (spec/11 §2.4).
19. **Owner requirement (2026-12-04):** the new system is named **Asset Flow** (technical id `assetflow`, short prefix `af`, repo `asset-flow/`); the old system keeps the name NitiFlow in every legacy reference. User-visible texts that named the product or the admin role follow the new name (`ระบบ Asset Flow`, role `AdminAF` / `ผู้ดูแลระบบ Asset Flow`, message `เฉพาะผู้ดูแลระบบ (Admin-AF) …` instead of `(Admin-NF)`); legacy role codes and data are unchanged.

## D. Decisions taken on 2026-12-04 (delegated by the owner)
| # | Topic | Decision | Why (system flow) | Spec |
|---|---|---|---|---|
| D-1 | C-17 projects formerly fed by CRM | Fields that CRM used to own (fund, profit/cost centre, area fields) become **editable in Asset Flow** by holders of the tab's update permission; every change audited. Project code stays read-only for all projects (legacy). | CRM is cut and "everything must live in this system" — a permanent lock would freeze data that changes (transferred units/areas, ratios) | 11 §1, §2.2 |
| D-2 | C-18 ใบต้นทาง message | v2 text `ค่าส่วนกลางไม่เท่ากับค่าส่วนกลางในข้อมูลบัญชีของโครงการ` (same rule; the compared rate now lives in the project accounting tab) | the legacy wording names a system that no longer exists | 11 §2.4 |
| D-3 | B-8 CN/DN on an OVERDUE invoice | keep legacy behaviour (status PARTIAL when fully settled by CN/DN) | business flow identical | 20 §4 |
| D-4 | B-10 prosecute labels | UI labels from invoice-service `mas_prosecute_status` (1 เตรียมฟ้องร้อง, 2 ฟ้องร้อง) where the status is set; receipt rules by id and the receipt messages unchanged | the status is maintained on the invoice screen | 20 §1, 22 §3 |
| D-5 | B-11 water meter readings | commit readings when the water invoice is created; cancelling the invoice voids its readings (as designed) | keeps meter history consistent with billing | 20 §2.2 |
| D-6 | B-13 accounting card "รายการที่รอผ่านใบเสร็จ" | definition: active receipts (status 1) whose receiving-bank leg is still an open item (not cleared by auto-clear or manual clear); count + Σ `total_paid` | matches the clearing flow of `spec/22 §4.1` and `spec/30 §2` | 35 §1 |
| D-7 | B-5 text-file sequence | increment the 2-digit sequence per project + service type + day; verify bank acceptance in UAT with one file per bank | prevents two files on one day colliding | 26 §1 |
| D-8 | C-1 import file type | `.xlsx` only; the upload message tells users to save as Excel Workbook (`.xlsx`); every legacy template is already `.xlsx` | avoids an untrusted-file converter in the platform | 12 §5 |
| D-9 | C-10 phase-2 resident activation | printed activation code by default; e-mail OTP only when the own SMTP relay is enabled | no external dependency | 40 P2-8 |
| D-10 | B-16 / B-17 PO card recurring messages and date sync | as designed (notification `CARD_SYNC_FAIL`; asynchronous date copy) | reliable delivery through Kafka | 24 §4.1, 31 §7 |

## E. Decisions taken on 2026-12-06 (round 4 — legacy changes after 2026-11-28, delegated by the owner)
| # | Topic | Decision | Why (system flow) | Spec |
|---|---|---|---|---|
| D-11 | Legacy keeps changing while v2 is built | The package describes legacy **at the baseline commits** of `checklists/legacy-baseline.md` (integration branch `origin/develop`, not personal working trees). A drift check (`_research/audit/legacy_drift.sh`) runs at the start of every step and before go-live; later legacy commits are ported into the specs before they are implemented. | "legacy code wins" needs a fixed point; working trees on disk were 8–20 commits behind | master prompt step 2, `_COMMON.md` 2, go-live |
| D-12 | Keys with no legacy row | `invoice:post_gl` (Refresh GL) → granted by the migration to every role holding `invoice:preview_gl` (legacy had no check beyond that page); `brand:*` / `developer:*` → roles holding legacy `mas-brand` / `mas-developer`, else none until AdminAF grants; owner reviews in Role Management | no user loses a function they have today, no new function appears silently | 04 §3.3, 20 §5.3 |
| D-13 | Approve/reject decisions checked only by the screen in legacy (COA requests after `552b3db`; contract requests not submitted by OnsiteAdmin; brand/developer/cheque-item endpoints) | v2 checks the same keys **server-side** (`project:income_type:approval`, `…:reject`, `project:expense_type:approval`, `…:reject`, `project:project_contract:approval`, `brand:*`, `developer:*`, `cheque-account:*`) | master rule 7 (deny by default); same people can act as today | 11 §2.6, 13 §2.1, §3.1, 25 §3 |
| D-14 | Customer inactivation reason (PRD: required; legacy code: no such field) | optional reason (≤ 500), cleared on re-activation; no DB constraint | migrated inactive customers have no reason; legacy code wins | 12 §2 |
| D-15 | Customer-specific water lines (web allows, invoice-service does not) | v2 follows the server: water only through the meter import; re-check at every drift check | the server is where the rule is enforced; avoids water lines without meter readings | 20 §2 |
| D-16 | PV cancel blocked by an advance in clearing (legacy declares a Thai text but returns an English internal message) | v2 returns the declared Thai text `ไม่สามารถยกเลิกใบ PV ได้ เนื่องจากเงินทดรองจ่ายอยู่ระหว่างเคลียร์หรือเคลียร์แล้ว` | users must see why; same rule | 25 §2 |
