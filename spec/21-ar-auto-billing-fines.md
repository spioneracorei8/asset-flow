# 21 — AR: automatic billing jobs and fines

> **สรุป (TH):** งานออกใบแจ้งหนี้อัตโนมัติทั้งหมด — ค่าส่วนกลางเจ้าของใหม่ (รายห้อง), ค่าน้ำ AP และค่าส่วนกลางห้องว่าง
> (ใบเดียวทั้งโครงการเรียกเก็บจาก developer), ค่าปรับ/ค่าทวงถาม, งวดสัญญารับ, ใบแจ้งหนี้ developer จาก Auto-PO,
> ปรับสถานะเกินกำหนด และงาน resume — ใช้สูตรและเงื่อนไขเดิมทุกตัว (ตรวจจากโค้ด + เอกสารใน invoice-service/docs) ใช้ decimal แทน float

Owner: `receivable`. **Normative legacy sources (read them before coding each job):**
`invoice-service/docs/{customer-auto-invoice-job,water-invoice-job,vacant-unit-common-fee-job,fine-invoice-job,auto-po-invoice-job}.md`; code `invoice-service/internal/core/services/{customer_auto_invoice*,water_invoice*,vacant_unit_common_fee*,fine_invoice*,fine_invoice_calc,contract_ar_invoice*,auto_po_invoice*,cron}.go`, repositories with the same names; PRD `scaffold/docs/01-modules/transaction/developer-invoice-auto-job/prd.md`.
Where this spec and the legacy doc differ, the legacy **code** wins; report the difference in `docs/DEVIATIONS.md`.

## 0. Common job behaviour
- Schedules: `spec/08`. Each job: advisory lock (legacy keys kept for traceability: customer-auto 8102028, vacant 8102030, water/auto-PO 8102031 — v2 uses `hashtext('<svc>:<job>')`), `job_execution` row with JSON summary (candidates, created, skipped + reason, failed + reason), system actor (`emp_code = 'system'`).
- **One transaction per candidate** (unit-customer, project, invoice, contract group): document number, invoice header + items + customer + history + audit, posting Prepare (`spec/28`). One failing candidate never stops others.
- AR period check on the invoice/posting date first; closed → skip with reason `PERIOD_CLOSED` (no partial writes).
- Idempotency keys listed per job; re-runs create nothing new.
- Manual run (`JobService/RunJob`) with the parameters listed per job; synchronous up to 25 min in legacy → v2 returns an execution id and runs in background.
- "AP invoice customer" = project field `ap_invoice_customer_id` (the developer/AP customer that receives project-wide invoices). Jobs 2, 3 and 6 skip projects without it or whose customer is inactive/deleted — **no fallback**.
- Money: decimal; round half away from zero 2 dp; legacy fine calculation used float64 — v2 MUST reproduce legacy results on the golden vectors and on the parallel-run sample (`checklists/cutover.md`).

## 1. Customer auto common-fee invoice — `AR_CUSTOMER_AUTO_INVOICE` (daily 06:00)
Eligibility (both phases): unit-customer of type **1 = owner (UCT_1)**, type not in {4 Migrate Customer, 5 AP Owner}, `move_out_date IS NULL`, legacy `crm_data_flg = TRUE` (v2: `is_transfer_owner = TRUE`, set when the owner was registered through the ownership-transfer/import flow — see `checklists/conflicts-and-decisions.md` C-11), project `is_developer = TRUE`, active, not deleted, `project_code NOT LIKE '%CAP%'`.
- **Phase 1 — stamp:** unit-customers whose **move-in date is today** and have no auto-invoice date → `unit_customer.auto_invoice_date = move_in_date + 1 day`.
- **Phase 2 — generate:** unit-customers with `auto_invoice_date = today` (batch ≤ 500 per run):
  1. `round = last round in auto_invoice_history + 1` (1 when none); `round > 2` → skip.
  2. Invoice date: round 1 = move-in date, otherwise job date.
  3. AR period of the invoice date open, else skip.
  4. Period start: round 1 = move-in date; round 2 = day after previous end. Period end: round 1 = start + N months − 1 day where N = the unit's promotion period (`unit.promotion_flg` / `promotion_period`, if promotion) → the project's first-common-fee period (`first_common_fee_id`, if set) → the project's common-fee collection period (`common_fee_period_id` → period months); round 2 aligned to the project cycle (`common_fee_start_day` / `common_fee_start_month`), stepping + period months until past the start date, then −1 day (field names: `spec/11 §2.5`).
  5. Rate: `rate = project.common_fee_rate`; if the project is VAT-registered `rate = rate / (1 + vat_rate/100)` (stored rate includes VAT). Round 1 `fee = rate × area × month_diff`; round 2 prorated by days for partial months (same-month / cross-month formulas of legacy `calculateCommonFee`/`findDiffMonth`: `months × RA + ((maxStart − startDay + 1)/maxStart) × RA − ((endMax − endDay)/endMax) × RA`; same month `RA / maxDay × days`).
  6. `vat = vat_rate/100 × fee` when the project COA is VAT; `total = fee + vat`; round 2 dp when stored.
  7. Invoice: type **8 รายห้อง**, status 2, number profile INV, due date = invoice date + 30 days, one item on project COA `coa_id = 1` (`is_ar`, `is_project_common`), customer = owner; history action `CUSTOMER_AUTO_INVOICE`.
  8. Write `auto_invoice_history(invoice_id, unit_customer_id, round, start_date, end_date)` — **unique (unit_customer_id, round)**; then `unit_customer.auto_invoice_date = end_date + 1 day`.
  9. **Co-owners (code-verified):** all current owners of the unit are customers of the same invoice (`invoice_customer` rows with `seq`). A co-owner that becomes due later for the same unit and round **joins the existing unit-round invoice** (customer rows appended after the existing ones, history points to that invoice, the co-owner's next auto-invoice date = day after that invoice's period end) — never a second invoice for the same unit and round.
- Card recurring when the period ≥ 2 months (`spec/20 §2`).
- Manual parameters: `projectCode`, `houseNo`, `date` (processing date).
- Legacy did not port push notifications / Smart World sending — v2 sends the invoice to the owners' inbox (`spec/20 §6`).

## 2. Water invoice for AP high-rise projects — `AR_WATER_INVOICE` (day 2, 01:00)
- Projects: `is_developer = TRUE`, dimension 2 (high-rise), active, AP invoice customer set and active, and an active **AR water** project COA (`is_water`, `is_ar`).
- Units: `ownership_transfer_date IS NULL` **or** transfer date in the previous month (the developer still pays water for the month of transfer).
- Per unit: `meter_units = current reading − last-month reading`; `amount = meter_units × project.water_rate` (decimal, rounded per item). Any meter NULL or current < previous → project error, **no invoice** for that project. Project total 0 → skip.
- VAT **exclusive** when the water COA is VAT: `vat = amount × vat_rate / 100`.
- One **project-wide** invoice: type **7 ทั้งโครงการ**, status 2, `unit_id = NULL`, customer = AP invoice customer, invoice/posting date = **1st day of the current month**, due + 30 days; header description `ค่าน้ำ งวดเดือน {Thai month} {BE year}` (month = previous month, e.g. run 2 Aug → `ค่าน้ำ งวดเดือน กรกฏาคม 2569`); **one item per unit** with `meter_previous`, `meter_current`, `meter_units`, amount, VAT, total, period year/month (previous month) and description `ค่าน้ำ งวดเดือน {month} {year} ห้อง {house_no}`.
- Idempotency: project + type 7 + invoice date + action `WATER_INVOICE_JOB`.
- Manual parameters: `projectCode`, `date` (billing month).
- Meter readings come from the water-meter import (`spec/20 §2.2`).

## 3. Vacant-unit common fee — `AR_VACANT_UNIT_COMMON_FEE` (day 2, 02:00)
- Projects: same filter as §2 plus an active common-fee AR project COA (`coa_id = 1`, `is_project_common`, `is_ar`).
- Full-month part: units with `unit_status_id IN (1 AVAILABLE, 4 SHOP_AP)`, not deleted: `Σ common_fee_rate × area` (no day proration).
- Transfer difference: units whose `ownership_transfer_date` is in the previous month: `per_day = (common_fee_rate × area) / days_in_previous_month`; `difference = per_day × transfer_day_of_month` (transfer day counted: transfer on the 5th → 5 days), rounded 2 dp per unit.
- `subtotal = full + Σ differences`; VAT on subtotal when the COA is VAT; total = subtotal + VAT.
- One project-wide invoice: type 7, status 2, AP invoice customer, invoice/posting date = 1st day of the billing (current) month, due + 30 days. Header description (legacy `vacant_unit_common_fee.go`): `ค่าส่วนกลางห้องว่าง รอบการจัดเก็บ {MM/YYYY} จำนวนห้อง {n} ห้อง พื้นที่รวม {area} ตร.ม. จำนวนเงิน {full amount} และมีส่วนต่างจากห้องโอน {total differences} รวมยอดสุทธิ {subtotal}` (MM/YYYY in the **Gregorian** year, area 2 dp, amounts with thousands separators). Items on the common-fee COA: (1) the full amount with description = header description + ` (ยอดเต็ม)`; (2) one item per transferred unit `ส่วนต่างจากห้องโอน {house_no} วันที่โอน {dd/MM/yyyy} จำนวน {days} วัน จำนวนเงิน {amount} บาท` (transfer date in the **Gregorian** year, legacy `Format("02/01/2006")`; amount with thousands separators). Σ items = invoice total.
- Idempotency: project + type 7 + invoice date + action `VACANT_UNIT_COMMON_FEE`.
- Manual parameters: `projectCode`, `date`.

## 4. Fines and collection fees — `AR_FINE_INVOICE` (day 3, 00:01)
Dates: `currentDate` = 1st of current month; `invoiceDate` = last day of previous month (also posting date); `endMonthDate` = invoiceDate; fine invoice due date = end of next month.
Candidates (port of `sp_invoice_overdue`):
- **Type 1 unpaid:** invoice status 5, not a fine invoice, `due_date < endMonthDate`, active fine rate for the line COA with (`is_due_date` or `start_fine_date ≤ due_date`); amount = line outstanding. Non-common-fee COA → only when no active fine invoice exists for that source invoice.
- **Type 2/3 paid late:** invoice status 4 (type 2) or 3 (type 3) with a receipt dated after the due date; amount before payment = invoice amount − already paid.
Period selection: first fine starts at `last_fine_date + 1` or `due_date + 1`; later fines start from the previous fine's posting date (if that posting date is the 5th, use the end of the previous month); previous fine still DRAFT → skip. Period end = payment date − 1 (type 2/3) or `currentDate − 1`.

### 4.1 Fine codes (project fine settings `spec/11 §2.5`)
| Code | Meaning (TH) |
|---|---|
| F01 | ค้างไม่เกิน 6 เดือน (rate r, % per year) |
| F02 | ค้างเกิน 6 เดือน (rate r6M, % per year) |
| F03 | ปรับด้วยเรทต่อปีต่อยอดที่ค้าง |
| F04 | ปรับเป็นจำนวนเงินต่อเดือน |
| F05 | ปรับด้วยเรทต่อยอดที่ค้าง |
| F06 / F07 | จำนวนเงินต่อบิล (low-rise / high-rise) |
| F08 / F09 | เรทต่อยอดที่ค้าง (low-rise / high-rise) |

### 4.2 Formulas (amt = outstanding, d = overdue days in the period, rates as fractions per year)
**Common-fee COA (param `INVOICE/COMMON_FEE`), high-rise (dimension 2):**
```
if d ≥ 180:
   no previous fine:  if over180 → amt × r6M × d / 365
                      else       → amt × r × 180/365 + amt × r6M × (d − 180)/365
   previous fine:     amt × (over180 ? r6M : r) × d / 365
else (d < 180):
   if over180 and 0 < (totalDueDays − 180) ≤ 31 → split the period at day 180 (r before, r6M after)
   elif over180 → amt × r6M × d / 365
   else         → amt × r × d / 365
```
**Common-fee COA, low-rise (dimension 1):** F03 `amt × r × d / 365`; F04 `rate × number of months between dates`; F05 `amt × r`.
**Other COA:** fixed amount per bill (F06/F07) else ratio (F08/F09) `amt × r`.
**Collection fee (ค่าติดตามทวงถาม):** `amt × rate%` when `debt_fine_id ∈ {8, 9}`, else the fixed amount.
**Partial payment (type 3):** fine = window before payment (amount before payment) + window after payment (remaining amount).
Round half away from zero 2 dp at the end of each component (legacy `roundAwayFromZero`). `is_over_180` seeded false and derived from overdue days (legacy note §11).
Line texts (exact): `ค่าเบี้ยปรับล่าช้าของใบแจ้งหนี้ %s (คิดค่าปรับ ตั้งแต่วันที่ %s - %s)` and `ค่าติดตามทวงถามของใบแจ้งหนี้ %s` (dates `dd/MM/yyyy` BE).
Output: fine invoice status 2, type **5** (fine) / **6** (collection fee), `source_invoice_id`, `fine_seq`, updates the source `last_fine_date`. Idempotency: `(source_invoice_id, period_end)`.

### 4.3 Golden vectors (unit tests; computed from the formulas above)
| Case | amt | r / r6M | d | other | Expected |
|---|---|---|---|---|---|
| high-rise, no previous fine, not over180, d = 200 | 10,000.00 | 12 % / 15 % | 200 | | 591.78 + 82.19 = **673.97** |
| high-rise, d = 90, not over180 | 10,000.00 | 12 % | 90 | | **295.89** |
| low-rise F03 | 5,000.00 | 15 % | 31 | | **63.70** |
| collection fee ratio | 5,000.00 | 2 % | – | debt_fine_id 8 | **100.00** |
The implementation MUST also reproduce ≥ 20 real legacy fine invoices chosen by Accounting during the parallel run.

## 5. AR contract installments — `AR_CONTRACT_INVOICE` (daily 01:00)
- Candidates: due, not-yet-linked installments of ACTIVE AR contract parties (`spec/13 §3.2`) for the processing date (manual override `date`).
- **Grouping:** installments of the same contract **and the same posting date** become **one invoice** (several items); mixed invoice dates inside a group are rejected; groups processed in (posting date, contract id) order.
- Invoice: type **8** with the contract's unit/customer, status 2, items per installment (COA, amount, VAT per contract), note from contract; in the same transaction `ContractInvoiceCreated{contract_id, installment_ids, invoice_id}` is written to the outbox and master's consumer links the installments to the invoice (`spec/13`, `spec/15 §6`).
- Idempotency: v2 uses the installment link + unique (contract_id, posting_date) on generated invoices. (Legacy looks up previously generated invoices with type **2** while creating type **8** — the lookup never matches; logged in conflicts B-9.)

## 6. Developer invoices from auto-PO — `AR_AUTO_PO_INVOICE` (every 30 min)
- Source: auto-PO periods created by `payable` (`spec/24 §7`) that have POs and no invoice yet (legacy: the job read `trans_auto_po.invoice_id IS NULL` directly). v2: `payable` publishes `AutoPoReady{auto_po_id, project_id, yyyymm, purchase_order_ids}` on `payable.auto-po.v1`; receivable's consumer `receivable.auto-po` stores it as a PENDING row in `auto_po_invoice_request` (unique `auto_po_id`) and tries it at once; the job (every 30 min, legacy cadence) retries every PENDING request, so a request that cannot be invoiced yet (no AP customer, missing COA mapping, PO without lines, closed AR period) is retried exactly like legacy until it succeeds. PO items are read at processing time with `payable.AutoPoService/GetInvoiceSource(auto_po_id)` (current state, as legacy read the tables).
- Project must have an active AP invoice customer (no fallback); POs with no lines → wait for the next run.
- Items: one per PO item, **amounts and VAT copied** from the PO items (no recalculation); COA remapped by parameter `PO/AUTO_INVOICE` = comma-separated `sourceCoaId|targetCoaId` pairs (chart-of-account ids) to the **same project's** project COA with `coa_id = target`; missing mapping or missing project COA → error for that auto-PO, retried next run.
- Invoice: type 7, status 2, AP invoice customer, invoice/posting date = **last day** of the auto-PO month (legacy `a33ba4d`, 2026-11-30: `time.Date(year, month+1, 0)`; earlier legacy used the 1st), due + 30 days, AR period must be open, GL prepared like a manual invoice.
- Idempotency: one invoice per auto-PO period — the request row moves PENDING → DONE with `invoice_id` in the invoice's transaction (plus `job_idempotency_key = 'AUTO_PO:<auto_po_id>'` on the invoice); the same transaction writes `AutoPoInvoiceCreated{auto_po_id, invoice_id}`; payable's consumer sets `auto_po_period.invoice_id` only when it is NULL (legacy `UPDATE … WHERE invoice_id IS NULL`); a different invoice id for an already-invoiced period → dead letter + alert.
- Manual parameter: `projectCode`.

## 7. Overdue update — `AR_UPDATE_OVERDUE` (daily 01:00)
Invoices with `due_date < today`, status 2 or 3, not deleted, **not fine invoices (type 5)** → status 5 with history action `UPDATE_OVERDUE` and remark `ใบแจ้งหนี้นี้เลยกำหนดชำระ`, all in one transaction. Manual parameters: `projectCode`, `invoiceCode`.

## 8. Resume jobs
- `AR_RETRY_PROCESSING_INVOICES` (every 1 min): continue asynchronous invoice-creation operations left in PROCESSING (idempotent per invoice; never duplicates).
- `AR_RETRY_PROCESSING_CANCELLATIONS` (every 20 min): finish bulk cancel-all operations stuck in PROCESSING (per-invoice cancel is idempotent).

## 9. Acceptance tests
1. Golden vectors §4.3 exact.
2. Re-running any job for the same date creates nothing new (`SKIPPED_ALREADY_CREATED`).
3. Closed AR period for one project → that project skipped with `PERIOD_CLOSED`, others processed.
4. Customer auto invoice: owner moving in on 2026-07-10 → stamped 2026-07-11; on 2026-07-11 round 1 invoice dated 2026-07-10; round 3 never created; owner of type 5 (AP Owner) never invoiced; project code containing `CAP` skipped.
5. Water: one unit with current < previous → no invoice for that project, error in summary; valid project → one type-7 invoice with one item per unit.
6. Vacant: example of `vacant-unit-common-fee-job.md §6` (full 200,000.00 + differences 12,000.00 = 212,000.00) reproduced.
7. Contract AR: two installments of one contract due the same day → one invoice with two items.
8. Auto-PO invoice: missing `PO/AUTO_INVOICE` mapping for a COA → no invoice, request stays PENDING with the reason and succeeds on a later run after the mapping is added; a duplicate `AutoPoReady` creates nothing new; payable ignores a second `AutoPoInvoiceCreated` with the same invoice id and dead-letters one with a different id.
9. Fine for a partially paid invoice equals the sum of the two windows.
11. Auto-PO period 2026-02 → developer invoice dated and posted 2026-02-28; period 2028-02 → 2028-02-29.
10. Parallel-run comparison report: 0 differences on the agreed sample, or each difference explained and signed off.
