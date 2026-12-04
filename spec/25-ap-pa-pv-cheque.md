# 25 — AP: Payment approval (PA), Payment voucher (PV), cheque register & cheques

> **สรุป (TH):** PA รวม PO ของผู้จำหน่ายเดียวกันเพื่ออนุมัติจ่าย → อนุมัติแล้วสร้าง PV ร่าง → การเงินยืนยันจ่าย (โอน/เช็ค/จ่ายตรง)
> ลงบัญชี PV, ใช้เช็คจากทะเบียนเช็ค, ผ่านรายการเช็คขึ้นเงิน, ยกเลิก PV แล้วเช็คเป็น VOIDED — ทำตามโค้ดเดิม

Owner: `payable` (cheque register UI sits under the GL menu but data is owned here because PV and cheque change together). Legacy: `accounts-payable-service/internal/core/services/{pa,payment_voucher,cheque*}*.go`, `gl-service` cheque register (`cheque_register_impl.go`, repository), PRDs `scaffold/docs/01-modules/GL/cheque-register`, `transaction/account-payment`, `scaffold/pv-flow.md`, UI `web/backoffice/src/app/ap/{pa,pv}/**`, `app/gl/cheque*`.

## 1. PA (Payment Approval)
- Status: `SUBMIT` (created) → `APPROVE` | `REJECT`; `APPROVE` → `CANCEL`. Editable only in SUBMIT. Types: `PO`, `DIRECT_PO`; create modes `PURCHASE_ORDER`, `DIRECT_BILLING`.
- Create: every PO of the PA has the same project and vendor, status ACC-APPROVE, not already in another PA; `net = total_after_vat − WHT − retention ≥ 0`; deductions WHT / RETENTION / ADJUSTMENT; several POs → adjustment not allowed (`PA_MULTI_PO_ADJUSTMENT_NOT_ALLOWED`); POs from petty cash/advance → deductions restricted (`PA_PO_DEDUCTION_RESTRICTED`); direct PO → no adjustment/retention; `is_wht = print certificate || WHT > 0`.
- Approve (transaction, PA locked): normal PA amounts must equal its POs (`PA_PURCHASE_ORDER_AMOUNT_MISMATCH`); PO → SUBMIT_PA, direct PO → PA_APPROVE, advance → PA_ISSUED, petty cash → PA_APPROVE (9); history; create **PV DRAFT** (no number yet) with `net = total_after_vat − WHT + CN/DN − retention`.
- Reject (reason): PA REJECT; release POs (back to ACC-APPROVE) / direct PO.
- Cancel (APPROVE only, reason): DRAFT PV soft-deleted; PAID PV → `PA_CANNOT_CANCEL_WITH_PAID_PV`; advance/PO/direct PO reverted; history CANCEL. Editing deductions syncs the source PO and refreshes its GL (re-post with version + 1).
- "รอดำเนินการ" tab merges PA + eligible PO + direct PO for the Finance user.
- Business error catalogue: extract all `businessError("CODE", "ข้อความ")` pairs from the legacy AP core (`grep -rhoE 'businessError\("[A-Z_]+", "[^"]+"' accounts-payable-service/internal/core`) into `services/payable/internal/entity/messages.go` unchanged.

## 2. PV (Payment Voucher)
- Status: 1 DRAFT, 2 PAID (history ACTIVE), 3 CANCEL; history `POSTED` when a cheque is encashed. Methods: 1 TRANSFER, 2 CHEQUE, 8 DIRECT.
- One active PV per PA; PV number empty until confirm.
- **Confirm** (Finance, `pv:approval`): PV DRAFT and PA APPROVE; TRANSFER requires the vendor's primary bank account (bank, account no, bank service type) — snapshot it; `payment_date = posting_date = transfer date or cheque date`; number profile `PV` (12) by payment date; WHT certificate number profile `WHT` (21) when `is_wht`; GL validated before writes. Transaction: lock PA and PV (`FOR NO KEY UPDATE`), PO → SUBMIT-PV with remark `Approve from PV {code}`, **reserve cheque** (status USED, PV id, date, amount, payee), PV → PAID, petty cash → PV_APPROVE, advance PA_ISSUED → PAID → PENDING_CLEAR (2 histories), direct PO PA_APPROVE → PV_APPROVE, GL prepare (one JV per PV, profile `PV_POSTGL` 13, JV number = PV code). Failure releases the cheque.
- **GL legs**: per source line Dr accrued payable (credit COA of the item's GL config) = total after VAT; Cr bank COA = net; Cr WHT (param `PV/WHT`); Cr guarantee (param `PV/GUARANTEE`) = retention. Petty-cash source uses param `PC/COA_ID`; direct PO uses its own COA. Group by PO item, allocate by weight, last takes remainder. **Management fee** (COA param `PO/MANAGEMENT_FEE`) in AP low-rise VAT non-juristic projects uses the juristic amount only, without WHT/retention legs.
- **Cancel** (reason; cancel posting date required when PAID): PO status rolled back; a cancelled non-draft PV creates a replacement DRAFT (`replaced_pv_id`) when no other PV exists and the PA is approved; reversal posting profile `CANCEL_PV` 26; **cheque becomes VOIDED (4)** with the reason (code behaviour; the PRD said "returned to available" — see conflicts list).
- **Cheque encashment** (Finance to-do "เช็ครอขึ้นเงิน"): PAID + CHEQUE + not posted → POST with accounting date, batch all-or-nothing, optimistic version check (409 on conflict); confirmation dialog shows count + total + remark.
- Bulk send / export ≤ 100: creditor remittance advice (same vendor), WHT certificate; per-item error list. Delivery = vendor inbox is not available (vendors have no login) → v2 generates the PDFs into Finance's inbox for printing/hand-over, plus SMTP email to the vendor when SMTP is enabled.
- Printed documents (`spec/34`): PV voucher, WHT certificate 50 ทวิ (4 copies), creditor report, cheque print layouts for 9 banks.

## 3. Cheque register (ทะเบียนเช็คจ่ายเงิน) and cheque items
- Register (lot): `lot_number = {projectCode}-{NNN}` (v2: allocated with a per-project counter row locked in the transaction, not `count(*)+1`), project, bank account (must be an eligible **pay** account of the project), cheque book no, start no, end no (digits only — `กรุณากรอกเฉพาะตัวเลข`; end ≥ start — `เลขที่เช็คสิ้นสุดต้องมากกว่าหรือเท่ากับเลขที่เช็คเริ่มต้น`; count = end − start + 1 ≥ 1 — `จำนวนเช็คไม่ถูกต้อง`), purchase date (`วันที่ซื้อสมุดเช็คไม่ถูกต้อง`), active flag.
- Ranges must not overlap within the same bank account → `409 CHEQUE_RANGE_OVERLAP` + `conflictLotNumber`.
- Items generated for the range: status 1 AVAILABLE, 2 USED, 3 CANCELLED, 4 VOIDED.
- Identity fields (project, bank account, start, end) immutable once any item is not AVAILABLE (`CHEQUE_REGISTER_IMMUTABLE_FIELDS`); range change replaces only AVAILABLE items.
- Deactivate → all AVAILABLE items become CANCELLED with cancel reason `ปิดการใช้งาน Lot` (idempotent; warning dialog).
- Lots are **never deleted** (legacy has no delete endpoint; an earlier draft of this spec said "delete only when unused" — not in code). Duplicate lot number → `CHEQUE_REGISTER_LOT_NUMBER_DUPLICATE`; duplicate cheque item → `CHEQUE_ITEM_DUPLICATE`; permission messages `ไม่มีสิทธิ์ดูข้อมูลทะเบียนเช็ค`, `ไม่มีสิทธิ์เพิ่มข้อมูลทะเบียนเช็ค`, `ไม่มีสิทธิ์แก้ไขข้อมูลทะเบียนเช็ค`, `ไม่มีสิทธิ์เข้าถึงโครงการนี้`.
- Next cheque for a bank account = lowest AVAILABLE item of an active register; "accounts with available cheques" list for the PV form.
- `last_cheque_no` = max cheque no among USED/VOIDED. Remaining = AVAILABLE count. Low-stock alert when remaining < threshold (default 20) — job 19 and Finance to-do card.
- Void by PV: only status USED of the same PV → VOIDED; already VOIDED by the same PV → idempotent; else `409 CHEQUE_VOID_PV_MISMATCH`.
- List filters: lot no, bank, branch, account no, project, active; detail shows counts — available (status 1), used (2), cancelled (3 and 4 together), total — and the latest cheque no.

## 4. Acceptance tests
1. PA with POs of two vendors → rejected.
2. Approve PA → PV DRAFT exists with correct net; cancel PA while PV DRAFT → PV soft-deleted.
3. Confirm cheque PV → cheque item USED with PV id; GL balanced (Dr accrued = Cr bank + WHT + retention).
4. Cancel PAID cheque PV → cheque VOIDED, replacement DRAFT PV created, reversal JV posted.
5. Two Finance users confirm the same PV concurrently → one succeeds, other 409; only one cheque used.
6. Register range 100001–100050 then 100040–100060 on the same account → `CHEQUE_RANGE_OVERLAP` naming the first lot.
7. Encash 3 cheques where one changed concurrently → none posted (all-or-nothing), 409.
