# P08 — `receivable`: receipts, advances, auto-clear, imported advances, AR import, Validate AR

**Goal:** all receipt flows with exact amount/difference rules, auto-clear postings and cancellation approvals; legacy AR/advance migration imports.
**Depends on:** P07.
**Read first:** `prompts/_COMMON.md`, `spec/15` (§6 receivable rows: outbox messages for receipts — `ConfirmPostingCommand`, `AuditRecorded`, `NotificationRequested`), `spec/22`, `spec/23`, `spec/30 §3` (pending transfers), `spec/28` (auto-clear legs), `spec/07` (REC, CANCEL_REC, recon profiles 23/40/41/31), `spec/08` (job 7), `spec/14` (`RECEIPT/*`, `RECEIPT_GL/*`), `spec/06 §4.1` (`REC_CANCEL_REQ`), `spec/34` (receipt PDF, exports).
**Legacy sources:** `api/apis/receipt-service/**` (incl. `receipt_validate_impl.go`, `receipt_rbac.go`, `advance_import_impl.go`, `advance_balance_import_repository.go`), `api/apis/gl-service/internal/core/services/{auto_clear_decide_impl,auto_clear_impl}.go`, `api/apis/import-service/**`, PRDs `scaffold/docs/01-modules/transaction/{receipt,advance-receipt}`, `master/{validate-ar,import-new-project}`, UI `web/backoffice/src/app/ar/receipt/**`, `app/master/validate-ar/**`.

## Scope
Receipts (3 types), advance balances, differences, payment lines, prosecute checks, posting + auto-clear (ledger side: implement docs 60/61/62/63 in ledger here if P12 not yet done — coordinate in HANDOFF), cancellation, imported advances (import, duplicates, VOID/ADJUST), AR import + job 7, Validate AR screen. **Out of scope:** phase-2 QR matching.

## Deliverables
1. ReceiptService + AdvanceService + ArImportService; advisory lock per (project, customer, advance account type).
2. Auto-clear decision and posting (`spec/22 §4.1`), reversal on cancel.
3. Cancellation flow incl. cross-month request approved/rejected only by accounting roles.
4. Screens: receipt wizard (customer/unit → invoices → payments → differences → review with GL preview), list/detail, cancel approvals, imported-advance correction, Validate AR (list, filters, export errors — no delete, `spec/23 §3`).
5. Print ≤ 50 receipts (original + copy) with configurable issuer text; exports.

## Sessions
- A: receipt types + amounts + differences + validation. B: posting + auto-clear + pending-transfer consumption. C: cancel + approvals + imported advances. D: AR import + validate AR + screens + e2e.

## Constraints
Standard.

## Acceptance
1. `spec/22 §8` items 1–8; `spec/23 §4` items 1–4.
2. Auto-clear posting dates per case (mPay +1 working day with the holiday table; transfer/cheque; card; cross-month → today with one deposit chosen by exact transfer date-time + bank: exact amount first, else partial use of a cross-bank deposit, else rejected — `spec/22 §4.1`, acceptance 4).

## Definition of Done / Handoff
Standard.
