# 08 — Background jobs catalogue

> **สรุป (TH):** รายการงานเบื้องหลังทั้งหมดของ v2 (เวลาไทย) ว่าอยู่ service ไหน รันเมื่อไร ทำอะไร
> งานที่เคยส่งข้อมูลออกนอกระบบ (CRM/Smart World/Site Service ผ่าน Kafka/RabbitMQ ของระบบภายนอก) ถูกตัดทิ้ง อีเมลแจ้งเตือนเปลี่ยนเป็นแจ้งเตือนในระบบ
> งานหนักแบบ **fan-out** แตกเป็นงานย่อยรายโครงการผ่าน Kafka work topic ให้หลายเครื่องช่วยกันทำ (ผลลัพธ์ทางธุรกิจเหมือนรันทีละโครงการ)

Common rules (`spec/01 §9`): advisory lock per job (only one replica schedules), `job_execution` row per attempt, per-item isolation, manual trigger `JobService/RunJob` (AdminAF; AccountingManager for accounting jobs), schedules editable in `job_schedule` table, default enabled in production only when `SCHEDULE_ENABLE=true`.
Mode **fan-out** (marked *FO* below): the scheduler writes one `job_execution_item` per project and publishes `JobWorkItem`s to `<svc>.work.v1`; workers on all replicas run the per-project use case (same per-candidate transactions and idempotency keys as a sequential run); the last item closes the execution (`spec/15 §7.1`). Jobs without *FO* run in the scheduling replica.

## 1. Jobs
| # | Job code | Service | Default schedule | What it does | Spec |
|---|---|---|---|---|---|
| 1 | `AR_CUSTOMER_AUTO_INVOICE` | receivable | `0 6 * * *` | *FO* stamp first auto-invoice date (move-in + 1) and create common-fee invoices rounds 1–2 for new owners | 21 |
| 2 | `AR_WATER_INVOICE` | receivable | `0 1 2 * *` | *FO* one project-wide water invoice per AP high-rise developer project to the AP invoice customer (meter differences × water rate) | 21 |
| 3 | `AR_VACANT_UNIT_COMMON_FEE` | receivable | `0 2 2 * *` | *FO* one project-wide common-fee invoice for vacant/shop-AP units + transfer-month differences, to the AP invoice customer | 21 |
| 4 | `AR_FINE_INVOICE` | receivable | `1 0 3 * *` | *FO* fines + collection fees for overdue invoices | 21 |
| 5 | `AR_CONTRACT_INVOICE` | receivable | `0 1 * * *` | *FO* invoices from due AR contract installments, one invoice per contract + posting date | 21 |
| 6 | `AR_UPDATE_OVERDUE` | receivable | `0 1 * * *` | WAITING/PARTIAL past due → OVERDUE | 20 |
| 7 | `AR_IMPORT_INVOICE_PROCESS` | receivable | `*/30 * * * *` | process queued AR import batches | 23 |
| 8 | `AR_RETRY_PROCESSING_INVOICES` | receivable | `*/1 * * * *` | resume async invoice create/cancel jobs left in PROCESSING after a crash | 20 |
| 8b | `AR_RETRY_PROCESSING_CANCELLATIONS` | receivable | `*/20 * * * *` | finish bulk cancel-all invoice operations stuck in PROCESSING (legacy `RETRY_PROCESSING_CANCEL_INVOICES`) | 21 |
| 9 | `AR_AUTO_PO_INVOICE` | receivable | `*/30 * * * *` | process pending auto-PO invoice requests recorded by the consumer of `payable.auto-po.v1` (retry cadence of legacy): project-wide developer invoice per auto-PO period (amounts copied from POs, COA remap by parameter `PO/AUTO_INVOICE`) | 21 |
| 10 | `AP_CONTRACT_PO` | payable | `0 1 * * *` (batch 100 posting-date groups, legacy cap) | *FO* POs from AP contract installments due | 24 |
| 11 | `AP_AUTO_PO_SERVICE_REPAIR` | payable | `0 9 25-31,1 * *` | *FO* **replaces Site-Service pull**: for low-rise AP projects, reads the month's service (S001) and repair (R001) vendor payments recorded **in Asset Flow** (`spec/24 §auto-PO`), creates one PO per category split by the period's developer/juristic ratio, leaves it at `รออนุมัติโดยบัญชี`; marks the period complete when both categories succeeded | 24 |
| 12 | `CARD_RECURRING_AUTO_RECOGNIZE_AP_NON_JURISTIC` | ledger | `0 22 3 * *` | *FO* | 31 |
| 13 | `CARD_RECURRING_AUTO_RECOGNIZE_AR` | ledger | `0 22 4 * *` | *FO* | 31 |
| 14 | `CARD_RECURRING_AUTO_RECOGNIZE_AP_JURISTIC` | ledger | `0 22 7 * *` | *FO* | 31 |
| 15 | `FIN_REPORT_DRAFT_LANE` | report | `*/5 * * * *` | build first package for DRAFT requests → WAITING_APPROVE / UNSUCCESS | 32 |
| 16 | `FIN_REPORT_DELIVERY_LANE` | report | `*/5 * * * *` | build signed package for WAITING_SENDMAIL → deliver to project inbox (+SMTP if on) → APPROVE | 32 |
| 17 | `GL_AUTO_CLOSE_SPECIAL_PERIOD` | ledger | `0 0 * * *` | close all special-opened periods | 29 |
| 18 | `LEDGER_POSTING_SWEEPER` | ledger | every 1 min | resolve PENDING postings > 2 min (`spec/01 §4.4`) | 28 |
| 19 | `ALERT_CHEQUE_DEPLETION` | payable | `0 8 * * *` | notify Finance when an active cheque lot has fewer remaining cheques than parameter `CHEQUE/LOW_STOCK_THRESHOLD` (legacy default 20); title `แจ้งเตือนเช็คใกล้หมด ประจำวันที่ {dd/MM/yyyy}` | 25 |
| 20 | `ALERT_PROJECT_WITHOUT_PETTY_CASH` | payable | `0 9 5 * *` | notify Accounting of projects without a petty-cash document this month; title `ข้อมูลโครงการที่ไม่มีการสร้างเงินสดย่อย ประจำเดือน{month}` | 27 |
| 21 | `ALERT_CONTRACT_EXPIRATION` | master | `0 7 * * *` | notify project staff + RM of AP/AR contracts near expiry; title `แจ้งเตือนสัญญา{AR/AP}ใกล้หมด ของโครงการ {code} {name}` | 13 |
| 22 | `ALERT_ADVANCE_PENDING_CLEAR` | payable | `0 8 * * *` | notify of advance payments waiting to be cleared; title `แจ้งเตือน เงินทดรองจ่ายที่รอเคลียร์ โครงการ {code} {name}` | 27 |
| 23 | `REPORT_BANK_STATEMENT_DAILY` | report | `0 8 * * *` (off by default) | statement report for date window (legacy `26-17`) to Finance inbox; title `ข้อมูลรายงาน Statement ณ วันที่ {dd/MM/yyyy}` | 33 |
| 24 | `REPORT_INVOICE_HORIZONTAL_DAILY` | report | `0 9 * * *` | low-rise invoice report Excel to inbox; title `ข้อมูลรายงานใบแจ้งหนี้แนวราบ ประจำวันที่ {dd-MM-yyyy}` | 33 |
| 25 | `REPORT_COMMON_FEE_FOLLOW_UP_DAILY` | report | `0 9 * * *` | common-fee collection follow-up Excel to inbox | 33 |
| 26 | `OUTBOX_PURGE` | every service | `0 3 * * *` | delete published outbox rows > 7 days | 15 |
| 26b | `INBOX_PURGE` | every consuming service | `30 3 * * *` | delete inbox rows > 30 days | 15 |
| 26c | `REF_DATA_RECONCILE` | master, ledger, identity | `0 4 * * *` | compare reference-topic snapshots with consumers' `ref_*` stats (`MessagingAdminService/GetRefStats`); re-publish snapshots of mismatching entities | 15 |
| 26d | `REF_DATA_REPUBLISH` | master, ledger, identity | manual only | re-publish snapshots of all entities (after Kafka loss or for a new consumer) | 15 |
| 26e | `AUDIT_INDEX_RECONCILE` | platform | `0 5 * * *` | compare per-service daily `audit_log` counts with `audit_event`; report gaps | 06 |
| 27 | `PLATFORM_FILE_GC` | platform | `0 * * * *` | delete unattached uploads > 24 h | 06 |
| 28 | `IDENTITY_AUTHZ_CACHE_WARMUP` | identity | on start | — | 04 |

Legacy job → v2 mapping (cut): `sync-important-phones` (Smart World) → phone directory edited in Asset Flow (`spec/11`); `bill-payment-alert` (Kafka to Smart World) → phase-2 resident portal notification; `site-service-master-data-sync` → job 11 + in-app vendor/work-category masters; CRM master sync, project CRM outbox, AP Kafka consumers, SSM project/user consumers and daily job → replaced by in-app user/scope management (`spec/04`) and masters (`spec/11–13`).

## 2. Legacy references for exact content of alerts
`scheduler-service/internal/core/services/send_mail_service.go`, `invoice_horizontal_mail.go`, `bank_statement_mail.go`, `common_fee_collection_mail.go`, `common_fee_collection_report.go`, `internal/core/jobs/*.go`. Each alert keeps the legacy subject text and table columns; recipients become role/project based notification targets (legacy used parameter e-mail lists → v2 parameter lists of **roles**).

## 3. Acceptance tests
1. Two replicas start a job at the same minute → exactly one `job_execution` RUNNING.
2. One failing project in job 1 does not stop other projects; summary lists it.
3. Manual trigger by unauthorized role → denied.
4. Job schedule changed in UI → effective at next minute without restart.
5. Fan-out job with 3 replicas and 100 projects: every project processed exactly once; killing one replica mid-run does not lose or duplicate items (redelivery + idempotency keys); the execution closes with the aggregated summary.
