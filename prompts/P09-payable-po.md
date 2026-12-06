# P09 — `payable`: purchase orders, evidence, auto-PO (in-app payments), contract PO, direct PO, tax transfer

**Goal:** the PO approval chain and accrual posting exactly as legacy, plus the in-app replacement for the Site Service feed.
**Depends on:** P06 (posting), P05 (vendors, contracts, ratios).
**Read first:** `prompts/_COMMON.md`, `spec/24` (incl. §4.1 PO card recurring), `spec/27 §3–4`, `spec/31 §7, §10` (card upsert / check / cancel by source, dates copied back), `spec/15` (§6 payable rows), `spec/proto/assetflow/payable/v1/events.proto`, `spec/07` (PO, PO_31, CANCEL_PO, ADJ for tax transfer), `spec/08` (jobs 10, 11), `spec/14` (`PO/*`, `AUTO_PO/*`, `TAX_TRANSFER/DIFF_AMOUNT`), `spec/06 §2` (`AP_ATTACHMENT`), `spec/34` (PO request, direct PO PDFs), `spec/db/40_payable.sql`.
**Legacy sources:** `api/apis/accounts-payable-service/internal/core/{domain,services}/{purchase_order*,role_hierarchy,auto_po*,direct_po*,tax_transfer*}.go`, `purchase_order_evidence.go`, `purchase_order_flow.go`, `api/shared-apis/scheduler-service/internal/core/jobs/contract_ap_purchase_order_job.go`, master `contract_ap_purchase_order_job_router.go`, PRDs `scaffold/docs/01-modules/transaction/{account-payment,po-auto-invoice-job}`, `GL/tax-transfer`, UI `web/backoffice/src/app/ap/{purchase-order,direct-po}/**`, `app/gl/tax-account/**`.

## Scope
PO lifecycle, amounts, approvals (incl. skip-PM and main-responsible), ACC accrual posting, cancel, evidence, history, print; auto-PO payments screen + job 11 + `AutoPoReady` event + `AutoPoService/GetInvoiceSource` + consumer `payable.auto-po` of `AutoPoInvoiceCreated`; contract PO job 10; direct PO; tax transfer. **Out of scope:** PA/PV (P10), petty cash/advance (P11) — but keep the hooks those flows need (PO created/approved by system actor).

## Deliverables
1. PurchaseOrderService porting the legacy decision functions **with their tests** (create status, approve transitions, reject rules, edit rules, skip-PM, main_resp).
2. Amount engine (developer/juristic split with banker's rounding, VAT per side, exclusion params, WHT, retention, net).
3. Evidence uploads and status completion (`spec/24 §6`).
4. Auto-PO payments screen + import + job (fan-out) + `AutoPoReady`/`GetInvoiceSource`/`AutoPoInvoiceCreated` consumer; contract PO job (fan-out) with `ContractPurchaseOrderCreated`; PO card recurring per `spec/24 §4.1` (`PurchaseOrderPosted`/`PurchaseOrderUpdated`/`PurchaseOrderCancelled`, edit-impact endpoint, consumer `payable.card-dates` of `CardRecurringDatesChanged`, `CARD_SYNC_FAIL` notification).
5. DirectPoService and TaxTransferService + screens.
6. Screens: PO list (logical pending filter), detail with history & evidence, create/edit, preview GL, print.

## Sessions
- A: PO domain + permissions table tests. B: amounts + ACC posting + cancel + card hooks. C: evidence + print + screens. D: auto-PO + contract PO. E: direct PO + tax transfer + e2e.

## Constraints
Standard.

## Acceptance
1. `spec/24 §9` items 1–11; `spec/27 §6` items 7–8.
2. Exhaustive table test of create-status and approve transitions for every combination of the four approval keys × main_resp × PM-skip (expected outcomes generated from the legacy functions).

## Definition of Done / Handoff
Standard.
