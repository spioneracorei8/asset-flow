# 31 — GL: Card Recurring (amortisation of deferred income / prepaid expense)

> **สรุป (TH):** ใช้ทยอยรับรู้รายได้รับล่วงหน้า (ขารับ) และค่าใช้จ่ายจ่ายล่วงหน้า (ขาจ่าย) รายเดือน
> ระบบสร้างการ์ดอัตโนมัติจากใบแจ้งหนี้ / ใบตั้งเบิก หรือสร้างเองก็ได้ ตอนสร้างลงบัญชีตั้งต้น 1 ครั้ง
> แล้วรับรู้รายงวดด้วยมือหรือด้วย job ยกเลิกได้เฉพาะงวดที่ยังไม่รับรู้

Owner service: `ledger`. Source of truth in the legacy system: `gl-service/internal/core/services/card_recurring_*.go`,
`internal/core/domain/card_recurring*.go`, `internal/adapters/repositories/card_recurring_repository_impl.go`.
Where the legacy PRD and the legacy code disagree, the **code** wins (differences are listed in §12).

---

## 1. Vocabulary

| Term | Thai label | Meaning |
|---|---|---|
| Card | การ์ด / Card Recurring | header: one deferred balance being amortised |
| Period | งวด | one calendar month inside the contract range |
| Initial entry | คู่บัญชีตั้งต้น | JV posted once when the card is created |
| Periodic entry | คู่บัญชีตามงวด | JV posted when a period is recognised |
| Card type (COA) | ประเภท Card | the *target* account from the month-end configuration |
| Month-end config | การตั้งค่าปิดงวด | maps target account ⇄ debit / credit / next-year accounts |

### 1.1 Enumerations

`card_side` (legacy `card_type_id`)

| Code | Legacy id | Thai | Creatable on screen | Amortisation method | GL policy / side |
|---|---|---|---|---|---|
| `AR_INVOICE` | 1 | ขารับ (ใบแจ้งหนี้) | yes | `MONTHLY` | INVOICE / AR |
| `AP_PO` | 2 | ขาจ่าย (ใบตั้งเบิก) | yes | `DAILY` | PO / AP |
| `LEGACY_AR` | 3 | ขารับยอดยกมา | **no** (migration only) | `MONTHLY` | INVOICE / AR |
| `LEGACY_AP` | 4 | ขาจ่ายยอดยกมา | **no** (migration only) | `DAILY` | PO / AP |

`card_status`: `DRAFT` (1 รอรับรู้) → `RECOGNIZED` (2 รับรู้แล้ว) ; `DRAFT|RECOGNIZED` → `CANCELLED` (3 ยกเลิก).
The header becomes `RECOGNIZED` only when **every** non-deleted period is `RECOGNIZED`. Period status uses the same enum.

### 1.2 Limits

| Limit | Value |
|---|---|
| list page size | default 20, max 500 |
| manual detail lines per card | 50 |
| batch recognise / cancel selection | 500 |
| reference documents in the picker | 50 |
| months in one schedule | 600 |
| amount per period | > 0 and ≤ 999,999,999.99 |

---

## 2. Month-end configuration

Table `ledger.monthend_config` (legacy `mas_monthend_config`), only rows with `monthend_id = 4` (constant `AMORTIZE`) and `is_active` are used.

| Column | Meaning |
|---|---|
| `target_coa_id` | the card type |
| `side` | `DEBIT` (also accepts legacy text `Debit`, `DR`), `CREDIT` (`Credit`, `CR`), `DEBIT_NEXT` |
| `coa_id` | account used for that side |

Rules

1. A card type is *usable* only when its target has **both** a `DEBIT` and a `CREDIT` row. `DEBIT_NEXT` is optional. When several rows exist for a side, the first (ordered by `coa_id`) wins.
2. `resolve(source_coa)` = find the target whose config contains `source_coa`, then return `{target, debit, credit}`.
3. The real Dr/Cr side is always taken from the config row, never from the name of the field the client sent
   (the client may send the pair swapped). If the config cannot be resolved, fall back to the pair as sent.

---

## 3. Amortisation algorithm (exact)

All arithmetic is decimal; round half away from zero to 2 dp.

```text
method = MONTHLY for AR_INVOICE, LEGACY_AR ; DAILY for AP_PO, LEGACY_AP
split [start, end] (both inclusive) into calendar months
for each month i:
    days_i   = inclusive days inside the month
    weight_i = days_i                              (DAILY)
             = days_i / days_in_that_month         (MONTHLY, a full month = 1)
amount_i   = round2(total × weight_i / Σweight)    for every month except the last
amount_n   = total − Σ amount_1..n-1               (last month takes the rounding)
balance_i  = total − Σ amount_1..i                 (balance_n = 0)
period_year is stored in Buddhist era (year + 543)
```

Errors: `endDate ต้องไม่มาก่อน startDate` · `จำนวนเงินต้องมากกว่า 0` · `จำนวนงวดเกินขีดจำกัด (600 งวด)` · `startDate ไม่ถูกต้อง (YYYY-MM-DD)` · `endDate ไม่ถูกต้อง (YYYY-MM-DD)`.

**Golden vectors (must be unit tests)** — 2026-01-15 … 2026-04-10, total 10,000.00

| Period | Days | DAILY | MONTHLY |
|---|---|---|---|
| 01/2569 | 17 | 1,976.74 | 1,902.99 |
| 02/2569 | 28 | 3,255.81 | 3,470.15 |
| 03/2569 | 31 | 3,604.65 | 3,470.15 |
| 04/2569 | 10 | 1,162.80 | 1,156.71 |

### 3.1 Re-scheduling when some periods were already recognised (end date changed)

Input: recognised count `k`, recognised sum `R`.

```text
P = schedule(new range, new total)
if k ≤ 0 → P
k = min(k, len(P)); diff = ΣP[1..k] − R
if k == len(P) → P
carry = diff; balance = total − R
for i in k+1..n:
   amt = P[i]
   if carry > 0: amt += carry; carry = 0
   else if carry < 0: d = min(amt, −carry); amt −= d; carry += d
   if i == n: amt = balance
   balance −= amt
```
Only open periods (k+1..n) are replaced in the database. Vector: DAILY example above, period 1 recognised as 2,000.00 → periods 2–4 = 3,232.55 / 3,604.65 / 1,162.80 (Σ 8,000.00).

### 3.2 Re-scheduling when the end date did **not** change (amount or start date changed)

`remaining = new_total − Σrecognised`; if negative → `ยอดเงินใหม่ต้องไม่น้อยกว่ายอดที่รับรู้ไปแล้ว`.
Spread `remaining` **equally** over the open months (round2, last takes remainder). If there is no open month and remaining > 0 → `ไม่มีงวดที่ยังไม่รับรู้ให้เกลี่ยยอดคงเหลือ`.

### 3.3 Manual detail lines

If the client sends lines, they are used as they are (amount > 0, ≤ 999,999,999.99, month 1–12); `total = Σ lines`; `remaining_i = total − Σ 1..i`. Messages: `รายการที่ {n} จำนวนเงินต้องมากกว่า 0`, `รายการที่ {n} จำนวนเงินเกินขีดจำกัด`, `รายการที่ {n} เดือนงวดไม่ถูกต้อง`.

---

## 4. Create

### 4.1 Validation order

1. user present · project > 0 and in the user's project scope (`ไม่มีสิทธิ์เข้าถึงโครงการนี้`)
2. start and end date present → else `ต้องระบุวันที่ตามสัญญา (เริ่มต้น/สิ้นสุด)`
3. amount > 0 → else `จำนวนเงินต้องมากกว่า 0`
4. GL amortise debit and credit present → else `ต้องระบุ GL Amortize Debit และ Credit`
5. side creatable → else `cardTypeId ไม่สามารถใช้สร้างเอกสารใหม่ได้ (ใช้สำหรับ data migration เท่านั้น)` (default side = AR_INVOICE)
6. vendor **xor** customer → else `ระบุได้เพียง vendorId หรือ customerId อย่างใดอย่างหนึ่ง` (both may be empty)
7. GL period of **today** exists and is open for the project → `ไม่พบงวดบัญชีสำหรับวันที่ปัจจุบัน` / `งวดบัญชีปิดแล้ว`
8. card type, debit, credit accounts exist in month-end config → `ไม่พบผังบัญชีประเภท Card ในการตั้งค่าปิดงวด (coaId ไม่ถูกต้อง)`, `ไม่พบบัญชี GL Amortize Debit ในการตั้งค่าปิดงวด`, `ไม่พบบัญชี GL Amortize Credit ในการตั้งค่าปิดงวด`
9. vendor / customer active → `ไม่พบผู้จำหน่าย (vendorId ไม่ถูกต้องหรือไม่ active)` / `ไม่พบลูกค้า (customerId ไม่ถูกต้องหรือไม่ active)`
10. when a source document (JV id) is given: it must exist (`ไม่พบเอกสารต้นทาง (docReferId ไม่ถูกต้อง)`); side is derived from the JV document type (AR→1, AP→2); vendor/customer are copied from it.

Accounts (code + name), vendor name and customer name are **snapshotted** and never change afterwards.

### 4.2 Writes (one transaction)

1. Document number from profile `RECURRING` with posting date = today.
2. Header `DRAFT`, all periods `DRAFT` with `description = "{docNumber} {account name} {period month} {period year}"`.
3. Mark the *matching* source JV lines cleared: lines of the source JV, not yet cleared, whose account belongs to this card type's config.
   If **0** rows matched → roll back with 422: if such lines exist but are already cleared → "source item already used", otherwise → "card type does not match the source document".
4. Audit `CREATE`.
5. Post the **initial entry** (see §5), store `initial_jv_id` and `initial_jv_doc_no = doc number of the card`.

Auto description when empty: `"{Thai part of account name before '/'} (dd/MM/yyyy - dd/MM/yyyy)"` in Buddhist era.

---

## 5. Journal entries (GL engine `PostManual`, see spec 28)

Common: `doc_no_type = JV`, `gl_type = RECURRING`, `ref_module = JV`, legs are ready-made (not resolved through GL config), idempotency is **not** by reference (one card has many JVs).

| Entry | Profile / doc no | Posting date | Debit | Credit | Reference |
|---|---|---|---|---|---|
| Initial | `RECURRING` (same number as the card) | today | CREDIT account = total | DEBIT account = current-year part; DEBIT_NEXT account = next-year part (omitted when 0 or not configured) | the source document (or a deterministic UUIDv5 `initial:{card_id}` when there is none) |
| Periodic | `RECOGNIZE_CARD` | see §6 | DEBIT account = period amount | CREDIT account = period amount | the card id / card number |
| Cancel | cancel profile (`CardRecurringCancelDocNoCode`) | user date | DEBIT account = current part; DEBIT_NEXT = next-year part | CREDIT account = cancelled total | the card id / card number |

Leg description: period/card description, or defaults `คู่บัญชีตั้งต้น Card Recurring {no}`, `รับรู้ Card Recurring {no}`, `ยกเลิกการ์ด Card Recurring {no}`.

**Current/next-year split** — only when the config has `DEBIT_NEXT`: current = Σ amounts of periods with `period_year ≤ BE year of the posting date` (capped at total); next = total − current. Legs with 0 are not posted.

**Cancel split** — next-year part to give back = `min(Σ cancelled periods whose year > BE year of the initial posting date, Σ credits really posted on DEBIT_NEXT in the initial JV, cancelled total)`. If the initial JV has no DEBIT_NEXT leg → 0.

---

## 6. Recognition

Who: permission `card-recurring:post_gl` (Accounting Manager and roles that hold it). Others → 403.

### 6.1 Manual batch

Input: mode `include` (ids, by card or by period) or `all` (filters, project ids mandatory) minus excluded ids; recognise date; dry-run flag (preview).

1. Recognise date month must not be after the current month → `ไม่สามารถรับรู้รายได้ล่วงหน้าได้`.
2. Due = periods whose `year*100+month ≤` recognise date's month (manual includes the current month).
3. Nothing due → `ไม่พบงวดที่ถึงกำหนดรับรู้`; more than 500 → `เลือกรายการเกินจำนวนสูงสุด 500 รายการ`; unknown ids → `บางรายการไม่พบในระบบ`.
4. Result is **per card** (partial success). Per-card failures: not all DRAFT → `มีงวดที่ไม่ใช่สถานะรอรับรู้ (DRAFT)`; no GL period → `ไม่พบงวดบัญชีสำหรับวันที่รับรู้`; locked → `งวดบัญชีปิดแล้ว`.
   Skipped cards report a reason: `การ์ดถูกยกเลิกแล้ว`, `รับรู้ครบทุกงวดแล้ว`, `ไม่มีงวดที่ถึงกำหนดรับรู้`, `งวดที่เลือกยังไม่ถึงกำหนดรับรู้`.
5. Posting date per period = last day of the period month; if that GL period is closed (or has no row), roll forward to the **last day of the next open GL period**; if none → that card fails.
6. One JV per period, oldest first so running numbers are chronological. In the same transaction: period → RECOGNIZED with `recognized_at = posting date`, `recognized_by`, `ref_jv_id`, `ref_jv_doc_no`, `posted_at = now`; audit `RECOGNIZE`; header → RECOGNIZED when all periods are.

### 6.2 Automatic job

| Job | Schedule (Asia/Bangkok, configurable) | Cards |
|---|---|---|
| `CARD_RECURRING_AUTO_RECOGNIZE_AP_NON_JURISTIC` | `0 22 3 * *` | AP, project status ≠ juristic (status 4) |
| `CARD_RECURRING_AUTO_RECOGNIZE_AR` | `0 22 4 * *` | AR, juristic and non-juristic |
| `CARD_RECURRING_AUTO_RECOGNIZE_AP_JURISTIC` | `0 22 7 * *` | AP, project status = juristic |
| `CARD_RECURRING_AUTO_RECOGNIZE_ALL` | manual trigger | everything, optional project filter and "until period" |

- Candidate periods: not deleted/cancelled/recognised, card has both dates, **today is between start and end**, `period < current month` (or ≤ the requested until-period).
- Acting user = system user; missing → abort the whole run.
- Per card: resolve posting date as in §6.1 (5). Failure kinds: `PERIOD_CLOSED` (business, does not trigger a retry) and `ERROR` (system). One card failing never affects others.
- Attempts: up to 3 (wait 1 min, then 5 min) while the attempt status is ERROR. Already recognised periods are never picked again, so retry is safe. Each attempt writes one `job_execution` row with JSON summary (attempt, combos, recognisedCards, recognisedTotal, periodClosedCount, errorCount, failures ≤ 200).
- After the last attempt: if there are failures or status ERROR → in-app notification to Accounting, Senior Accounting and Accounting Manager users, with an Excel attachment of failed projects (`CardRecurring_AutoRecognize_Failed_{job}_{yyyyMMdd_HHmm}.xlsx`). Subject `Notification : แจ้งเตือนโครงการที่ไม่สามารถ Auto รับรู้การ์ดได้`, body `แจ้งเตือนโครงการที่ไม่สามารถ Auto รับรู้การ์ดได้ ตามไฟล์แนบ`. Full success or nothing due → no notification.

---

## 7. Update (DRAFT only)

- Status ≠ DRAFT → `ห้ามแก้ไขเอกสารที่รับรู้แล้ว`. GL period of today must be open. Optimistic lock on `row_version`.
- Changeable: side (creatable only), description, source doc, dates, card type, amortise pair, vendor/customer, amount, detail lines.
- Explicit lines → replace open periods and total. Otherwise if dates or amount changed → §3.1 when the **end date** changed and some periods are recognised, else §3.2. If neither changed → no schedule change.
- When the source is a PO and the dates changed, the update transaction writes `CardRecurringDatesChanged{card_recurring_id, ref_module, ref_doc_id, start_date, end_date}` to ledger's outbox (topic `ledger.card-recurring.v1`); payable's consumer sets `purchase_order.card_recurring_start/end` when they differ (legacy gl-service updated `trans_purchase_order` in the same transaction; v2 is eventually consistent, deviation B-17).
- `preview-schedule` returns the new initial and periodic entries without writing.

## 8. Delete

Soft delete, DRAFT only (`ห้ามลบเอกสารที่รับรู้แล้ว`), audit `DELETE`.

## 9. Cancel (batch, ≤ 500, partial success)

Permission `card-recurring:cancel`. Input: ids/all, posting date, reason.

1. If the card has recognised periods, posting date ≥ last day of the latest recognised period, else `วันที่บันทึกบัญชีที่ยกเลิกต้องไม่ต่ำกว่างวดที่รับรู้ล่าสุด ({date})`.
2. GL period for posting date exists and is open.
3. Cancellable = Σ of periods **not recognised** with `period ≥ posting month`. Negative → `ยอดยกเลิกไม่ถูกต้อง`. If > 0 → post the cancel entry (§5).
4. Those periods → CANCELLED (`cancelled_at/by`), header → CANCELLED with `cancelled_posting_date = last day of posting month`, `cancel_jv_id`, `cancel_jv_doc_no`. Recognised periods stay.
5. Only when **nothing** was recognised: un-clear the source JV lines that belong to the card type.
6. Audit `CANCEL_RECOGNIZE` with reason.

`cancel-check` returns `{canCancel, hasInvoice, hasPartialPayment, message, minPostingDate}`.

## 10. Automatic cards from source documents (triggered by `receivable` and `payable`)

Transport (`spec/15 §6`): `UpsertFromSource` and `CancelBySource` are use cases run by ledger's Kafka consumer `ledger.card-recurring` on `InvoicePosted` / `PurchaseOrderPosted` (when `card_recurring` is set) and `InvoiceCancelled` / `PurchaseOrderCancelled`; the acting user is the envelope's `actor_id`. `CheckBySource` stays a synchronous gRPC call because the source service needs the answer before it commits a cancel/edit. A result of `SKIPPED` is a normal outcome (audit row, no dead letter). A permanent failure: invoice source → dead letter + operator alert only (legacy logged the error, users saw nothing); PO source → dead letter + notification `CARD_SYNC_FAIL` to the acting user with the legacy warning text (`spec/24 §4.1`, deviation B-16).

| Call | When | Behaviour |
|---|---|---|
| `UpsertFromSource` | after the source document posted GL (invoice: draft-created, common-fee/water items with project collection period ≥ 2 months, `spec/20 §2`; PO: header card dates at ACC-APPROVE or after an edit, `spec/24 §4.1`) — Kafka | no card → create; card exists → update; returns `CREATED / UPDATED / SKIPPED` + reason |
| `CheckBySource` | before cancelling / editing the source — gRPC | tells whether the source may be cancelled |
| `CancelBySource` | after the source was cancelled — Kafka | cancels remaining periods |

Rules

- The source JV is looked up by `(ref_module, ref_doc_id)`; not found → `ไม่พบ JV ของเอกสารต้นทาง (เอกสารยังไม่ post GL)`; reversed → `เอกสารต้นทางถูกยกเลิกแล้ว ไม่สามารถตั้ง/แก้ไขการ์ดได้`.
- Skip reasons: `SOURCE_JV_NOT_ELIGIBLE`, `COA_NOT_IN_MONTHEND_CONFIG`, `NO_COA`, `ZERO_AMOUNT`, `NO_CHANGE`, `NO_CARD_ITEM` (card exists but no line is a card type any more → caller must cancel it), `NO_CARD`.
- With line items (PO): first line whose account resolves decides the card type; amount = Σ lines resolving to the same target. Without items: the JV main line decides, falling back to the other open lines.
- Amount priority: explicit amount → Σ card lines → JV main line.
- When the card type or the configured accounts changed → the card's accounts are updated too.
- `CheckBySource`: no card or nothing recognised → allowed. Recognised and caller is **not** accounting → `เอกสารนี้ตั้งการ์ด {no} และมีการรับรู้แล้ว กรุณาให้ฝ่ายบัญชียกเลิกการรับรู้ที่การ์ดก่อน`. Accounting may force, but the posting date must be ≥ the last recognised period, else `ไม่สามารถยกเลิกตั้งเบิกได้ เนื่องจาก Card Recurring ถูกบันทึกรับรู้แล้ว กรุณายกเลิก card recurring {no} ก่อน` (the UI renders the number as a link to the card).
- `CancelBySource`: not recognised → cancels all periods from the card's first month. Forced by accounting → cancels from the month after the last recognised period; recognised periods stay.
- Every call writes an audit row (`INVOICE_AUTO_CREATE|UPDATE|CANCEL`, `PO_AUTO_CREATE|UPDATE|CANCEL`) with action = result or `FAILED`. Audit failure never fails the call. Acting user = caller, or the system user.

## 11. Screens and queries

- **List** `/gl/card-recurring`: filters project (multi), search type `card|ar|ap` with number range, side, status, vendor, customer, account, bank account range; sort by doc number, reference, total, remaining, side, vendor, customer, payee, status, dates. Columns: เลขที่การ์ด, เลขที่อ้างอิง, ประเภท, ลูกบ้าน/ผู้จำหน่าย, ยอดรวม, คงเหลือ, สถานะ, วันเริ่ม–สิ้นสุด. Actions: create, recognise (with preview), cancel, print, export ≤ 10,000 rows.
- **Create/edit form**: project → source document picker (INV/PO JVs of the project having at least one uncleared line that is a usable card type; excludes cancelled/deleted sources) → card type, debit/credit accounts auto-filled → dates, amount → live preview of initial and periodic entries.
- **Detail**: header, period table (status, JV number link), initial entry, periodic entries, audit trail.
- **Print**: PDF of header and all non-deleted periods.

## 12. Differences between legacy PRD and code (code is implemented)

| Topic | PRD | Code (implemented) |
|---|---|---|
| Max detail lines | 50 always | auto schedule up to 600 months, manual lines 50 |
| Batch recognise atomicity | all-or-nothing | per-card partial success |
| JV per document | one per document | one per period |
| Cancel | reverts to DRAFT | card becomes CANCELLED, recognised periods remain |
| Roles | BOC Supervisor, Accounting Manager | permission keys on `card-recurring` |

## 13. Acceptance tests (minimum)

1. Golden vectors §3, §3.1 (unit, decimal-exact).
2. Create from an invoice JV → card + initial JV balanced, source line cleared; creating again from the same line → 422.
3. Config with DEBIT_NEXT, card spanning two years → three legs; cancel gives the next-year part back to the same account.
4. Recognise two past periods while month of the first is closed → first JV rolls to last day of next open period, numbers ascending.
5. Recognise future month → `ไม่สามารถรับรู้รายได้ล่วงหน้าได้`.
6. Cancel with posting date before last recognised → error; with valid date → only open periods cancelled, cancel JV = Σ open.
7. Auto job: one card with closed periods, one OK → 1 recognised, 1 failure `PERIOD_CLOSED`, notification with Excel, no retry.
8. Non-accounting user cancels an invoice whose card has recognised periods → blocked with the Thai message.
9. Concurrent recognise of the same card → exactly one JV per period (row lock on card).
