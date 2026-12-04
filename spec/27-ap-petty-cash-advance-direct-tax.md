# 27 — AP: Petty cash, Advance payment & clearing, Direct PO, Tax transfer, WHT

> **สรุป (TH):** เงินสดย่อย (สายอนุมัติ VM/BM → RM → บัญชี, ลงบัญชี doc 37/38/39), เงินทดรองจ่าย (วงเงินตาม role / กรรมการ 300,000,
> เคลียร์ขาด-เกิน-พอดี), จ่ายตรง (Direct PO), โอนภาษีซื้อ และ WHT — กติกาตามโค้ดเดิม

Owner: `payable`. Legacy: `accounts-payable-service/internal/core/{domain,services}/{petty_cash,advance_payment*,direct_po*,tax_transfer*,wht*}*.go`, PRDs `scaffold/docs/01-modules/transaction/{petty-cash,advanced-payment}`, `GL/tax-transfer/prd.md`, notes `scaffold/docs/01-modules/transaction/petty-cash/งง.md`.

## 1. Petty cash (เงินสดย่อย)
Status: 1 DRAFT, 2 PENDING_APPROVAL, 3 VM_BM, 4 RM, 5 PM, 6 TRANSFER (accounting approved), 7 REJECT, 8 CANCEL, 9 PA_APPROVE, 10 PV_APPROVE, 11 PARTIAL_EVD, 12 EVIDENCE_SUBMIT.
- Create: project must be high-rise **or** low-rise non-VAT — else legacy English error `petty cash is allowed for high rise project only` (legacy has **no** error code; v2 adds reason code `PETTY_CASH_PROJECT_NOT_ALLOWED` and shows `เงินสดย่อยใช้ได้เฉพาะโครงการแนวสูง หรือแนวราบที่ไม่จดภาษีมูลค่าเพิ่ม` — decision C-8); no other open petty cash in the project (open = not in 6,7,8,9,10,11,12) — else legacy `some item is in pending` (v2 code `PETTY_CASH_OPEN_EXISTS`, Thai `มีเอกสารเงินสดย่อยที่ยังดำเนินการไม่เสร็จ`, C-8); number profile `PC` (15) by period; `row_version`.
- Vouchers (ใบสำคัญจ่าย) inside: code `%04d/{period}`; items: expense COA, description, amount, VAT (7 %, computed with 3 dp then rounded 2 dp half away from zero), WHT `amount × rate`, `net = with_vat − wht`; attachments PDF/PNG/JPG ≤ 10 MB uploaded first. Voucher total must not exceed the project petty-cash limit (`PETTY_CASH_LIMIT_EXCEEDED`); total net **greater than** 60 % of the limit (`IsOverSixtyPercentUsed`) → notify VM/BM/RM.
- Submit target: with rm key → 4; with vm_bm → 3; else 2. With `approval:acc` → approve by accounting immediately (post GL + create PO + PA + status 6). Approval chain notifications: 2 → VM/BM, 3 → RM, 4 → Accounting group (`PettyCashNextApproverRoles`). Reject requires reason.
- **GL**: doc 37 (profile `PC_POSTGL` 16) one per petty cash for non-WHT items (ref = petty cash); doc 38 (profile `PC_POST_WHT` 25) one per voucher with WHT (ref = voucher, vendor); legs from GL config (`GTOTAL` Dr total with VAT / Cr net, `EXVAT`, `VAT`, `EXWHT` net; WHT leg replaced by Cr param `PC/WHT`). Reverse only doc 38 with profile `REVERSE_PC_POST_WHT` 30 (doc 39). Scope options `ALL | WHT_ONLY`.
- **WHT request per voucher**: REQUESTED → APPROVED (posts doc 38) → REVERSED; only while petty cash is DRAFT or PENDING; WHT certificate (50 ทวิ) number.
- **Replenishment PO**: payee = vendor of the project's petty-cash holder; item COA from param (petty cash PO COA); amount = total net; no VAT; PO auto-approved as ACC and PA created.
- Other: duplicate, export list/detail Excel, GL PDF, WHT PDF, refresh vendor, refresh budget (limit). Job 20 alert (`spec/08`).

## 2. Advance payment (เงินทดรองจ่าย) and clearing
Status: 1 DRAFT, 2 PENDING_APPROVAL, 3 APPROVED_VM_BM, 4 APPROVED_RM, 5 PENDING_PM, 6 APPROVED_ACCOUNTING, 7 PA_ISSUED, 8 PAID, 9 CANCELLED, 10 REJECTED, 11 PENDING_CLEAR, 12 CLEAR_UNDER_REVIEW, 13 CLEAR_APPROVED.
- Payee types: `EMPLOYEE_SMART` (vendor with `ref_user_id`) or `COMMITTEE` (a customer on the project's committee; creates a vendor bridge needing tax ID + address). Payee vendor must be an individual (business type 1) — `PAYEE_NOT_INDIVIDUAL`.
- Credit: employee = max credit of the payee's roles (`role_adv_payment_credit`); create: amount ≤ limit; submit: amount ≤ limit − used (open statuses 2–8, 11, 12 of the same payee). Committee: **300,000 per project** minus used (`ADV_PAYMENT_PETTY_CASH_BUDGET_EXCEEDED`) — legacy hard-coded; v2 parameter `ADV_PAYMENT/COMMITTEE_LIMIT` default 300000.
- Create requires an open AP period today; submit requires ≥ 1 attachment and **no uncleared advance older than 45 days** for the payee (`UNCLEARED_OVER_45_DAYS`); `BUDGET_EXCEEDED` returns remaining.
- On submit: number profile `ADV_PAYMENT` 33 (prefix 51); auto-create PO (remark `ระบบ (สร้างอัตโนมัติจากเงินทดรองจ่าย)`) advanced per submitter permissions; PO status changes map back (REJECT, CANCEL, VM_BM, RM, ACC). PA approve → 7; PV confirm → 8 then 11; PA cancel → revert.
- Pending tab per highest permission: acc [4, 12], pm [5], rm [3], vm_bm [2], create [1, 11].
- **Clear**: case EQUAL / UNDER (spent less → return money) / OVER (spent more → petty cash reference document); items (project expense COA, amount > 0, paid to, description, attachments); "return all" → single item `เงินโอนรอตรวจสอบ` for the full amount; transfers (bank account, date-time, amount, slip, remark) sum = difference; number profile `CLEAR_ADV_PAYMENT` 34 (prefix 52); status 12; audit diff log.
- **Post clear GL** (accounting, status 12 only): reference docs — one → amount ≥ |diff|; many → Σ = |diff|. Legs: per item Dr config debit(item COA) amount / Cr config credit (amount − over share); over share Cr param `ADV_PAYMENT/PC`; pending transfer: Dr per transfer (bank balance COA if `is_clear_bank`, else PENDING_TRANSFER config debit) / Cr config credit pending; document type ADV, profile 34; version 2 when the bank is cleared (re-post). Status 13 + history `CLEAR_POST_GL`. Reject clear → 11 with reason. Updating transfers after approval (clear bank) re-posts.
- Alert job 22 after 30 days pending clear → RM/Director.
- Export columns: `ลำดับ, เลขที่เงินทดรองจ่าย, เลขที่เคลียร์เงินทดรองจ่าย, รายละเอียด, จำนวนเงิน, สถานะ, วันที่เบิก, ผู้รับเงิน`.

## 3. Direct PO (จ่ายตรง)
Status: DRAFT (1) → SUBMIT → PA_APPROVE → PV_APPROVE; CANCEL. Items 2…500, each one side only, > 0; Σ Dr = Σ Cr (≤ 0.001) and = price incl. VAT (0.01); WHT rate from master; attachments ≤ 10 MB PDF/PNG/JPG; `row_version` → 409. Submit posts the GL pair with number profile 7; cancel (`PATCH /direct-po/:id/cancel`, body `rowVersion` ≥ 1, `postingDate`, `reason`): posting date in open GL period, reason ≤ 500, profile 9; legacy allowed only primary roles Accounting, SeniorAccounting, AccountingManager, FinAccDirector (hard-coded `directPOCancelAuthorized`, else `ไม่มีสิทธิ์ยกเลิกเอกสาร`) → v2 permission key `direct-po:cancel` granted to exactly those roles by default; errors `DIRECT_PO_NOT_FOUND` (404), `DIRECT_PO_PROJECT_FORBIDDEN` (403), `DIRECT_PO_INVALID_CANCELLATION_DETAILS` (400), others 409. A draft that already has GL evidence needs manual handling (legacy message).

## 4. Tax transfer (โอนภาษีซื้อ)
Eligible POs: status SUBMIT-PV with VAT, `is_clear_vat = false`; permission `tax-account:create`; posting date in open GL period; the actual VAT may differ → difference leg to COA param `TAX_TRANSFER/DIFF_AMOUNT` (exactly one COA configured); JV profile 17; sets tax invoice number, tax date, cleared flag. Year selector in BE. Accounting to-do card "รายการที่รอโอนภาษี".

## 5. WHT (ภาษีหัก ณ ที่จ่าย)
WHT types master (code, name, rate, ภ.ง.ด.3 / ภ.ง.ด.53 form); certificate numbering profile 21; certificates printed 4 copies (`spec/34`); WHT report + TXT for e-filing (`spec/33` report-10).

## 6. Acceptance tests
1. Low-rise VAT project petty cash → rejected with code `PETTY_CASH_PROJECT_NOT_ALLOWED`.
2. Voucher pushing usage to 61 % of the limit → notification to VM/BM/RM.
3. Petty cash with WHT items → doc 38 per voucher + doc 37 once; reverse doc 38 → doc 39.
4. Employee advance with an uncleared advance 46 days old → submit blocked.
5. Committee advances totalling 300,000.00 in a project → next request blocked with remaining 0.00.
6. Clear UNDER with transfers not summing to the difference → validation error.
7. Direct PO with Dr ≠ Cr by 0.01 → rejected.
8. Tax transfer with VAT difference 0.50 → three legs incl. difference COA.
