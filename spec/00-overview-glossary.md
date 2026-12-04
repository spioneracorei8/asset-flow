# 00 — Overview and glossary

> **สรุป (TH):** Asset Flow (ระบบใหม่แทน NitiFlow เดิม) คือระบบบัญชีและการเงินสำหรับนิติบุคคลอาคารชุด/หมู่บ้านจัดสรร (≈1,100 โครงการ, ≈240,000 ห้อง/แปลง,
> ≈254,000 ลูกค้า, ≈52,000 ผู้จำหน่าย) — รายรับ (AR), รายจ่าย (AP), บัญชีแยกประเภท (GL), ข้อมูลหลัก, รายงาน และสิทธิ์ผู้ใช้
> v2 สร้างใหม่ทั้งหมดโดยคงกติกาทางธุรกิจเดิมทุกข้อ

## 1. Business context
- Users: on-site staff (OnsiteAdmin, BM/VM), regional managers (RM), Director/PM, back office (BocSmart), accounting (officer → senior → manager → director), finance, legal, auditors, AdminAF.
- Flow summary: masters (project, units, owners, vendors, contracts) → AR (invoices by jobs or manually → receipts → auto-clear) → AP (PO → approvals → accounting accrual → PA → PV → cheque/transfer/text file) → GL (all documents post journals; adjustments; clearing; card recurring; period close) → reports and financial packages to projects.

## 2. Glossary (Thai ↔ English ↔ code)
| Thai | English | Code / where |
|---|---|---|
| โครงการ / นิติบุคคล | project / juristic person | `project`, status 4 = juristic registered |
| แนวสูง / แนวราบ | high-rise / low-rise | `project_type`, dimension 2 / 1 |
| ห้อง / แปลง / บ้านเลขที่ | unit / plot / house number | `unit.house_no` |
| ลูกบ้าน / เจ้าของร่วม / ผู้เช่า | resident / co-owner / tenant | `unit_customer.unit_customer_type_id` (legacy types, e.g. 1 owner, 4 Migrate, 5 AP Owner — `spec/12`) |
| ค่าส่วนกลาง | common fee | income COA param `INVOICE/COMMON_FEE` |
| ใบแจ้งหนี้ | invoice | `spec/20` |
| ใบลดหนี้ / ใบเพิ่มหนี้ | credit note / debit note | CN / DN |
| ค่าเบี้ยปรับ / ค่าติดตามทวงถาม | late fine / collection fee | `spec/21` |
| ใบเสร็จรับเงิน | receipt | `spec/22` |
| รับล่วงหน้า | advance received (deferred) | advance balance |
| ผ่านรายการ / ล้างรายการ | pass entry / clear open items | `spec/22 §4.1`, `spec/30` |
| เงินโอนรอตรวจสอบ | unidentified transfer (pending transfer) | `spec/30 §3` |
| ใบตั้งเบิก (PO) | purchase order / payable accrual request | `spec/24` |
| ตั้งหนี้ | accrue payable (accounting approval) | ACC-APPROVE, JV doc 31 |
| ใบอนุมัติจ่าย (PA) | payment approval | `spec/25` |
| ใบสำคัญจ่าย (PV) | payment voucher | `spec/25` |
| เงินสดย่อย | petty cash | `spec/27` |
| เงินทดรองจ่าย / เคลียร์ | cash advance / clearing | `spec/27` |
| ภาษีหัก ณ ที่จ่าย (WHT) / 50 ทวิ | withholding tax / WHT certificate | `spec/27 §5` |
| โอนภาษี | input-tax transfer | `spec/27 §4` |
| ทะเบียนเช็ค | cheque register | `spec/25 §3` |
| ผังบัญชี | chart of accounts | `spec/29` |
| ตั้งค่าคู่บัญชี | account-pair (GL) configuration | `spec/28 §3` |
| การตั้งค่าปิดงวด | month-end configuration | `spec/29 §3` |
| ปิดงวด / เปิดงวดพิเศษ | period close / special open | `spec/29 §1` |
| ปรับปรุงรายการ | adjusting entry (JV) | `spec/30` |
| Card Recurring / รับรู้ | amortisation card / recognise | `spec/31` |
| งบการเงิน | financial statements | `spec/32`, `spec/33` |
| พ.ศ. | Buddhist era (Gregorian + 543) | UI dates |
| คิวข้อความ / ตัวกลางส่งข้อความ | message broker / queue (Apache Kafka) | `spec/15` |
| outbox / inbox | transactional outbox (messages written with the business change) / consumer de-duplication table | `spec/15 §4–5`, `spec/db/01_common.sql` |
| topic / consumer group / partition key | Kafka stream / set of replicas sharing the work / key that keeps order | `spec/15 §6` |
| ข้อความที่ประมวลผลไม่สำเร็จ | dead letter | `dead_letter`, `spec/15 §5.3` |
| งานกระจาย | fan-out job (one work item per project) | `spec/15 §7.1`, `spec/08` |
| ชั้นของโค้ด (clean architecture) | entity → usecase → adapter → infrastructure | `spec/02 §1` |
| คีย์หลัก | primary key — always the column `id` | `spec/02 §4` |

## 3. Spec map
`01` architecture · `02` conventions · `03` security & Keycloak · `04` roles & permissions · `05` UI/UX · `06` platform · `07` numbering · `08` jobs · `09` gRPC · `10` data model & migration · `14` parameters & lookups · `15` messaging (Kafka) · `11–13` master · `20–23` AR · `24–27` AP (+`26` bank text files) · `28–32` GL · `33` reports · `34` printed documents · `35` to-do dashboards · `40` phase 2.
Every module spec lists its **legacy sources** (repository paths relative to `develop/`); when a rule is not written in the spec, the legacy **code** is authoritative, then the legacy PRD.
