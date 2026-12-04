# P13 — `report` service, report templates, financial report requests

**Goal:** all 18 legacy reports + daily report jobs + financial statement packages, numerically identical to legacy.
**Depends on:** P07–P12 (data) — can start report infrastructure after P06.
**Read first:** `prompts/_COMMON.md`, `spec/15 §7.3` (report runs), `spec/32`, `spec/33`, `spec/34`, `spec/29 §4`, `spec/01 §6.3` (rpt views), `spec/08` (jobs 15, 16, 23–25), `spec/06 §4.1` (`FIN_REPORT`, `REPORT_*`).
**Legacy sources:** `api/shared-apis/report-accounting-service/**` (incl. `docs/ledger-report.md`, `docs/cashflow-report-task.md`, sample PDFs `Templete_*.pdf`), `api/shared-apis/report-service/**`, `api/apis/gl-service/internal/core/services/financial_report_request_impl.go`, scheduler report jobs, UI `web/backoffice/src/app/report/**`, `components/report/**` (criteria forms = filter contracts), `app/financial-report/**`.

## Scope
`rpt_*` views in owner services (versioned), report service with asynchronous execution through `report.work.v1` (`spec/15 §7.3`, workers on every replica) and renderers, every report of `spec/33 §2`, report templates (ledger), financial report requests + draft/delivery lanes (signature from identity), daily report jobs.

## Sessions
- A: rpt views + report framework + report-5 (ledger) + report-6 (trial balance). B: reports 1, 2 (cashflow), 7, 8, 20, 21, 24. C: reports 3, 4, 10 (+TXT), 11, 12, 17, 25, 28, statement-report. D: report templates + financial report requests + lanes. E: daily jobs + screens + e2e.

## Constraints
Standard. Assemblers compute, renderers never do; `REPEATABLE READ READ ONLY` on the replica.

## Acceptance
`spec/32 §5` items 1–4; `spec/33 §3` for every report (golden data set + parallel-run numbers); `spec/34` acceptance for the package PDF and report exports.

## Definition of Done / Handoff
Standard.
