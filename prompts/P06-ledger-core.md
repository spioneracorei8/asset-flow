# P06 — `ledger` core: COA, GL config, month-end config, periods, posting engine

**Goal:** the accounting heart: every other service can validate periods and post balanced journals through Prepare/Confirm with legacy rules and messages.
**Depends on:** P05 (PostingContext, projects, bank accounts).
**Read first:** `prompts/_COMMON.md`, `spec/01 §4.4`, `spec/15` (§6 ledger rows), `spec/proto/assetflow/ledger/v1/events.proto`, `spec/28`, `spec/29`, `spec/07` (ledger profiles), `spec/08` (jobs 17, 18), `spec/14` (`COA/COA_BANK_GROUP_3`, ledger lookups), `spec/05` (P-PREVIEW-GL), `spec/34` (JV print, preview-GL PDF), `spec/db/50_ledger.sql`, `spec/proto/assetflow/ledger/v1/*.proto`.
**Legacy sources:** `api/apis/gl-service/internal/core/services/{gl_posting_engine,gl_impl,preview_gl_impl,cancel_account_pair_impl,refresh_gl_impl,manual_gl_impl,account_pair_impl,preview_account_pair_impl,period_close_service,chart_of_accounts_service,monthend_config_impl}.go`, `domain/gl_posting.go`, master-service `gl_config_router.go` (+ bank-adjust-transfer / bank-balance / outgoing-balance / open-item helper endpoints), PRDs `scaffold/docs/01-modules/GL/{chart-of-accounts,period-close,auto-close-special-period-job}`, `master/master-gl-config`.

## Scope
ledger core + screens COA, config-gl, month-end config, period close; preview-GL component and PDF. **Out of scope:** JV/adjust/clear/card/statement (P12), financial reports (P13).

## Deliverables
1. COA service + screens (statuses, transitions, book-bank files, export) — `spec/29 §2`; `CoaSnapshot` on the compacted topic `ledger.coa.v1` for every COA change; `REF_DATA_RECONCILE` / `REF_DATA_REPUBLISH` for COA.
2. GL config service + screens (unique key, 1–50 lines, account types, audit; port every legacy helper endpoint listed above) — `spec/28 §3`.
3. Month-end config service + screens — `spec/29 §3`.
4. PeriodService (validate, selectable range) and period admin (create year, open/close per scope, special open, range open, history) + screen + job `GL_AUTO_CLOSE_SPECIAL_PERIOD`.
5. PostingService (Prepare/Confirm/Cancel/PrepareReversal/Preview/GetJournalsBySource; manual and refresh variants), idempotency rules, limits, leg mapping, ordering, Thai messages; sweeper job `LEDGER_POSTING_SWEEPER`; Kafka consumer `ledger.posting-confirm` of `ConfirmPostingCommand` (idempotent; VOIDED → dead letter + alert); consumer `ledger.ref-sync` (projects, vendors, bank accounts, users); reusable contract-test kit for owners (`spec/28 §7`, incl. "Kafka down at commit" = `spec/15 §12` item 1).
6. Preview-GL React component (P-PREVIEW-GL) + preview-GL PDF (`spec/34`).

## Sessions
- A: COA + GL config + month-end config. B: periods + job. C: posting engine + sweeper + contract kit. D: preview GL UI/PDF + e2e.

## Constraints
Standard. Journals never updated in place except posting state and clearing columns; reversal creates a new journal.

## Acceptance
1. `spec/28 §7` items 1–7 and `spec/29 §5` items 1–6.
2. Property-based test: random balanced documents always produce balanced journals; unbalanced input always rejected with the Thai message.
3. Posting p95 < 800 ms for a 50-line invoice on the compose stack.

## Definition of Done / Handoff
Standard.
