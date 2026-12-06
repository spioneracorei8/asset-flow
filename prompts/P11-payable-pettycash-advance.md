# P11 — `payable`: petty cash and advance payment (incl. clearing)

**Goal:** petty cash and employee/committee advances with their approval chains, limits, clearing and postings exactly as legacy.
**Depends on:** P10.
**Read first:** `prompts/_COMMON.md`, `spec/15` (§6: outbox messages of payable), `spec/27 §1–2`, `spec/24` (system-created POs), `spec/07` (PC, PC_POSTGL, PC_POST_WHT, REVERSE_PC_POST_WHT, CANCEL_PC, ADV_PAYMENT, CLEAR_ADV_PAYMENT), `spec/08` (jobs 20, 22), `spec/14` (`PC/*`, `PETTY_CASH/*`, `ADV_PAYMENT/*`), `spec/06 §4.1` (`PC_LIMIT_60`, `PC_NO_DOC`, `ADV_PENDING_CLEAR`, `APPROVAL_REQ`), `spec/34` (PC WHT voucher, exports).
**Legacy sources:** `api/apis/accounts-payable-service/internal/core/{domain,services}/{petty_cash*,advance_payment*}.go`, PRDs `scaffold/docs/01-modules/transaction/{petty-cash,advanced-payment}` (+ `petty-cash/งง.md`), UI `web/backoffice/src/app/ap/{petty-cash,adv-payment}/**`.

## Scope
Petty cash (vouchers, items, calculation, submit/approve/reject chain, accounting approval → GL 37/38 + PO + PA, WHT requests, reverse 39, replenishment PO, duplicate, exports, budget/vendor refresh, 60 % alert, job 20) and advance payment (payee types, credit limits, 45-day rule, committee limit parameter, submit → auto PO, status mapping from PO/PA/PV, clearing EQUAL/UNDER/OVER with transfers and reference documents, post clear GL, reject clear, transfer update re-post, job 22).

## Sessions
- A: petty cash domain + vouchers + calculation. B: petty cash approvals + GL + WHT requests + jobs. C: advance payment create/submit/limits + PO integration. D: clearing + post GL + job 22 + screens + e2e.

## Constraints
Standard.

## Acceptance
`spec/27 §6` items 1–6 and 9–11; `spec/25 §4` item 9 (PV cancel reverts advances, with P10); petty-cash VAT 3-dp-then-2-dp golden test; status mapping table test for advance ↔ PO/PA/PV.

## Definition of Done / Handoff
Standard.
