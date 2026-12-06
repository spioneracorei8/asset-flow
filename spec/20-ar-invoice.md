# 20 — AR: Invoices, credit/debit notes, cancellation, carry-forward

> **สรุป (TH):** ใบแจ้งหนี้ ใบลดหนี้ ใบเพิ่มหนี้ การยกเลิก (ขออนุมัติยกเลิกสำหรับหน้างาน) ยอดค้างยกมา และการหักรับล่วงหน้าอัตโนมัติ
> ทำเหมือนเดิมทุกกติกา ตัด "ส่ง Smart World" ออก — ใบแจ้งหนี้ส่งเข้ากล่องเอกสาร/พอร์ทัลลูกบ้าน (phase 2) แทน

Owner: `receivable`. Legacy: `scaffold/docs/01-modules/transaction/Invoice/prd.md` (+`data/`, `contracts/`), `invoice-service/internal/core/services/invoice_*.go`, `invoice-service/docs/*.md`, `invoice-service/GL_JOURNAL_VOUCHER_API_SPEC.md`, UI `web/backoffice/src/app/ar/invoice/**`. Code wins over PRD.

## 1. Enumerations (ids identical to legacy)
| Status | id | Thai |
|---|---|---|
| DRAFT | 1 | แบบร่าง |
| WAITING | 2 | รอชำระเงิน |
| PARTIAL | 3 | ชำระบางส่วน |
| PAID | 4 | ชำระแล้ว |
| OVERDUE | 5 | เกินกำหนดชำระ |
| CANCELLED | 6 | ยกเลิก |
| CANCEL_REQUESTED | 7 | รออนุมัติยกเลิก |

Invoice types (legacy ids, code-verified): **5** ค่าปรับ (fine), **6** ค่าติดตามทวงถาม (collection fee), **7** ทั้งโครงการ (project-wide, no unit — water / vacant-unit / auto-PO developer invoices), **8** รายห้อง (per unit — manual per-unit, customer auto common fee, AR contract); id 2 appears in legacy contract-AR repository code; the complete list and Thai names come from the legacy `mas_invoice_type` export (`spec/14 §2`). Calculation types: `AMOUNT_TIMES_AREA`, `AMOUNT`, `AMOUNT_ALLOCATE_BY_AREA` (allocate by area share, remainder to the last unit).
`prosecute_status_id` of the **invoice** (FR-13), code-verified: NULL = none, **1**, **2**. Labels differ between legacy services (invoice-service `mas_prosecute_status`: 1 เตรียมฟ้องร้อง, 2 ฟ้องร้อง; receipt-service: 1 อยู่ระหว่างฟ้องร้อง, 2 ฟ้องร้องเสร็จสิ้น) — v2 shows the invoice-service labels (1 เตรียมฟ้องร้อง, 2 ฟ้องร้อง; decision D-4) and keeps the **behaviour**: 1 blocks receipts, 2 allows receipts only for users holding `receipt:approval` (`spec/22 §3`).

## 2. Create invoices (P-WIZARD)
Steps: 1 เลือกโครงการและประเภท → 2 เลือกห้อง/ลูกค้าและรายการ → 3 ตรวจสอบ (preview + GL preview) → 4 ยืนยัน.
- **One draft per user per project** (FR-12): the wizard state is saved as draft and resumed; attachments uploaded to temporary purpose and attached on create.
- Lines: income type (project COA with `is_ar`), description, period (from/to) for common fee/water, quantity/area, unit price, amount; zero-amount lines allowed in the document but skipped in GL.
- **Who is billed** (legacy `invoice_impl.go` `filterUnitsWithInvoiceCustomers`, `GetUnitOwnerCustomersBatch`, `GetUnitsByCustomer`; owner window since `035d0d5`, 2026-12-01): a unit line is billed to the unit's owners **as of the invoice date** — `unit_customer` type 1 (UCT_1) whose customer type is `CTYPE_1`, `move_in_date` NULL or ≤ invoice date **and** `move_out_date` NULL or ≥ invoice date, co-owners in `seq` order (`invoice_customer`), names by the display-name rule (`spec/12 §2`). General customers without a unit must be `CTYPE_2`. Units the user can pick come from the unit typeahead with `forInv = true` (status 6 excluded, `spec/12 §1`).
- Units skipped while generating lines (per-unit and customer-specific modes) are returned as one warning, never an error: categories joined by ` และ ` — `มีบ้านเลขที่ที่เป็นห้องว่าง` (no owner on the invoice date), `มีบ้านเลขที่ที่มีข้อมูลพื้นที่ 0.00`, `มีบ้านเลขที่ที่มีการสร้างรายการนี้ไปแล้ว` — then ` ไม่ได้สร้างรายการ`, or ` ระบบจะ Auto สร้างใบแจ้งหนี้เรียกเก็บจาก AP ให้ภายหลัง` when the project is a developer project and the income type is common fee or water; the house numbers of each category are returned as lists (`vacantHouseNos`, `duplicateHouseNos`, `invalidAreaHouseNos`) for the expandable list (legacy `buildUnitsWarning`).
- Mode **สำหรับลูกค้า** (`CUSTOMER_SPECIFIC`): lines for the units the chosen customer owns on the invoice date; common-fee income types (`is_project_common`) are not offered; water income types: legacy web `07937781` (2026-12-03) lets the user pick one and enter a normal amount line (no meter import, no file), but invoice-service at the baseline (`e394ff5`, 2026-12-01) still sends **every** water income type to the meter-import flow (`generateWaterInvoiceItems`) — the two halves of legacy disagree. v2 keeps the server behaviour (water only through §2.2; not offered in this mode) until the legacy server change appears in a drift check (`checklists/legacy-baseline.md`); recorded as D-15.
- Common-fee periods follow the project billing cycle and only periods not yet invoiced for that unit can be chosen; water lines are created from the **water-meter import** (§2.2).
- VAT: **exclusive** for water (`vat = amount × rate / 100`), **inclusive** for all other income (`vat = total × rate / (100 + rate)`); project non-VAT → 0. Round half away from zero, 2 dp per line.
- Installment condition (FR-2.1): an invoice may be split into installments with due dates.
- Max 2,000 invoices per action (`maxBulkInvoiceOperation`). Creation from a draft is **always processed in the background** (legacy `CreateInvoice` → draft status `processing` → `startProcessingInvoice`): the document numbers of the whole draft are reserved first as one block (`ensureReservation`, legacy `generate-block`, so a resume reuses them), invoices are built and posted in chunks of 50 (`chunkSize`), the UI polls the draft status and shows `กำลังสร้างใบแจ้งหนี้ กรุณารอระบบสร้างสำเร็จ และตรวจสอบภายหลัง` (legacy text without its last clause `ระบบจะทำการส่งไปยังระบบ smartworld อัตโนมัติ`, because the Smart World sync is cut). v2 publishes the chunks to `receivable.work.v1` for workers on all replicas (`spec/15 §7.2`); stuck chunks are re-published by job `AR_RETRY_PROCESSING_INVOICES` (legacy resume behaviour). (An earlier draft said "asynchronous only above 50 invoices" — not in code.)
- Dates: invoice date ≤ today (unless job), due date ≥ invoice date, posting date in an open AR period **and** open GL period (`period guard`: AR locked and not special-open → error naming `AR`; GL locked → error naming `JV`; no period → `ไม่พบรอบบัญชีที่เปิดอยู่`).
- Document number: profile `INV` (`spec/07`), by posting date.
- On create (one transaction + posting protocol `spec/01 §4.4`):
  1. Status WAITING (2).
  2. **Accrued (advance-receipt) auto-deduction**: for each line, find the unit's advance balances on the same project COA (FIFO by receipt date); deduct `min(balance, remaining)`; record `advance_usage` (ACTIVE); if fully covered → PAID (4) else PARTIAL (3); GL legs include the advance account (`coa_advance_id`) with the ex-VAT base share.
  3. Prepare GL with document type INVOICE (keys `is_ar=true`, project `is_juristic`, `is_developer`, dimension, `is_vat`) — mixed AR/AP mapping in one invoice is rejected.
  4. In the same transaction, write to the outbox: `ConfirmPostingCommand` (`spec/01 §4.4`), `AuditRecorded`, and `InvoicePosted` (topic `receivable.invoice.v1`). `InvoicePosted.card_recurring` is filled by the **legacy rule** (`invoice-service/internal/core/services/invoice_card_recurring.go`), only for invoices created through the draft flow (manual create, sync or async chunks — not the billing jobs, contract/auto-PO invoices or imports): the months come from the project's collection periods (`common_fee_period_id` → period months for AR items whose project COA `is_project_common`, `water_period_id` → months for `is_water` items; inactive/missing period = 0; `spec/11 §2.5`), not from the item's own dates; nothing when both are < 2 (project collects monthly). Each qualifying item (period months ≥ 2, non-zero GL amount, has `period_year`/`period_month`; a year > 2400 is Buddhist and minus 543) covers `[period start, start + months − 1]`; the card runs from the first day of the earliest start month to the last day of the latest end month; amount = Σ qualifying items' total amount (rounded 2 dp); reference COA = the GL COA with the largest amount (lowest COA id on ties). ledger's consumer then runs `UpsertFromSource` (`spec/31 §10`). A card failure never affects the invoice (legacy logged it only; v2 parks the message as a dead letter and alerts operators — no user message, as legacy). Cancellation writes `InvoiceCancelled` the same way (ledger runs `CancelBySource`).

### 2.1 Draft and calculation helpers
- Draft API: create/update draft, add/edit/delete/**move** draft items (reorder), draft status polling for async creation; temporary attachments cleaned by the platform file GC (`spec/06 §3` step 4).
- Calculation endpoint for CN/DN amounts and for line previews; the server recomputes everything on create.

### 2.2 Water-meter import (water lines) — legacy `invoice-service /meter/water/*`, UI `components/ar/invoice/create/WaterMeterImport.tsx`
1. In the add-item dialog with a water income type the user downloads the template: sheet `KeyMeter`, columns `UNIT_METER_WATER` (unit water meter code), `HOUSE_NO`, `CUSTOMER_NAME` (`คุณ {first} {last}` joined by `, `), `UNIT_OF_{MON}` (previous reading = current stored reading; month from the latest reading timestamp, e.g. `UNIT_OF_OCT`), `CURRENT_UNIT` (blank). File name `{project_code}_Water_Import_{ddMonYYYY BE}` (e.g. `20008_Water_Import_21May2569`).
2. Upload → validation: file name must start with the project code (`ชื่อไฟล์ไม่ถูกต้อง: ต้องขึ้นต้นด้วย project code '{code}'`); unreadable file (`ไม่สามารถอ่านไฟล์ Excel ได้`), empty (`ไฟล์ Excel ว่างเปล่า`), missing column (`ไม่พบ column HOUSE_NO ในไฟล์`); per row → lists returned to the UI: `invalidHouseNo` (not in project), `invalidUnit` (not numeric or lower than the stored reading), `missingCurrentUnit` (blank — tell the user to remove the row if no water invoice is wanted).
3. Valid file → one water line per unit: `units = current − previous`, `amount = units × project water rate`, VAT exclusive; the meter snapshot (previous/current/units) is stored on the line.
4. **v2 storage:** readings are kept in `receivable.water_meter_reading(unit_id, reading_month, reading, invoice_id, created_at/by)`; the latest reading per unit is "current" and is what the monthly water job (`spec/21 §2`) and the next template use. A reading is committed when the invoice using it is created (cancelling that invoice voids the reading). Legacy has `UpdateUnitWaterMeter` but no caller was found — confirm the intended moment with the owner (conflicts C-12).

## 3. Outstanding carry-forward (FR-14)
When printing/issuing a new invoice for a unit with OVERDUE invoices, the outstanding amounts are snapshotted into `invoice_carry_forward(source_invoice_id → target_invoice_id, amount)` (unique source→target); `grand_total = total + outstanding` is computed for display/printing only (not posted again).

## 4. Credit note (ใบลดหนี้) and debit note (ใบเพิ่มหนี้) (FR-8, FR-9)
- Allowed when the invoice status ∈ {2, 3, 5}. Posting date required, in open periods.
- CN amount > 0 and ≤ outstanding of the line; DN amount > 0.
- Status after a note (code-verified):
  - settled (`outstanding < 0.005`): 2→4, 3→4, 4→4, 5→3
  - still owing: 2→2 after a DN, 2→3 after a CN; 3→3; 4→3; 5→5
- GL: CN Dr income/deferred, Cr AR; DN Dr AR, Cr income/deferred (through GL config, document types CN/DN profiles 3/4).
- Cancel a note: posting date ≥ note date, reason required; profiles `CANCEL_CN` (28) / `CANCEL_DN` (29); reversal posting.

## 5. Cancel invoice (FR-5) — code-verified rules
| Situation | Result |
|---|---|
| Caller's active role is OnsiteAdmin, VillageManager or BuildingManager | status → **7 CANCEL_REQUESTED**; notify RMs of the project (`INV_CANCEL_REQ`) |
| Invoice has a recognised card-recurring period and caller is not accounting | → 7 |
| Other roles with `invoice:cancel` | → **6 CANCELLED** directly |
| Invoice has an active (not cancelled) receipt | blocked |
| Already cancelled | `ใบแจ้งหนี้ใบนี้ถูกยกเลิกไปแล้ว` |
- Cancel date (posting date) ≥ invoice date and in open periods; reason required.
- Approve request (`invoice:approval`) → 6; reject → back to 2 with history `REJECT_CANCEL`.
- On real cancel: cancel document number (profile `CANCEL_INV` 5), reversal posting, restore advance usages (ACTIVE → REVERSED, balances back); the same transaction writes `InvoiceCancelled` to the outbox and ledger's consumer cancels the card recurring by source (`spec/31 §10`). Whether the invoice may be cancelled is checked synchronously with `CardRecurringService/CheckBySource` before the transaction.
- Fines cascade: cancelling a main invoice cancels its unpaid fine invoices; cancelling fine sequence *n* asks whether to cancel *n+1…* (not PAID).
- Modes: `include` (selected ids, synchronous ≤ 50) or `all` (filter, asynchronous job; one running cancel job per project; ≤ 2,000).

## 5.1 Cancel the advance deduction of an invoice (ยกเลิกหักชำระล่วงหน้า) — legacy `/:id/accrued`, `/:id/accrued/cancel`
- Shows the deduction summary (advance receipts used, amounts).
- Not allowed when the invoice is CANCELLED (`ใบแจ้งหนี้ถูกยกเลิกแล้ว ไม่สามารถยกเลิกหักชำระล่วงหน้าได้`) or CANCEL_REQUESTED (`ใบแจ้งหนี้อยู่ระหว่างรออนุมัติการยกเลิก ไม่สามารถยกเลิกหักชำระล่วงหน้าได้`); nothing to reverse → error `errNoAccruedDeduction` (Thai text from legacy).
- One transaction (invoice row locked first): every ACTIVE usage → balance restored to its advance receipt, usage marked REVERSED with reason; invoice lines' accrued amounts reset to 0; outstanding recomputed; status re-derived (only from PARTIAL/PAID: if any receipt payment exists → status from outstanding, else outstanding > 0 → WAITING, else PAID); history row.
- Then the invoice GL is **refreshed** (re-posted with version + 1 from current data, no accrued leg).

## 5.2 Prosecute status update — legacy `PUT /:id/prosecute-status`
Values NULL / 1 / 2; not allowed on CANCELLED or CANCEL_REQUESTED invoices (`invoice … is cancelled and its prosecute status cannot be changed` → Thai in v2); same value → `already in this prosecute status`; optimistic check (`… was changed by another user, please reload`). Permission `invoice:update` (confirm with the legacy permission data; phase-2 legal cases set it automatically `spec/40 P2-1`).

## 5.3 Refresh GL — legacy `/:id/refresh-gl`
Re-posts the invoice journal from current invoice data (Prepare with version + 1, `spec/28 §4`). Permission `invoice:post_gl` — legacy had no check beyond the preview-GL page, so the migration grants it to every role holding `invoice:preview_gl` (`spec/04 §3.3`, D-12); success text `Refresh GL สำเร็จ`.

## 6. Other functions
- **List (FR-1, P-LIST)**: filters project, invoice no range, unit/house no, customer, type, status tabs (with counts), invoice/due/posting date ranges, prosecute flag; columns เลขที่, วันที่, ห้อง/บ้านเลขที่, ลูกค้า, ประเภท, ยอดรวม, คงค้าง, ครบกำหนด, สถานะ.
- **Preview (FR-3)** and **print (FR-7)**: PDF per legacy layout (`spec/34`), original/copy; printing runs asynchronously when mode = `all` or more than 10 invoices are selected (`invoicePDFAsyncThreshold`).
- **Send** (replaces FR-6 "ส่ง Smart World"; legacy `/sync/smartworld`, `/sync/customer/:id` are cut): `invoice:send_mail` publishes the PDF to the unit's owners' inbox (phase-2 portal) and, if SMTP is on, emails the customer.
- **Export (FR-10)** Excel ≤ 10,000 rows.
- **Prosecute status (FR-13)** shown and enforced (receipts).
- **Overdue job** `AR_UPDATE_OVERDUE` daily: 2/3 with due date < today → 5.

## 7. Permissions
`invoice:view|create|save_draft|update|cancel|approval|reject|print|send_mail|export|preview_gl|post_gl`.

## 8. Acceptance tests
1. Water 1,000.00 at VAT 7 % → VAT 70.00, total 1,070.00; common fee 1,070.00 inclusive → VAT 70.00, base 1,000.00.
2. Unit with advance balance 500 on the same COA, invoice 1,070 → advance usage 500, status PARTIAL, outstanding 570.
3. BuildingManager cancels → status 7, RM notified; AccountingManager approves → 6, advance restored, reversal JV posted.
4. CN making outstanding 0 on an OVERDUE invoice → status 3 (per table) — matches legacy code.
5. Invoice with common fee for 3 months → card recurring created with 3 periods.
6. Create 2,000 invoices → async job completes; killing the service mid-way and restarting resumes without duplicates.
7. AR period locked, GL open → error mentions `AR`; GL locked → mentions `JV`.
8. Water import: file `99999_Water_Import_…` for project 20008 → file-name error; row with current < previous → listed in `invalidUnit`; valid file → water lines with correct units and exclusive VAT.
9. Cancel advance deduction on a PARTIAL invoice whose only payment was the advance → status WAITING, balances restored, GL refreshed without the accrued leg.
10. Owner moved out on 2026-07-10 with no successor; invoice dated 2026-07-15 for that unit → unit skipped with `มีบ้านเลขที่ที่เป็นห้องว่าง ไม่ได้สร้างรายการ` and its house number in `vacantHouseNos`; invoice dated 2026-07-05 → billed to that owner.
11. Developer project, common-fee line on a vacant unit → warning ends with `ระบบจะ Auto สร้างใบแจ้งหนี้เรียกเก็บจาก AP ให้ภายหลัง`.
12. User without `invoice:post_gl` calls Refresh GL → `PERMISSION_DENIED`; with it → journal version + 1.
