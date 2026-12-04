# 06 — Platform: files (MinIO), notifications & inbox, audit viewer, retention

> **สรุป (TH):** service `platform` ดูแลไฟล์ทั้งหมดใน MinIO (อัปโหลดผ่าน presigned URL, ตรวจไวรัส, ตรวจชนิดไฟล์จริง),
> การแจ้งเตือนในระบบแทนอีเมลเดิม (กระดิ่ง + กล่องเอกสาร, real-time ด้วย SSE) และหน้าดูประวัติการใช้งาน

Legacy: `file-service` (MinIO wrapper), `notification-service` (`log_notifications`, PostgreSQL LISTEN/NOTIFY channel `notification_created`, SSE), AP Mail callers in every service.

## 1. Buckets
| Bucket | Content | Versioning | Object lock |
|---|---|---|---|
| `af-docs` | accounting documents & attachments | on | governance 10 y for purposes marked *archive* |
| `af-work` | imports, exports, report outputs, temp | on | none; lifecycle delete after 7 days |
| `af-public-assets` | logos, signature images rendered into PDFs (private too — "public" means non-personal) | on | none |
All buckets private, SSE-S3 (KMS key from MinIO KES or static key in dev), bucket policy denies non-TLS.

## 2. File purposes (whitelist — anything else is rejected)
| Purpose | Allowed types (magic-byte checked) | Max size | Bucket | Archive | Owner service |
|---|---|---|---|---|---|
| `USER_SIGNATURE` | PNG, JPEG (≤ 500×500 px) | 2 MB | public-assets | no | identity |
| `COA_BOOK_BANK` | PDF, PNG, JPEG | 10 MB | docs | yes | ledger |
| `STATEMENT_UPLOAD` | CSV, XLSX, TXT, PDF, PNG, JPEG | 15 MB (code limit; PRD said 10 MB) | docs | yes | ledger |
| `FIN_REPORT_PACKAGE` | PDF (system generated) | 50 MB | docs | yes | ledger/report |
| `FIN_REPORT_OFFLINE` | PDF, PNG, JPEG | 50 MB | docs | yes | ledger |
| `PROJECT_DOCUMENT` | PDF, PNG, JPEG, XLSX, DOCX | 20 MB | docs | yes | master |
| `CONTRACT_ATTACHMENT` | PDF, PNG, JPEG | 20 MB | docs | yes | master |
| `VENDOR_DOCUMENT` | PDF, PNG, JPEG | 10 MB | docs | yes | master |
| `CUSTOMER_DOCUMENT` | PDF, PNG, JPEG | 10 MB | docs | yes | master |
| `AP_ATTACHMENT` (PO/PA/PV/direct PO/advance) | PDF, PNG, JPEG, XLSX | 20 MB | docs | yes | payable |
| `PETTY_CASH_RECEIPT` | PDF, PNG, JPEG | 10 MB | docs | yes | payable |
| `GENERATED_DOCUMENT` (invoice, receipt, CN/DN, PV, WHT certificate PDFs) | PDF | 50 MB | docs | yes | owning service |
| `BANK_TEXT_FILE` | TXT (TIS-620/ASCII) | 20 MB | docs | yes | payable |
| `IMPORT_SOURCE` | XLSX (no XLSM), CSV | 10 MB unless module says otherwise | work | no | importer |
| `IMPORT_ERROR_REPORT`, `EXPORT_RESULT`, `REPORT_OUTPUT` | XLSX, PDF, TXT, ZIP | 200 MB | work | no | producer |
Rejected always: SVG, HTML, JS, executables, archives uploaded by users, macro-enabled Office files, files whose extension and magic bytes disagree.

## 3. Upload / download protocol
1. BFF → `FileService/CreateUpload{purpose, file_name, content_type, size, sha256}` → platform validates purpose rules → returns `upload_id`, presigned PUT URL (5 min, conditions: exact length + content type).
2. Browser PUTs the bytes to MinIO through the same origin reverse-proxy path `/files/...` (CSP keeps `connect-src 'self'`).
3. BFF → `CompleteUpload{upload_id}` → platform: HEAD object, verify size + SHA-256, read first 8 KB for magic bytes, image dimensions for signatures, ClamAV `INSTREAM` scan (clamd sidecar). Status `READY` or `REJECTED` (object deleted) with Thai reason (`ไฟล์ไม่ตรงกับชนิดที่อนุญาต`, `ไฟล์มีขนาดเกินกำหนด`, `ตรวจพบไฟล์ไม่ปลอดภัย`).
4. Owner service validates the file ids synchronously (`FileService/GetFile`: READY, allowed purpose, uploaded by the same user) **before** committing its record, and in the same transaction writes `FileAttachRequested{file_ids, owner_service, owner_type, owner_id}` (or `FileDetachRequested` on removal) to its outbox (topic `platform.file-command.v1`, `spec/15 §6`); platform's consumer attaches idempotently. A failed save therefore never attaches a file. Unattached READY uploads are deleted after 24 h.
5. Download: client asks the **owner** service (which checks permission + project scope) → owner calls `GetDownloadUrl{file_id, ttl≤300 s, disposition}` → BFF returns 302. Every download is logged in `file_access_log(file_id, user_id, at, ip, purpose)`.
6. Server-generated files (PDF/Excel/TXT) are written by the producer through `FileService/PutObject` (server stream of chunks) and returned as file ids.

## 4. Notifications and document inbox
Legacy model kept and extended:

| Field | Meaning |
|---|---|
| `topic` | title (Thai), ≤ 200 chars |
| `description` | body text (Thai), plain text with simple Markdown links |
| `redirect_to` | in-app path, e.g. `/ar/invoice/<id>` |
| `notification_type` | ≤ 20 chars code (e.g. `INV_CANCEL_REQ`, `COA_APPROVAL`, `CARD_AUTO_FAIL`, `FIN_REPORT`) |
| `ref_id` | related document id |
| `target` | user ids and/or project code + role codes (+ include all-project users) — fanned out to one row per user |
| `attachments` | file ids (inbox documents) |
| `severity` | `INFO`, `ACTION_REQUIRED`, `WARNING` |

- Producers write `NotificationRequested` (template code + params, target, attachments, optional `dedup_key`) to their outbox in the business transaction (topic `platform.notification-command.v1`, `spec/15 §6`) — a notification is sent only if the business change committed. Platform's consumer resolves the target to users (`identity`), stores one row per user, and broadcasts `NotificationCreated` on `platform.notification-push.v1`; every platform replica reads that topic without a consumer group and pushes to the `Subscribe` streams it holds; BFF relays via SSE. (Legacy used PostgreSQL `LISTEN/NOTIFY` channel `notification_created` for the same purpose.)
- UI: bell with unread count; panel grouped `ต้องดำเนินการ` / `แจ้งให้ทราบ`; mark read / read all / delete; full page `/notifications` with filters.
- **Document inbox**: notifications with attachments appear under `กล่องเอกสาร` (e.g. financial report package sent to a project, auto-recognize failure Excel). For recipients **outside** the company (project committee), phase 2 resident portal provides the same inbox; until then documents are downloaded by staff.
- Optional SMTP: if `SMTP_ENABLED=true`, notifications whose type is listed in `smtp_enabled_types` are also emailed (own relay, DKIM signed, TLS). Default **off**.
- Templates: every legacy email (subject + body) is a notification template in `platform.notification_template` (code, Thai subject, Thai body with `{{placeholders}}`); module specs give the exact texts.

### 4.1 Notification catalogue (every legacy e-mail / in-app notice → v2 template)
Subjects are the legacy texts (`%s` = placeholder). Recipients become role/project targets. Bodies: copy from the legacy sender code named in the last column.
| Code | Legacy subject / topic | Trigger | Recipients (v2) | Legacy source |
|---|---|---|---|---|
| `INV_CANCEL_REQ` | `Notification : ขออนุมัติยกเลิกใบเแจ้งหนี้ %s โครงการ %s` (keep legacy typo only in the archive copy; v2 text `ขออนุมัติยกเลิกใบแจ้งหนี้`) | invoice cancel request (status 7) | RMs of the project | invoice-service cancel |
| `REC_CANCEL_REQ` | `Notification : ขออนุมัติยกเลิกใบเสร็จรับเงิน %s โครงการ %s` | cross-month receipt cancel request | accounting roles of the project + RM | receipt-service |
| `APPROVAL_REQ` | `Notification : ขออนุมัติ%s ของโครงการ %s` | contract request / PO step / petty cash step / advance step waiting | next approver role(s) | master contract approval template, AP |
| `COA_APPROVAL` | `ขออนุมัติผังบัญชี …` | COA created/edited as DRAFT | holders of `coa-account:approval` | gl-service COA |
| `CARD_AUTO_RESULT` | `[Card Recurring] รับรู้อัตโนมัติ %s %s` | auto-recognise job finished with failures/errors | Accounting, SeniorAccounting, AccountingManager | gl-service `card_recurring_auto_recognize_run.go` |
| `CARD_AUTO_FAIL` | `Notification : แจ้งเตือนโครงการที่ไม่สามารถ Auto รับรู้การ์ดได้` (+ Excel) | same, failed projects list | same | same |
| `CARD_SYNC_FAIL` | v2 only — legacy showed the same text as a warning in the PO approve/edit response: `สร้าง/แก้ไข Card Recurring ไม่สำเร็จ: %s` or `ยกเลิก Card Recurring ไม่สำเร็จ: %s` | ledger rejected a PO card upsert/cancel (`spec/24 §4.1`) | the acting user | AP `purchase_order_card_recurring.go` |
| `FIN_REPORT` | `Report : {project} งบฐานะการเงินและหมายเหตุประกอบวันที่ {dd/MM/yyyy}` (+ PDF) | approved package delivered | project inbox (staff; committee in phase 2) | gl/report-accounting |
| `PV_DOC` | `Report:ใบสำคัญจ่าย โครงการ %s` | PV e-mail | Finance inbox; vendor e-mail if SMTP | AP PV |
| `PV_CREDITOR` | ` Report:รายงานนำส่งเจ้าหนี้ครบกำหนด ? โครงการ %s` | creditor remittance | same | AP PV |
| `WHT_CERT` | `Report:นำส่งข้อมูลภาษีหัก ณ ที่จ่าย โครงการ %s` | WHT certificate | same | AP PV |
| `INVOICE_DOC` | `ใบแจ้งหนี้เลขที่ %s` / `ใบแจ้งหนี้เลขที่ %s ถึง %s` | send invoices | owners' inbox (phase-2 portal); customer e-mail if SMTP | invoice-service |
| `INV_ASYNC_DONE` / `INV_ASYNC_FAIL` | `สร้างใบแจ้งหนี้โครงการ %s สำเร็จ` / `สร้างใบแจ้งหนี้โครงการ %s ไม่สำเร็จ`; `ดาวน์โหลดใบแจ้งหนี้สำเร็จ` / `ไม่สำเร็จ` | async create / print finished | requesting user | invoice-service |
| `PC_LIMIT_60` | `แจ้งเตือนวงเงินสดย่อยคงเหลือน้อยกว่า 60% ของ โครงการ %s` | voucher pushes usage past 60 % | VM/BM, RM of the project | AP petty cash |
| `PC_NO_DOC` | `ข้อมูลโครงการที่ไม่มีการสร้างเงินสดย่อย ประจำเดือน%s` | job 20 | Accounting | scheduler |
| `CHEQUE_LOW` | `แจ้งเตือนเช็คใกล้หมด ประจำวันที่ %s` | job 19 | Finance | scheduler |
| `CONTRACT_EXPIRE` | `แจ้งเตือนสัญญา%sใกล้หมด ของโครงการ %s %s` | job 21 | project staff + RM | scheduler |
| `ADV_PENDING_CLEAR` | `แจ้งเตือน เงินทดรองจ่ายที่รอเคลียร์ โครงการ %s %s` | job 22 | payee, RM, Director | scheduler |
| `REPORT_STATEMENT` | `ข้อมูลรายงาน Statement ณ วันที่ %s` | job 23 | Finance | scheduler |
| `REPORT_INV_LOWRISE` | `ข้อมูลรายงานใบแจ้งหนี้แนวราบ ประจำวันที่ %s` | job 24 | configured roles | scheduler |
| `REPORT_COMMON_FEE` | (legacy `domain.CommonFeeCollectionSubject`) | job 25 | configured roles | scheduler |
| `PROJECT_NEW` | `แจ้งโครงการใหม่ประจำวันที่ %s` | project created/imported (legacy: CRM daily) | AdminAF, Accounting | master |
Each template is seeded in `platform.notification_template`; tests assert the rendered subject for one example per code.

## 5. Audit viewer
Every service writes `audit_log` in the business transaction (authoritative copy) and, in the same transaction, `AuditRecorded` to its outbox (topic `<svc>.audit.v1`). Platform's consumer `platform.audit-index` stores it in `platform.audit_event` (id = source audit id, so re-delivery is ignored). `AuditService/Search` queries `audit_event` by entity, user, project, date range, action (indexes in `spec/db/60_platform.sql`). Auditor and AdminAF only. Export to Excel (≤ 50,000 rows). A reconciliation job (`AUDIT_INDEX_RECONCILE`, daily) compares per-service daily counts with `audit_event` and reports gaps in the job summary.

## 6. Retention (PDPA + Thai accounting law)
| Data | Keep | Then |
|---|---|---|
| Accounting documents, JV, attachments (*archive* purposes) | 10 years after fiscal year end (law requires ≥ 5; company policy may extend) | delete after approval workflow by AdminAF |
| Audit logs | 10 years | archive to cold storage |
| Notifications | 1 year | delete |
| Work files (imports, exports, reports) | 7 days | lifecycle delete |
| Keycloak events | 90 days in Keycloak, 2 years in log store | delete |
| Personal data of former residents (no open balances) | per company PDPA policy (default 10 years after last transaction) | anonymise |

## 7. Acceptance tests
1. Upload a 3 MB PNG as `USER_SIGNATURE` → rejected (`ไฟล์มีขนาดเกินกำหนด`); 600×600 → rejected.
2. Upload `invoice.pdf` that is HTML → rejected; EICAR → rejected and object deleted.
3. Download URL expires after 5 minutes; user without project scope gets 403 from the owner service.
4. Notification to project P role RM reaches only RMs of P (+ all-project RMs when flagged); two browser tabs receive it live.
5. With SMTP disabled no outbound connection is attempted (verified with network policy logs).
