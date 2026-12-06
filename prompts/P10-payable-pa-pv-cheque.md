# P10 — `payable`: PA, PV, cheque register & cheques, encashment, WHT certificates, bank text files

**Goal:** payment approval and payment execution with cheques/transfers, postings and printed documents identical to legacy.
**Depends on:** P09.
**Read first:** `prompts/_COMMON.md`, `spec/15` (§6: `ConfirmPostingCommand`, `AuditRecorded`, `NotificationRequested`, `FileAttachRequested`), `spec/25`, `spec/26`, `spec/27 §5`, `spec/34`, `spec/07` (PA, PV, PV_POSTGL, WHT, CANCEL_PV), `spec/08` (job 19), `spec/14` (`PV/*`, `PO/MANAGEMENT_FEE`, `PC/COA_ID`), `spec/06 §4.1` (`PV_DOC`, `PV_CREDITOR`, `WHT_CERT`, `CHEQUE_LOW`).
**Legacy sources:** `api/apis/accounts-payable-service/internal/core/services/{prepayment_voucher*,payment_voucher*,text_file*,wht*}`, `internal/adapters/pdf/*`, `api/apis/gl-service/internal/core/services/cheque_register_impl.go` + repository, PRDs `scaffold/docs/01-modules/GL/{cheque-register,cheque-threshold-alert-job}`, `scaffold/pv-flow.md`, samples `develop/text-file/`, UI `web/backoffice/src/app/ap/{pa,pv,textfile}/**`, `app/gl/cheque-account/**`, `components/ap/textfile/**`.

## Scope
PA (create PO / direct billing modes, deductions, approve → PV draft, reject, cancel), PV (confirm with locks and cheque reservation, GL, cancel → VOIDED + replacement draft), encashment batch, cheque register, WHT certificates, creditor remittance, PV/cheque PDFs (9 cheque layouts — TMB/TTB share one, `spec/34`), bank text files, alert job 19. **Out of scope:** petty cash/advance specifics (P11).

## Deliverables
1. PaymentApprovalService, PaymentVoucherService, ChequeService, TextFileService, WhtService with the legacy business-error catalogue extracted into `messages.go`.
2. PDFs with visual regression; text files byte-exact against `develop/text-file/` samples.
3. Screens: PA list/create (two modes)/edit/detail + preview GL; PV list ("รอดำเนินการ" tab merging PA + eligible PO + direct PO), detail, confirm dialog, cancel, exports & bulk send; cheque register list/create/detail with the lot's cheque-item list and the AVAILABLE ↔ CANCELLED switch (`spec/25 §3`); text file list/create/detail/summary.

## Sessions
- A: PA. B: PV confirm/cancel + GL + cheque reservation + encashment. C: cheque register + job 19. D: PDFs (PV, WHT 50 ทวิ, creditor, cheques) + bulk send. E: bank text files + e2e.

## Constraints
Standard. Cheque item status transitions only through the documented functions (PV reserve/void, lot deactivate, the item switch of `spec/25 §3`); never delete used cheques.

## Acceptance
1. `spec/25 §4` items 1–10; `spec/26 §6` (byte-exact files).
2. `spec/34` acceptance for PV, WHT certificate, creditor report and all cheque layouts.

## Definition of Done / Handoff
Standard.
