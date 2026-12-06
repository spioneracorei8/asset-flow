# 33 — Reports catalogue (service `report`)

> **สรุป (TH):** รายงานทั้ง 18 ตัวเดิม (เลขเมนู report-N เดิม) ย้ายมาอยู่ service `report` อ่านจาก view รายงานบน read replica
> คำนวณเงินด้วย decimal ใน assembler ตัวเดียว แล้วส่งให้ PDF/Excel/TXT renderer (renderer ห้ามคำนวณ)

Legacy: `report-accounting-service` (incl. `docs/ledger-report.md`, `docs/cashflow-report-task.md` — **normative** for those two reports), `report-service`, UI `web/backoffice/src/components/report/report-*/` (criteria forms with Zod schemas = exact filter contracts), sample outputs in `report-accounting-service/Templete_*.pdf`.

## 1. Architecture rules
- Each report = criteria (validated) → repository query in `REPEATABLE READ READ ONLY` on the replica through `rpt_*` views → **assembler** (all money math with decimal, deterministic sorting) → renderer(s). Renderers never calculate.
- Long reports run asynchronously: `ReportService/RunReport` stores the operation and publishes `ReportRunRequested` to `report.work.v1`; report workers (all replicas) render it (`spec/15 §7.3`); the UI polls `GetReportOperation` or gets a notification; output stored as `REPORT_OUTPUT` (7 days).
- PDF: A4, Thai font embedded, repeated headings, `หน้า X / Y`, generated-at time (Bangkok); rows never split across pages. Excel: typed numbers and dates, BE display format, print setup, repeated header rows, formula-injection protection.
- Project scope enforced; permission key `report-N:view|export`.

## 2. Catalogue
| Menu | Report (TH) | Formats | Key criteria (copy exact fields from legacy form schema) | Legacy implementation |
|---|---|---|---|---|
| report-1 | งบการเงินตามแบบฟอร์ม (งบแสดงฐานะการเงิน, กำไรขาดทุน, หมายเหตุ) | PDF, Excel | project, template, as-of date | financial_statements_report, balance_sheet_report, profit_loss, notes_report, notes_detail |
| report-2 | งบกระแสเงินสด (Statement of Cash Flow) | PDF, Excel | project, posting date (month end), show opening detail | `docs/cashflow-report-task.md` |
| report-3 | รายงานสรุปรับเงิน | Excel | project(s), date range, method | report-service receipt_summary |
| report-4 | รายงานสรุปจ่ายเงิน | PDF, Excel | project, date range, PV status | report-service payment_voucher_report |
| report-5 | บัญชีแยกประเภท (General ledger) | PDF, Excel | project (optional for the all-projects Excel), accounts SPECIFIC/RANGE, DATE_RANGE / AS_OF_DATE, open-item only | `docs/ledger-report.md`; **all-projects Excel** (legacy `POST /ledger-report/export/once/excel`, `e32277b`/`db87de7`, 2026-12-03): no project → every project in the user's scope (all projects only for unrestricted users; empty scope → nothing), one workbook, **one sheet**, project code and project name columns right after the document number, balances computed per project; open-item filter "as of" uses `cleared_at` (a line cleared after the as-of date is still open — `f6880ea`, `ce649e6`, `4df9e77`); open pending-transfer / updated open-item credit amounts = credit − cleared amount (`b7a82dc`, `c660b9f`) |
| report-6 | งบทดลอง (Trial balance) | PDF, Excel | project, period/date range, level | report-service trial_balance |
| report-7 | รายงานใบแจ้งหนี้ | PDF, Excel | project, date range, type, status | invoice_report |
| report-8 | รายงาน Aging ลูกหนี้ | PDF, Excel | project, as-of date, buckets | aging_report |
| report-10 | รายงานภาษีหัก ณ ที่จ่าย (ภ.ง.ด.3/53) | PDF, Excel, **TXT** (Revenue Department e-filing layout) | project/company, month, form | wht_report |
| report-11 | รายงานภาษีซื้อ | PDF, Excel | project/company, month | input-tax-report |
| report-12 | รายงานภาษีขาย | PDF, Excel | project/company, month | sales_tax_report |
| report-17 | รายงานเลขที่เอกสาร | Excel | project, profile, date range (gaps/duplicates check) | document_number_report |
| report-20 | รายงานเคลื่อนไหวลูกหนี้ | PDF, Excel | project, date range, customer/unit | receivable_movement (largest legacy query; port carefully) |
| report-21 | ใบแจ้งหนี้แยกตามประเภทรายการบัญชี | PDF, Excel | project, period, account types | invoice_account_type_report |
| report-24 | สรุปมูลค่ารับล่วงหน้าคงเหลือ | PDF, Excel | project, as-of date | remaining_advance_report |
| report-25 | แยกประเภท (กระทบยอดธนาคาร) | PDF, Excel | project, bank account, date range | report-service reconcile_gl_report |
| report-28 | รายงานรับเงินประจำวัน | PDF, Excel | project, date, cashier | report-service daily_receipt_report |
| statement-report | รายงาน Statement | Excel | project(s), date window | report-service bank_statement_report |
| daily jobs | ใบแจ้งหนี้แนวราบ, ติดตามค่าส่วนกลาง | Excel to inbox | job params | scheduler-service invoice_horizontal / common_fee_collection |

Report rules are ported from the legacy report code **at the baseline commit** of `checklists/legacy-baseline.md` (`report-accounting-service`, `report-*` services); legacy fixes after 2026-11-28 that change numbers or layout and are already in the baseline: AR aging co-owners aggregated into one invoice row (`587f10e`) and group headers with full COA code + suffix + name (`26e33a5`); sales-tax report duplicate rows removed (`1d748bb`); ledger items above. A later legacy report fix found by the drift check is ported the same way before go-live.

## 3. Verification (required for each report)
1. Golden data set (synthetic project with known postings) → expected totals in `testdata/reports/<report>.json`.
2. Parallel run during cut-over: legacy vs v2 output for 5 real projects × 3 months; numeric differences must be 0.00 or explained.
3. Visual check against legacy sample PDF (same columns, order, Thai headings).
