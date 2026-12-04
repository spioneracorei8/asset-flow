# 24 — AP: Purchase order (ใบตั้งเบิก / PO), approvals, cancel, auto-PO, contract PO

> **สรุป (TH):** ใบตั้งเบิกเดินสายอนุมัติ VM/BM → RM → PM → บัญชี (ข้าม PM ได้ตามเงื่อนไข) บัญชีอนุมัติแล้วตั้งหนี้ (JV doc 31)
> ยกเลิกได้เฉพาะสถานะบัญชีอนุมัติ, Auto-PO จากค่าบริการ/ซ่อม (เดิมดึงจาก Site Service — v2 บันทึกในระบบ) และ PO จากงวดสัญญาจ่าย

Owner: `payable`. Legacy: `accounts-payable-service/internal/core/{domain,services}/purchase_order*`, `role_hierarchy.go`, `auto_po_job.go`, scheduler `contract_ap_purchase_order_job.go`, UI `web/backoffice/src/app/ap/purchase-order/**`, PRD `scaffold/docs/01-modules/transaction/account-payment/**`.

## 1. Status machine (codes identical to legacy)
`DRAFT` → `SUBMIT` (รออนุมัติ) → `VM/BM-APPROVE` → `RM-APPROVE` → `PM-APPROVE` → `ACC-APPROVE` (บัญชีอนุมัติ = ตั้งหนี้) → `SUBMIT_PA` → `SUBMIT-PV` → `PARTIAL_EVD` → `EVIDENCE_SUBMIT`; terminal `CANCEL`, `REJECT`.
Thai labels: reuse legacy `purchaseOrderStatusLabelMap`. Logical filter `PENDING_APPROVAL` = SUBMIT, VM/BM-APPROVE, RM-APPROVE, PM-APPROVE. History actions: SUBMIT, APPROVE, RETURN, CANCEL, EVIDENCE. Evidence types: CHEQUE_RETURN, CHEQUE_COPY, RECEIPT.

## 2. Permissions and who can do what (code-verified)
Keys: `purchase-order:create|update|submit|approval:vm_bm|approval:rm|approval:pm|approval:acc|reject|cancel|print|export|preview_gl|post_gl`.
- **Initial status on create** by the creator's highest key: `approval:acc` → `PM-APPROVE` (or `RM-APPROVE` when PM is skipped); `approval:pm` without acc → not allowed to create; `approval:rm` → `VM/BM-APPROVE`; `approval:vm_bm` → `SUBMIT`; otherwise `DRAFT`. Priority acc > pm > rm > vm_bm.
- `approval:vm_bm` counts only when the user is the project's **main responsible** (`main_resp`, `spec/04 §1.2`).
- Users with `approval:acc` lose vm_bm/rm/pm powers and approve only at the ACC step.
- **Submit**: creator with `create` and none of acc/vm_bm/rm; only from DRAFT.
- **Approve**: from DRAFT/SUBMIT: vm_bm → VM/BM-APPROVE, else rm → RM-APPROVE (RM may override the VM/BM step); VM/BM-APPROVE → rm → RM-APPROVE; RM-APPROVE → if PM skipped: acc → ACC-APPROVE, else pm → PM-APPROVE; PM-APPROVE → acc → ACC-APPROVE. Approving a DRAFT requires submit validation (invoice no + invoice date).
- **Skip PM** when: project juristic registered (status 4) **or** any item COA in parameter `PO/SKIP_PM` (e.g. 2590060) **or** developer:juristic ratio 0:100.
- **Reject**: DRAFT by vm_bm or rm; SUBMIT also by rm; otherwise the current step's approver. Effects: status REJECT; linked advance payment → CANCEL sync; linked petty cash → REJECT; auto-PO item released.
- **Edit**: DRAFT anyone with update; approval statuses only the current approver (limited fields); ACC-APPROVE only when it had a cancelled PA and the user has `approval:acc`; posting date editable only with `approval:acc`.

## 3. Amounts (code-verified)
- Items: project expense COA, description, quantity, unit price, amount; developer share and juristic share by the project ratio (banker's rounding `RoundBank(2)` for the split, as legacy), VAT per side (tolerance ±0.01 vs header).
- COA in parameter `PO/EXCLUDE_VAT` → no VAT; COA in `PO/NO_CAL_DEVELOPER` → all juristic; high-rise BU (`bu_id` = parameter `PO/HIGH_RISE_BU_ID`, legacy 3) or juristic-registered project → juristic bears all VAT (0:100).
- VAT rate: from the vendor's VAT type (master VAT table; vendor without VAT type or unknown type → error); when the **payee is a customer/resident** (`payee_type` = `CUSTOMER` with `customer_id`; otherwise `VENDOR` with `vendor_id` — legacy `PurchaseOrderPayeeType`) the VAT is fixed to the master VAT with code 7 % (`constants.VatRateCode7`) regardless of item or project (legacy `resolveVatByVendorIdOrCustomerId`).
- Customer/resident payee: on save payable ensures a vendor bridge exists for the customer (`ensureVendorBridgeForCustomerPayee` → master: reuse the customer's active bridge vendor, else an individual vendor with the same tax ID, else create one with VAT type `Z`; contact data and the document-delivery address (address type 3) refreshed from the customer) — `spec/13 §1` `ref_customer_id`. The PO stores both the customer and the bridge vendor id.
- No negative amounts. `WHT = base × rate / 100` round 2; `net = total_after_vat − WHT − retention`.
- COAs in `PO/EXCLUDE_COA` are not selectable except on documents created from petty cash/advance; items coming from those source documents are locked.

## 4. Accounting approval (ACC-APPROVE) — one transaction + posting protocol
Status + history; sync advance payment status; reserve PO document code (profile `PO_31` = 7, JV doc 31); prepare GL (document type PO; legs by GL config; period locked → legacy message); in the same transaction `PurchaseOrderPosted` is written to the outbox (topic `payable.purchase-order.v1`) with `card_recurring` filled when the PO header has **both** card dates (`card_recurring_start`, `card_recurring_end`); ledger's consumer runs the card recurring upsert (`spec/31 §10`, details §4.1).

### 4.1 Card recurring of a PO (legacy `accounts-payable-service/internal/core/services/purchase_order_card_recurring.go`)
- A PO has a card only through its header dates `card_recurring_start` / `card_recurring_end` (both required, `YYYY-MM-DD`); item dates are not used. Card work happens only while the PO is at ACC-APPROVE (JV exists).
- Card source sent to ledger: start/end dates; `ref_coa_id` = GL COA of the first item (by line no) whose project COA maps to a COA; `ref_coa_ids` = distinct GL COAs of the items in line order; `lines` = per item `{coa_id, amount}` with amount = item GL ex-VAT + VAT after add/reduce-debt adjustments, management-fee items (`is_management_fee`) using the juristic pre-VAT amount — the same formula as the accrual posting (`createAccountPairFromPurchaseOrder`), rounded with **banker's rounding** to 2 dp (`RoundBank(2)`); ledger decides which items are card types (month-end config).
- **Edit at ACC-APPROVE** (legacy `CheckCardRecurringEditImpact`, route `POST /purchase-orders/:id/card-recurring/edit-impact`): before saving, the screen asks for the impact; when the PO had card dates: dates changed or cleared, or no card-type item left (`willCancel`) → response `{hasImpact, datesChanged, cardItemRemoved, hasRecognized, cardRecurringId, docNumber}` (docNumber links to `/gl/card-recurring/{id}`); the save itself re-checks (`ensureCardRecurringKeptOnUpdate`): card must be cancelled but cannot (recognised) → error modal with ledger's message; ledger unreachable → `ตรวจสอบ Card Recurring ไม่สำเร็จ: {message}` and the save is refused. Both checks are the synchronous `CardRecurringService/CheckBySource` (with the latest items; empty list = no card item left; dates cleared = check without items, date = today).
- After a successful save at ACC-APPROVE the transaction writes `PurchaseOrderUpdated{card_recurring (dates present) | previous_had_card_dates}`; ledger's consumer upserts the card, or cancels it (cancel date = today) when the dates were cleared, or when the upsert answers `NO_CARD_ITEM`.
- Legacy ran these calls after commit as best effort and returned a warning in the approve/edit response: `สร้าง/แก้ไข Card Recurring ไม่สำเร็จ: {message}` / `ยกเลิก Card Recurring ไม่สำเร็จ: {message}`. v2 runs them reliably through Kafka; when ledger rejects the request permanently, the consumer sends notification `CARD_SYNC_FAIL` to the acting user with exactly that text (deviation B-16).
- Card dates edited on the card screen are copied back to the PO by payable's consumer of `CardRecurringDatesChanged` (legacy gl-service updated `trans_purchase_order` in its own transaction; v2 is eventually consistent, B-17); this update does not emit `PurchaseOrderUpdated` (no loop).

## 5. Cancel
Only from ACC-APPROVE with `cancel`; no active PA/PV; the accrual JV must exist; reason ≤ 500; posting date in open AP **and** GL periods; recognised card recurring blocks (synchronous `CardRecurringService/CheckBySource`, message from `spec/31 §10`); after the cancel commits, `PurchaseOrderCancelled` (outbox) makes ledger run `CancelBySource`; replay with identical details is idempotent; cancel number profile 9 `CANCEL_PO`; reversal posting; when GL is pending → `ErrPurchaseOrderCancelGLPending` retry semantics become the posting protocol.

## 6. Payment evidence after payment (หลักฐานการจ่าย) — legacy `purchase_order_evidence.go`, `purchase_order_flow.go`
Files use purpose `AP_ATTACHMENT` (legacy param `PO_EVIDENCE/FILE_PATH`); upload is rolled back if the DB step fails.
| Evidence | Allowed PO statuses | Rule |
|---|---|---|
| ส่งคืนเช็ค สนญ. (`CHEQUE_RETURN`) — return date `YYYY-MM-DD` + reason + file | SUBMIT_PA, SUBMIT-PV, PARTIAL_EVD, EVIDENCE_SUBMIT | paid by cheque → PO becomes **EVIDENCE_SUBMIT** immediately (even without copies); not paid by cheque → status unchanged, history records "ส่งหลักฐานแล้วบางส่วน" |
| สำเนาเช็ค (`CHEQUE_COPY`) | SUBMIT-PV, PARTIAL_EVD | only when paid by cheque (`ErrPurchaseOrderTransitionNotAllowed` otherwise) |
| ใบเสร็จรับเงิน (`RECEIPT`) | SUBMIT-PV, PARTIAL_EVD | — |
Completion after each upload (code-verified): cheque payment → complete when cheque copy **and** receipt exist, or cheque returned; other methods → receipt alone completes. Complete → **EVIDENCE_SUBMIT**, else **PARTIAL_EVD**. History remark `อัปโหลดสำเนาเช็ค` / `อัปโหลดใบเสร็จรับเงิน`. A PO linked to petty cash syncs the petty cash status (PARTIAL_EVD → 11, EVIDENCE_SUBMIT → 12). Checked against the PV under the same PO lock used by voucher transitions.

## 6.1 Tax transfer (โอนภาษี) — see `spec/27 §4`.

## 7. Auto-PO for service & repair (replaces Site Service) — job `AP_AUTO_PO_SERVICE_REPAIR`
New in-app screen **"ค่าบริการ/ค่าซ่อมรายเดือน"** (`auto-po-payment`, under รายจ่าย): Finance/OnsiteAdmin record, per project and month, the vendor payment rows that Site Service used to send: work category (`S001`, `R001` — names come from the work-category master `spec/14 §2`; legacy PRD calls them ค่ารปภ. (security) and ค่าคนกวาด (cleaning)), vendor, payment ref, developer amount before WHT, juristic amount before WHT, WHT amount, description. Import from Excel supported (same columns).
Each work category maps to a COA through the work-category master (`category_code`, `category_name`, `coa_id`). Job (default `0 9 25-31,1 * *`, manual run with period `YYYYMM` and project):
1. Candidates: active projects with `bu_id` = parameter `AUTO_PO/BU_ID` (legacy hard-coded **1 = Low Rise AP**); optional single project; skip projects whose period is marked complete; projects with no payment rows for the period create nothing (no period row).
2. Per category with rows: create **one PO** (number profile `PO` 10) dated last day of the period; description `{category name}เดือน {Thai month} {BE year}`; one item per payment row; developer/juristic amounts from the row; VAT per vendor VAT type (`amount × rate / 100` round 2) except COA in `PO/EXCLUDE_VAT`; WHT type code `W03031` (rate looked up from the WHT master; the legacy PRD said `W53031` 3 % — code wins, conflicts A-11) on the before-VAT base, WHT amount as recorded on the payment row; area snapshot from the period ratio.
3. Ratio: the project's monthly ratio for the period (`spec/11 §2.2`); if missing → fall back to the project's current ratio; if none → skip category with reason.
4. Status resolved as if created by a user holding create + all approvals → lands at `PM-APPROVE`/`RM-APPROVE` (**รออนุมัติโดยบัญชี**); never auto-approved by accounting.
5. Mark period complete when both categories succeeded; per-category idempotency.
6. When the period has POs, write `AutoPoReady{auto_po_id, project_id, yyyymm, purchase_order_ids}` to the outbox (topic `payable.auto-po.v1`) in the same transaction; `receivable` creates the developer invoice (`spec/21 §6`), reading the PO items through `AutoPoService/GetInvoiceSource(auto_po_id)` (POs with their items: COA, amounts, VAT; read-only), and publishes `AutoPoInvoiceCreated`; payable's consumer `payable.auto-po` sets `auto_po_period.invoice_id` once (only when NULL); a different invoice id for an invoiced period → dead letter + alert.
Summary counters (payments fetched/created/skipped/failed/ignored, projects skipped/failed/no-payment/processed) kept in `job_execution`.

## 8. Contract PO — job `AP_CONTRACT_PO` (daily 01:00, batch 50)
Due installments of ACTIVE AP contracts (`spec/13 §3.1`) are **grouped by (contract, posting date)** → one PO per group with one item per installment (contract vendor, COA, amount, VAT/WHT from vendor and WHT master); candidates in a group that do not match the group header are reported invalid; before creating, master re-validates the group's eligibility; creation is create-or-reuse (idempotent); the PO's transaction writes `ContractPurchaseOrderCreated{contract_id, installment_ids, purchase_order_id}` to the outbox and master's consumer links the installments to the PO (`spec/13`). Groups processed in (posting date, contract) order; processing-date override as manual-run parameter (legacy `CONTRACT_AP_PO_PROCESSING_DATE`). Legacy code: `scheduler-service/internal/core/jobs/contract_ap_purchase_order_job.go` + master `contract_ap_purchase_order_job_router.go`.

## 9. Acceptance tests
1. Creator with only `approval:rm` → PO starts at VM/BM-APPROVE.
2. Juristic project → after RM-APPROVE the next step is ACC (PM skipped).
3. User with `approval:acc` cannot approve at the RM step.
4. ACC approve in a closed GL period → error, status unchanged, no JV.
5. Cancel with an active PA → blocked; replay of a completed cancel → same result, no second reversal.
6. Auto-PO with two categories for project P in 2026-11 → 2 POs at รออนุมัติโดยบัญชี; re-run → nothing new; period marked complete.
7. Split 1,000.01 at 33.33/66.67 uses banker's rounding as legacy (golden test from legacy `RoundBank` behaviour).
8. Evidence: cheque-paid PO in SUBMIT-PV uploads receipt only → PARTIAL_EVD; then cheque copy → EVIDENCE_SUBMIT; transfer-paid PO uploads receipt → EVIDENCE_SUBMIT; cheque copy on a transfer-paid PO → rejected.
9. Two installments of one AP contract due the same day → one PO with two items; re-run → same PO reused.
