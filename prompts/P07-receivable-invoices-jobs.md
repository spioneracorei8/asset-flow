# P07 — `receivable`: invoices, CN/DN, cancellation, advance deduction, water meter import, automatic billing & fines

**Goal:** every invoice flow of legacy, manual and automatic, posting through ledger.
**Depends on:** P06.
**Read first:** `prompts/_COMMON.md`, `spec/20`, `spec/21`, `spec/31 §10` (card upsert), `spec/15` (§6 receivable rows, §7 fan-out and bulk operations), `spec/proto/assetflow/receivable/v1/events.proto`, `spec/07` (INV, CN, DN, CANCEL_*), `spec/08` (jobs 1–9, 8b), `spec/14` (`INVOICE/*`, `PO/AUTO_INVOICE`), `spec/06 §4.1` (`INV_*`, `INVOICE_DOC`), `spec/34` (invoice, CN/DN PDFs, exports), `spec/db/30_receivable.sql`, `spec/proto/assetflow/receivable/v1/invoice.proto`.
**Legacy sources:** `api/apis/invoice-service/**` incl. **all** `docs/*.md`, `GL_JOURNAL_VOUCHER_API_SPEC.md`, `internal/core/services/{invoice_*,meter_impl,customer_auto_invoice*,water_invoice*,vacant_unit_common_fee*,fine_invoice*,contract_ar_invoice*,auto_po_invoice*,cron}.go`; PRD `scaffold/docs/01-modules/transaction/{Invoice,developer-invoice-auto-job}`; UI `web/backoffice/src/app/ar/invoice/**`, `components/ar/invoice/**`.

## Scope
Invoices, notes, cancel/requests, advance deduction (auto + cancel), carry-forward, prosecute status, refresh GL, water import, drafts, async operations, print/send/export, jobs 1–9 and 8b. **Out of scope:** receipts (P08), card recurring internals (P12 — use a stub that records calls until P12).

## Deliverables
1. InvoiceService complete (+ NoteService) with posting, `PostingOwnerService/Resolve`, async operations (chunks on `receivable.work.v1`) + resume jobs; outbox messages `ConfirmPostingCommand`, `InvoicePosted` (with `card_recurring` exactly per `spec/20 §2` step 4 — draft flow only, project collection periods), `InvoiceCancelled`, `AuditRecorded`; consumer `receivable.ref-sync` (projects, units, customers, project COA, bank accounts, COA, users).
2. Water-meter template/validate/commit (`spec/20 §2.2`) with `water_meter_reading`.
3. Advance deduction at creation and its cancellation with GL refresh (`spec/20 §2, §5.1`).
4. Jobs exactly per `spec/21` with golden vectors and the legacy-doc examples as tests; jobs marked *FO* in `spec/08` run as fan-out (`spec/15 §7.1`) with results identical to a sequential run (test both modes on the same fixture).
5. Consumer `receivable.auto-po` of `AutoPoReady` → `auto_po_invoice_request`; job 9 processing PENDING requests with `payable.AutoPoService/GetInvoiceSource`; `AutoPoInvoiceCreated` and `ContractInvoiceCreated` outbox messages (`spec/21 §5–§6`).
6. Screens: list (tabs + counts), detail, creation wizard with draft resume, add-item dialog incl. water import, CN/DN dialogs, cancel request approvals (P-APPROVAL), prosecute status, print/send/export.

## Sessions
- A: invoice create/list/detail/draft + posting. B: CN/DN, cancel + requests, advance deduction + cancel, carry-forward, prosecute, refresh GL. C: water import + jobs 2, 3, 6, 7, 8, 8b, 9. D: jobs 1, 4 (fines) + golden vectors. E: screens + PDFs + e2e.

## Constraints
Standard. Decimal everywhere (legacy float fine math must match golden vectors).

## Acceptance
1. `spec/20 §8` items 1–12; `spec/21 §9` items 1–11; `spec/08 §3` item 2 and `spec/15 §12` item 6 with the real job `AR_FINE_INVOICE` (one failing project does not stop the others; the summary lists it; a re-run creates nothing new for the successful projects).
2. `spec/34` acceptance for invoice and CN/DN PDFs and invoice/water exports.
3. Kill-and-resume test for async create and bulk cancel.

## Definition of Done / Handoff
Standard.
