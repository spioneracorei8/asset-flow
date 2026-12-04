# 34 — Printed documents (PDF) and text outputs

> **สรุป (TH):** เอกสารที่พิมพ์ออกจากระบบทั้งหมดต้องหน้าตาและข้อมูลเหมือนเดิม (ใบแจ้งหนี้, ใบลด/เพิ่มหนี้, ใบเสร็จ, PV, หนังสือรับรอง 50 ทวิ,
> เช็ค 10 ธนาคาร, รายงานเจ้าหนี้, ฯลฯ) ใช้ฟอนต์ไทยฝังในไฟล์ และตรวจเทียบกับไฟล์ตัวอย่างจากระบบเดิมทุกตัว

Rule: copy each legacy layout (positions, columns, texts, copies) exactly; legacy renderer code is the specification. Store generated PDFs as `GENERATED_DOCUMENT`. Each document has a visual regression test (render → rasterise → compare with the approved baseline, tolerance ≤ 0.5 % pixels).

| Document | Owner | Legacy source (layout spec) | Notes |
|---|---|---|---|
| ใบแจ้งหนี้ / Invoice (original + copy, carry-forward, payment channels: bill payment / cross bank / barcode) | receivable | `invoice-service/docs/invoice-pdf-template.md`, `adapters/pdf/invoice_pdf_renderer.go` | barcode/QR per project bank settings |
| ใบลดหนี้ / ใบเพิ่มหนี้ | receivable | `invoice-service/docs/creditdebit-pdf-template.md` | |
| ใบเสร็จรับเงิน (original + copy, ≤ 50 per print) | receivable | `receipt-service/internal/core/services/receipt_report_impl.go` | issuer header rule `spec/22 §6` |
| รายงานเจ้าหนี้ (creditor report) | receivable/payable | `invoice-service/internal/adapters/pdf/creditor_report_pdf.go`, `accounts-payable-service/.../pv_creditor_report_pdf.go` | |
| ใบขอตั้งเบิก (PO request) | payable | `po_request_pdf.go` | |
| ใบอนุมัติจ่าย (PA) | payable | `prepayment_voucher_pdf.go` | |
| Payment voucher | payable | `pv_payment_voucher_pdf.go` | signatures from user signature files |
| หนังสือรับรองการหักภาษี ณ ที่จ่าย (50 ทวิ) — 4 copies | payable | `wht_cert_pdf.go` | form per Revenue Department |
| เช็ค — layouts BAY, BBL, GSB, KBANK, KTB, LH, SCB, TMB/TTB, UOB | payable | `pv_cheque_layouts.go`, `pv_cheque_pdf.go` | printer offsets configurable per bank in parameters |
| สรุป Text File ธนาคาร | payable | `tf_report_summary_pdf.go` + `spec/26` | |
| Direct PO | payable | `direct_po_pdf.go` | |
| ใบสำคัญจ่าย WHT เงินสดย่อย | payable | `pc_wht_voucher_pdf.go` | |
| พิมพ์ GL (JV print) | ledger | `gl-service/internal/adapters/pdf/jv_print_gl_pdf.go` | |
| Preview-GL PDF of any document (`/:id/preview-gl/pdf`) | ledger | `gl-service` preview_gl handlers | same layout as JV print, title per document |
| PO GL print | ledger | `po_gl_pdf.go` | |
| Card Recurring | ledger | `card_recurring_pdf.go` | |
| Financial report package | report | `report-accounting-service` package builder | `spec/32` |
| Bank text files (KBANK, SCB) | payable | `spec/26` | TIS-620, checksums |
| WHT e-filing TXT | report | `report-accounting-service` wht TXT adapter | report-10 |

Fonts: Sarabun (OFL) for new screens; documents keep the legacy document font **only if** its licence allows embedding — otherwise THSarabunNew (free government font) which legacy reports already embed (`THSarabun` in report-accounting-service).

## Excel exports (same columns, order and sheet names as legacy)
Copy headers from the legacy exporter; Buddhist-era dates; numbers typed; formula-injection guard (`spec/03 §6`); ≤ 10,000 rows synchronous, larger as report jobs.
| Export | Legacy implementation |
|---|---|
| Users, account management (+ import templates), user zone | `authorization-service/internal/core/services/{user_impl,account_management_impl}.go` |
| Projects, customers, units (+ deed), vendors | `master-service/internal/core/services/{master_project_impl,customer_service,unit_service,vendor_service}.go`, `master-service/pkg/utils/exporter/excel.go` |
| Invoices, water-meter template | `invoice-service/internal/core/services/{invoice_create_impl,meter_impl}.go` |
| Receipts | `receipt-service/pkg/utils/exporter/excel.go` |
| AR import error items | `import-service/internal/adapters/excel/ar_error_exporter.go` |
| PO, PA, PV lists, petty cash (list + detail), advance payments | `accounts-payable-service/internal/core/services/{advance_payment_service,petty_cash_service,petty_cash_detail_excel}.go` + handlers |
| COA, financial report requests, card recurring (list + auto-recognise failure report), JV list | `gl-service/internal/core/services/{chart_of_accounts_service,financial_report_request_impl}.go`, `gl-service/internal/adapters/excel/card_recurring_auto_recognize_report.go`, `gl-service/pkg/utils/exporter/excel.go` |
| Reports | `report-accounting-service/internal/adapters/xlsx/*`, `report-service/internal/adapters/xlsx/*` |
| Job attachments (common-fee follow-up, low-rise invoices, projects without petty cash) | `scheduler-service/internal/adapters/xlxs/*` |

## Acceptance
1. Every PDF above has an approved baseline image and passes visual regression (≤ 0.5 % pixel difference) with Thai text rendered (no tofu boxes).
2. Every Excel export above has a header-row test comparing column names and order with the legacy exporter.
3. Generated documents are stored as `GENERATED_DOCUMENT` and re-downloadable; reprint produces identical numbers and amounts.
