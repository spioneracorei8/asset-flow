# P12 — `ledger`: adjusting entries, clearing, pending transfers, statements, card recurring

**Goal:** the remaining GL modules with exact legacy validation messages and the card-recurring amortisation engine.
**Depends on:** P06, P07 (invoice sources), P09 (PO sources), P08 (auto-clear if done there).
**Read first:** `prompts/_COMMON.md`, `spec/30`, `spec/31`, `spec/22 §4.1`, `spec/07` (ADJ, reverse 20, account clear 32/42, RECURRING 45/46/47, recon 23/40/41/31), `spec/08` (jobs 12–14), `spec/06 §2, §4.1` (`STATEMENT_UPLOAD`, `CARD_AUTO_RESULT`, `CARD_AUTO_FAIL`), `spec/34` (JV print, card print, exports).
**Legacy sources:** `api/apis/gl-service/internal/core/services/{journal_voucher*,account_clear_impl,clear_item_impl,import_pending_transfer_impl,auto_clear*,bank_statement_impl,card_recurring*}.go`, `gl-service/docs/card-recurring-amortization-calculation.md`, repositories, PRDs `scaffold/docs/01-modules/GL/{adjust-entries,upload-statement,card-recurring}`, UI `web/backoffice/src/app/gl/{adj-account,card-recurring}/**`, `app/ar/statement/**`.

## Scope
JournalService (adjust/copy/reverse/delete/print/list), open items, account clear, pending transfers import/usage, auto-clear (if not in P08), statement uploads (AR menu), CardRecurringService incl. `CheckBySource` (gRPC), the Kafka consumer `ledger.card-recurring` running `UpsertFromSource`/`CancelBySource` on `InvoicePosted`/`InvoiceCancelled`/`PurchaseOrderPosted`/`PurchaseOrderUpdated`/`PurchaseOrderCancelled` (`spec/31 §10`, `spec/24 §4.1`, `spec/20 §2`), `CardRecurringDatesChanged` outbox message on date edits of PO cards (`spec/31 §7`), and auto-recognise jobs (fan-out); replace the P07/P09 card stubs.

## Sessions
- A: adjust/copy/reverse + list + print. B: open items + account clear + pending transfers. C: statement uploads + zip download. D: card recurring engine (golden vectors) + create/update/delete/preview. E: recognise/cancel + source RPCs + jobs + screens + e2e.

## Constraints
Standard. Amortisation in decimal; golden vectors verbatim. Read first also: `spec/15` (§6 ledger rows), `spec/proto/assetflow/ledger/v1/events.proto`.

## Acceptance
`spec/30 §6` items 1–6; `spec/31 §13` items 1–9 (golden vectors exact); invoice and PO e2e from P07/P09 now create/cancel real cards; the same `InvoicePosted` delivered twice creates one card (`spec/15 §12` item 2); a permanent PO card rejection produces `CARD_SYNC_FAIL` for the acting user.

## Definition of Done / Handoff
Standard.
