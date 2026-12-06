# 22 — AR: Receipts, advance receipts, payment differences, cancellation, auto-clear

> **สรุป (TH):** ใบเสร็จ 3 แบบ (อ้างอิงใบแจ้งหนี้ / ไม่อ้างอิง / รับล่วงหน้า), หักรับล่วงหน้า, ส่วนต่างเงินขาด-เกิน,
> ช่องทางชำระ 5 แบบ, การลงบัญชีและการผ่านรายการอัตโนมัติ (mPay, โอน/เช็ค/บัตร, โอนข้ามเดือน) และการยกเลิก
> (ข้ามเดือนต้องให้บัญชีอนุมัติ) ทำเหมือนเดิมทุกกติกา

Owner: `receivable` (auto-clear legs posted by `ledger`). Legacy: `scaffold/docs/01-modules/transaction/receipt/prd.md`, `receipt-service/internal/core/services/*` (incl. `receipt_rbac.go`), `gl-service` auto-clear (`auto_clear_decide_impl.go`, `auto_clear_impl.go`), UI `web/backoffice/src/app/ar/receipt/**`.

## 1. Enumerations
Receipt status: 1 PAID (สำเร็จ), 2 CANCELLED (ยกเลิก), 3 PENDING_CANCEL (รออนุมัติยกเลิก).
Receipt type: 1 อ้างอิงใบแจ้งหนี้, 2 ไม่อ้างอิงใบแจ้งหนี้, 3 รับล่วงหน้า.
Payment method: 1 โอน, 2 เช็ค, 3 บัตรเครดิต, 4 เงินสด, 7 mPay.
Difference kinds: `OVER_SHORT` (เงินขาด/เกิน), `REFUND` (คืนเงิน), `ADVANCE` (เก็บเป็นรับล่วงหน้า).

## 2. Amount rules
- Type 1: pay amounts are VAT-inclusive per invoice line; Type 2/3: VAT extracted `amount × 7 / 107` (rate from parameter).
- WHT base = pay − VAT when the COA is flagged "WHT before VAT", else pay; receipt WHT rate default 3 % (parameter).
- `net_payable = subtotal + vat − wht − discount − advance_deduction (+ card fee when fee type = 2 charge customer)`.
- Advance deduction: up to **3** advance accounts (each unique); total ≤ amount due; requires `customer_id`; unit optional (NULL unit matches).
- Payment lines required when net > 0; several lines allowed (transfer + cheque …) with bank account (project receiving accounts), date/time, cheque no/bank, card last 4.
- Difference `raw = paid − net`:
  - `|raw| ≤ 0.01` → no difference lines allowed.
  - short (`raw < 0`): only `OVER_SHORT`, `|raw| ≤ 10.00`.
  - over (`raw > 0`): `OVER_SHORT` ≤ 10.00; `REFUND` only if > 100.00; `ADVANCE` any amount (needs project COA); up to **2** ADVANCE lines.
  - Σ difference lines = `|raw|`.
- Card fee: type 1 absorbed by project; type 2 charged to customer (added to bank amount, Cr `CREDIT_CARD_FEE`).

## 3. Validation by type
- Type 1: invoices must be in status 2/3/5; invoice `prosecute_status_id = 1` → blocked `ไม่สามารถออกใบเสร็จรับเงินได้: ใบแจ้งหนี้ %s อยู่ระหว่างฟ้องร้อง`; `= 2` → allowed only when the user's active role holds **`receipt:approval`** (code: `HasReceiptPermission(..., approval)`), otherwise `ไม่สามารถออกใบเสร็จรับเงินได้: ใบแจ้งหนี้ %s ฟ้องร้องเสร็จสิ้น — เฉพาะเจ้าหน้าที่บัญชีเท่านั้นที่สามารถดำเนินการได้`; a "special" invoice (receipt date before the invoice posting date) cannot be mixed with normal invoices in one receipt.
- Type 2: an income type that has receivables (AR invoices) may not be received without reference.
- Type 3: only COA flagged advance-able (`is_ac`).
- Receipt date / posting date in open AR + GL periods.
- Concurrency: advisory lock per `(project, customer, advance account type)` around advance deduction; invoice rows locked `FOR UPDATE` in id order.

## 4. Posting (document type RECEIPT via `spec/28`)
- Dr bank (per receiving bank COA; last line takes rounding remainder) = total paid; Dr WHT; Dr DISCOUNT; Dr ADVANCE used (same COA as the original Cr); Cr FEE (card fee type 2); Cr RETURN (refund); Cr new advance (difference ADVANCE); OVER_SHORT Cr when over / Dr when short using `OVERPAY_VAT` or `OVERPAY_NONVAT` by project VAT; income legs through GL config.
- Receipt before the invoice exists ("pre-invoice receipt"): Cr advance received (`coa_advance_id`, else `coa_id`) + Cr VAT param.
- Parameters (module `RECEIPT_GL`, keys exactly as legacy `receipt-service/internal/core/domain/gl.go`): `VAT`, `WHT`, `DISCOUNT`, `OVERPAY_VAT`, `OVERPAY_NONVAT`, `PENDING_TRANSFER_VAT`, `PENDING_TRANSFER_NONVAT`, `CREDIT_CARD_FEE`, `RETURN`, `ADVANCE`, `REVENUE_VAT` (legacy hard-coded COA 2773 before this parameter existed).
- GL posting date = first payment date; **cross-month transfer** (transfer date in an earlier month than the receipt) → posting date = today.
- On create: invoice paid amounts and statuses updated (4 when settled, else 3), advance usages created, advance balances created from ADVANCE differences/type 3.

### 4.1 Auto-clear (ledger, called through the posting protocol right after the receipt posting)
| Case | Doc | Posting date |
|---|---|---|
| mPay | 60 | payment date + 1 working day |
| transfer (same month) / cheque | 61 (auto) | payment date |
| credit card | 61 | receipt date |
| cross-month transfer (payment date's month/year ≠ the current month/year) | 62 (pending transfer) | today; consumes **one** pending-transfer deposit (rule below); Dr pending-transfer COA (param `RECEIPT_GL` by project VAT) |

Cross-month deposit choice (legacy `gl-service` `decideAutoClear` + `allocateExactMatch` + `FindPendingTransferDeposits`, code at `d9f3f4d` 2026-12-04 — **not FIFO**): candidates are pending-transfer JVs of the project, not deleted, not reversed, whose `transfer_at` equals the payment date-time **exactly** (wall-clock, to the second), whose balance leg is the receiving bank account's balance COA, with a deposit leg not cleared and remaining amount > 0, ordered by JV creation time then line id. (1) The first candidate whose remaining amount **equals** the receipt amount (2 dp) is used in full; (2) otherwise the first candidate flagged `is_cross_bank` (ยอดยกมาก่อนบริหาร / cross bank, set when the pending-transfer JV was created, `spec/30 §3`) with remaining ≥ the receipt amount is used **partially** for the receipt amount (it stays open for later receipts); never several deposits. No candidate → the receipt is rejected with `ไม่สามารถสร้างใบเสร็จได้ เพราะไม่มีเงินโอนรอตรวจสอบที่ตรงกับวันที่โอนและยอดเงิน`. When a deposit becomes fully used, the balance (debit) leg of the same pending-transfer JV is stamped cleared with the same clear id, so neither leg shows in open items; reversing the clearing JV restores both (legacy `clearPendingTransferBankLegsTx`, `833fdbb`). Cheque and credit card never look for deposits.
Legs: Cr incoming (receipt bank leg), Dr balance account via month-end config. Open items stamped cleared. Reverse = doc 63. (Document numbers 60–63 are code-verified in `gl-service/internal/core/services/auto_clear_decide_impl.go`; their profile code names come from the legacy `mas_doc_no_profile` export, `spec/07 §3`.) The receipt is rejected if auto-clear validation fails (validate before create).

## 5. Cancel (FR-9)
- Requires `receipt:cancel` or `receipt:approval`; status must be 1; if an advance created by this receipt has been used → blocked.
- Holder of `approval` → cancels immediately, **except** cross-month (cancel date month ≠ receipt date month, or ≠ any transfer date month) when the active role is not in the accounting group → request (status 3), notify RMs; cross-month requests are approved/rejected **only by accounting roles**.
- Finalise: status 2; revert invoice paid amounts (status recomputed: OVERDUE if due < today, else WAITING/PARTIAL); reverse advance usages and created advances; history `CANCEL` / `CANCEL_APPROVE` + cancel document number (profile `CANCEL_REC` 6); reversal posting; reverse auto-clear (tolerate "not found"; pre-invoice receipts also reverse the advance-clear JV).
- Imported advance receipts cannot be cancelled with this flow; they are corrected with **§5.1**.

### 5.1 Imported advance balances (legacy `receipt-service /advance-import/*`, `advance_import_impl.go`, `advance_balance_import_repository.go`)
- Import (from `spec/23 §2`) creates a **payment-free** advance receipt + advance balance per group, with an idempotency key, no payment lines and **no GL posting** (opening balances come from the GL migration). Validation: receipt code ≤ 50 chars, customer name ≤ 500, receipt date `YYYY-MM-DD`, items with unique source Excel row (≥ 2), project COA, description, amount > 0 with 2 dp.
- Duplicate check before import: existing advance receipt codes in the project are returned to the user.
- **Correct an imported advance** (permission `receipt:approval`, reason required, action `VOID` or `ADJUST`): `ADJUST` sets a new item amount (> 0, 2 dp) that must be ≥ the amount already consumed (`ยอดแก้ไขต้องไม่น้อยกว่ายอดที่ถูกนำไปใช้แล้ว`), balance = new amount − consumed; `VOID` cancels the imported receipt (status 2) — rejected when already void (`ยอดรับล่วงหน้านำเข้าถูกยกเลิกแล้ว`); the usage history must reconcile with the balance before any change (else refuse). Lock order: advance account lock before row locks (same as normal deduction).

## 6. Other functions
- List with tabs by status, filters (project, receipt no range, date range, customer, unit, payment method, type), export ≤ 10,000.
- Print (FR-10): ≤ 50 receipts per request; original + copy; company header — low-rise non-juristic AP projects print as `บริษัท สมาร์ทเซอร์วิส แอนด์ แมเนจเม้นท์ จำกัด (สำนักงานใหญ่)` (v2: configurable "issuer for non-juristic projects" in parameters, default this text).
- "Refresh customers" loads current unit owners.
- Legacy Smart World endpoints (`/sw/post-receipt`, `/sw/post-receipt/publish`, `/:id/resend-sw`) — receipts pushed **in** from the Smart World app and re-sent to it — are **cut**; residents' online payments arrive through phase-2 QR payment + statement matching (`spec/40 P2-2`) or the resident portal slip upload (`P2-8`); until then staff record receipts here.
- Audit log of every change (FR-12).

## 7. Permissions
`receipt:view|create|cancel|approval|reject|print|send_mail|export|preview_gl`.

## 8. Acceptance tests
1. Net 1,000.00, paid 1,005.00 → OVER_SHORT 5.00 allowed; paid 1,150.00 → REFUND 150 allowed, ADVANCE 150 allowed, OVER_SHORT 150 rejected.
2. Paid 995 (short 5) with OVER_SHORT → ok; short 15 → rejected.
3. Advance deduction from 4 accounts → rejected.
4. Transfer dated 2026-10-28 10:15:00, receipt in November: pending deposits 500.00 and 1,000.00 at that exact time and bank → a 1,000.00 receipt uses the 1,000.00 deposit in full (doc 62, posting today) and both legs of that JV leave the open-item list; a 300.00 receipt with only a non-cross-bank 500.00 deposit → rejected with the exact message; with a cross-bank 500.00 deposit → 300.00 used, 200.00 still open; transfer time differing by one second → no candidate.
5. OnsiteAdmin cancels a cross-month receipt → status 3; Accounting approves → status 2, invoices back to OVERDUE/WAITING correctly, reversal + doc 63.
6. Concurrent receipts using the same advance account → no negative balance.
7. Invoice with prosecute status 2: user without `receipt:approval` → blocked with the exact message; user with it → allowed.
8. Imported advance with 1,000.00 of which 400.00 consumed: ADJUST to 300.00 → rejected; ADJUST to 500.00 → balance 100.00; VOID twice → second rejected.
