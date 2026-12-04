# 23 — AR: legacy AR import, advance import, Validate AR

> **สรุป (TH):** นำเข้ายอดลูกหนี้ยกมา (AR) และรับล่วงหน้ายกมา (Advance) จาก Excel ตอนขึ้นโครงการ แล้วตรวจผลที่หน้า "ตรวจสอบลูกหนี้"
> (ลบได้เฉพาะรายการที่ยังไม่สำเร็จ, ส่งออกรายการที่ผิดพลาด) — เหมือนเดิม

Owner: `receivable` (upload screen lives under master "นำเข้าโครงการใหม่" flow 2, `spec/12 §5`). Legacy: `scaffold/docs/01-modules/master/{import-new-project,validate-ar}/prd.md`, `import-service/**`, `invoice-service` AR import job, templates `TemplateMigrateData-AR.xlsx`, `TemplateMigrateData-Advance.xlsx`.
Note: the AR menu item `statement` (Upload Statement) is owned by `ledger` and specified in `spec/30 §5`.

## 1. AR import (ยอดลูกหนี้ยกมา)
- Validate **every** row first (legacy `import-service/internal/adapters/excel/ar.go` + `master-service/internal/core/services/ar_import_service.go`; copy codes and Thai messages exactly). File level: template header/sheets (`AR_TEMPLATE_INVALID` `ไฟล์ไม่ตรงกับ Template ข้อมูลลูกหนี้คงค้าง`, sheet `Data` and `Master` required, `AR_DATA_SHEET_NOT_FOUND` `ไม่พบ worksheet Data`), empty (`AR_FILE_EMPTY` `ไม่พบข้อมูลสำหรับนำเข้า`), max rows from configuration (`AR_MAX_ROWS_EXCEEDED` `จำนวนรายการในไฟล์เกินกว่าที่ระบบรองรับ`). Row level: required/length checks (`*_REQUIRED`, `*_TOO_LONG`), dates `YYYY-MM-DD` (invoice, due, posting, fines date), **invoice date strictly before due date** (`INVOICE_DATE_NOT_BEFORE_DUE_DATE` `วันที่แจ้งหนี้ต้องน้อยกว่าวันที่ครบกำหนด`), amount formats (`รูปแบบจำนวนเงินไม่ถูกต้อง`), **amount ex VAT + VAT must equal total exactly** (decimal, no tolerance — `INVOICE_AMOUNT_NOT_BALANCED` `จำนวนเงินทั้งบิลต้องเท่ากับจำนวนเงินไม่รวมภาษี + จำนวนเงินภาษี`, with expected value), rows sharing an invoice code must agree on project, customer code and name, house no, invoice/due/posting dates and payment status (`INVOICE_*_INCONSISTENT`), and master checks per column letter: B project code matches the target project (`PROJECT_CODE_MISMATCH`), C house no exists in project, D customer code exists in project, M payment status exists, N revenue name mapped to a project COA (`REVENUE_MAP_NOT_CONFIGURED_FOR_PROJECT`). If any row fails → nothing queued; error file returned (row, column, value, code, Thai message, expected).
- All rows valid → `import_ar` (status 1 WAITING, totals) + `import_ar_item` rows.
- Job `AR_IMPORT_INVOICE_PROCESS` (every 30 min) takes WAITING → 2 PROGRESSING; per invoice group (legacy `invoice-service/internal/core/services/ar_import_invoice*.go`): AR period of the posting date must be open (or special-open), the invoice is created with source `IMPORTED`, **the staged legacy invoice code and the status derived from the payment-status column are preserved** (no new document number), **no GL posting** (opening balances come from the GL migration), per-invoice business result SUCCESS/ERROR + message on the items; infrastructure errors are retried by the job rather than marked as row failures; an operation key makes re-processing idempotent.
- Final status: all OK → 4 SUCCESS; some → 3 PARTIAL_SUCCESS; none → 5 ERROR.

## 2. Advance import (รับล่วงหน้ายกมา)
Per-row validation; each valid group creates a **payment-free** advance receipt (type 3) flagged `imported=true` + advance balance, **without GL posting**, idempotent by key, with a duplicate receipt-code check per project beforehand; these receipts cannot be cancelled by the normal flow — corrections use VOID/ADJUST (`spec/22 §5.1`).

## 3. Validate AR screen (`validate-ar`, title `ตรวจสอบ Import ลูกหนี้คงค้าง`) — legacy `import-service` `validate_ar_*` + UI `components/masterdata/validate-ar/ValidateArList.tsx`
- A project must be selected first (`กรุณาระบุโครงการ…`); page size 1–100; default sort created desc.
- Columns: รหัสโครงการ, ชื่อโครงการ, ชื่อไฟล์ Import, จำนวนทั้งหมด, จำนวนที่ Success, จำนวนที่ Error, สถานะ (chip: รอดำเนินการ grey, กำลังประมวลผล blue, สำเร็จบางส่วน yellow, สำเร็จ green, error red), วันที่ Import, Import By, action Export.
- **Export errors** only when status ∈ {3 PARTIAL_SUCCESS, 5 ERROR} — else `VALIDATE_AR_EXPORT_NOT_ALLOWED` `สถานะรายการนำเข้าไม่อนุญาตให้ส่งออกข้อผิดพลาด`; bad id `รหัสรายการนำเข้าไม่ถูกต้อง`; build failure `ไม่สามารถสร้างไฟล์ข้อผิดพลาดได้`; success toast `Export รายการ Error สำเร็จ`. File name `error_{original file name without extension, control characters and quotes/slashes removed, ≤ 120 chars; default import_ar}_{yyyyMMdd_HHmmss}.xlsx`; columns as the legacy exporter (`line_number, invoice_code, project_code, house_no, customer_code, customer_name, invoice_date, invoice_due_date, posting_date, fines_date, total_amount, vat_amount, total_amount_inc_vat, …` — copy the full list from the exporter code).
- **No delete**: the legacy code has no delete endpoint or button (the PRD's "delete when status 1/2/5" was never implemented) — v2 does not add it.
- Permissions: legacy role `ssm_sf_admin` (BocSmart) → v2 keys `validate-ar:view|export` granted to BocSmart by default (UI messages `คุณไม่มีสิทธิ์ Export ข้อมูลนี้`, `สิทธิการใช้งานไม่ครอบคลุม`).

## 4. Acceptance tests
1. File with one invalid row → no `import_ar` created.
2. 100 valid rows, one fails at processing (closed period) → PARTIAL_SUCCESS, export contains that one row.
3. Export errors of a SUCCESS import → `VALIDATE_AR_EXPORT_NOT_ALLOWED`.
4. Imported advance receipt cancel attempt → rejected with guidance to use adjusting entries.
