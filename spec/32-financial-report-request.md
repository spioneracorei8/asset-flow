# 32 — Financial report submission (ส่งงบการเงินให้โครงการ)

> **สรุป (TH):** บัญชีสร้างคำขอส่งงบการเงินรายเดือนต่อโครงการ → ระบบสร้างไฟล์ PDF → ผู้ตรวจอนุมัติ → ระบบสร้างฉบับลงลายมือชื่อผู้อนุมัติ
> → ส่งเข้ากล่องเอกสารของโครงการ (อีเมลเฉพาะเมื่อเปิด SMTP) — สถานะและกติกาเหมือนเดิม

Owner: request data `ledger`; package build + delivery lanes `report`. Legacy: `gl-service/internal/core/services/financial_report_request_impl.go`, `report-accounting-service/internal/core/services/{financial_report_job,financial_report_package}.go`, PRD `scaffold/docs/01-modules/Report/submit-financial-report/prd.md`, UI `app/gl/send-finance-report/**` (menu `send-finance-report`).

## 1. Status
1 DRAFT → (package built) 2 WAITING_APPROVE → approve → 5 WAITING_SENDMAIL (v2 label `รอส่ง`) → (signed package built + delivered) 3 APPROVE; 2 → reject → 4 REJECT (terminal); build failure → 6 UNSUCCESS. Offline submission is created directly in 3.

## 2. Create
- Inputs: project selection `SELECTED` (ids) or `ALL` (scope), report template (online only), report types `is_report_bs` and/or `is_report_cashflow` (≥ 1 — `ต้องเลือกรายงานอย่างน้อยหนึ่งประเภท`), report date ≤ today (`reportDate ต้องไม่เกินวันที่ปัจจุบัน`), requester.
- Duplicate rule: one request per project and month unless the existing one is REJECT; any duplicates → nothing created, 409 `โครงการต่อไปนี้มีคำขอส่งรายงานงบการเงินของเดือน {เดือน ปี} แล้ว: {list}`.
- Online requests need a delivery target per project: v2 = project document inbox (always available) — the legacy "project has no e-mail → skipped" rule applies **only when SMTP delivery is enabled**: then projects without e-mail are skipped and listed (`ข้าม n โครงการที่ไม่มีอีเมล: … กรุณาเพิ่มอีเมลที่ข้อมูลหลักโครงการ (Master) แล้วสร้างรายการใหม่`); all skipped → 422.
- Offline (`ส่งงบการเงินนอกระบบ`): no template, both type flags false, file required (PDF/PNG/JPG ≤ 50 MB, purpose `FIN_REPORT_OFFLINE`), status 3 immediately; validation messages as legacy (`reportTemplateId ต้องไม่ถูกระบุสำหรับการส่งงบการเงินนอกระบบ`, `ประเภทงบต้องเป็น false สำหรับการส่งงบการเงินนอกระบบ`, `file is required` → Thai `กรุณาแนบไฟล์`).
- After create, the draft lane is kicked immediately (cron every 5 min picks up leftovers).

## 3. Package build (report service)
- Draft lane (workers default 2): for DRAFT build the PDF (template + selected statements: balance sheet & notes, cash flow) → store `FIN_REPORT_PACKAGE` → status 2; failure → 6 with reason. File name `{project_code}_{yyyyMMddHHmmss}.pdf`.
- Delivery lane (workers 1): for 5 rebuild with the approver's signature (from `identity` user signature) → deliver: notification `FIN_REPORT` with the PDF to the project inbox (project staff + committee in phase 2) and e-mail if SMTP on, subject `Report : {project} งบฐานะการเงินและหมายเหตุประกอบวันที่ {dd/MM/yyyy}`, body as legacy (support address configurable) → status 3, store sent at/by. Failure → stays 5 and retries next run.

## 4. Approve / reject / delete / download
- Approve and reject in bulk (≤ 50 ids, unique) by SeniorAccounting/AccountingManager (`send-finance-report:approval|reject`); every id must be WAITING_APPROVE and in scope, else the whole batch fails (`FINANCIAL_REPORT_REQUEST_NOT_WAITING_APPROVE`, offline not approvable/rejectable). Reject reason 1–500 chars.
- Delete: AdminAF only, any status (`เฉพาะผู้ดูแลระบบ (Admin-AF) เท่านั้นที่ลบคำขอส่งรายงานงบการเงินได้`).
- Download (statuses 2, 3, 5 with file; legacy `GET /financial-reports/requests/:id/file`): presigned 5 min; unknown request → `FINANCIAL_REPORT_REQUEST_NOT_FOUND`; any failure shows the server message or the legacy fallback `ไม่สามารถเปิดไฟล์รายงานได้` (an earlier draft quoted a message that does not exist in code).
- Allowed actions per row (server-computed): DRAFT/UNSUCCESS/WAITING_SENDMAIL → retry build; WAITING_APPROVE → approve, reject, download; APPROVE → resend, download; delete for AdminAF.
- List: tabs per status, filters project, date range, status; export columns `รหัสโครงการ, ชื่อโครงการ, RM, Director, วันที่รายงาน, สถานะ, วันที่สร้าง, ผู้สร้าง, ผู้ร้องขอ, วันที่อนุมัติ, ผู้อนุมัติ`.

## 5. Acceptance tests
1. Two requests for project P, month 2569/09 → second 409 naming P; after the first is rejected → allowed.
2. Approve 3 where one is DRAFT → nothing approved.
3. Approved package contains the approver's signature image; delivered to inbox; status 3.
4. Package build failure → 6; retry → 2.
