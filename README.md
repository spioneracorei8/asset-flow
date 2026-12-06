# Asset Flow — ชุด Prompt + Specification สำหรับสร้างระบบใหม่

ชุดนี้ใช้สั่ง AI (รุ่นไหนก็ได้ เช่น Claude, GPT, Gemini หรือ AI ที่รันในเครื่อง) ให้สร้าง **Asset Flow** — ระบบใหม่ที่มาแทน **NitiFlow** (ระบบเดิม ในเอกสารเรียกว่า "legacy")
โดย **กติกาธุรกิจเหมือนระบบเดิมทุกข้อ** แต่ใช้เทคโนโลยีและโครงสร้างใหม่ตามที่กำหนด

ชื่อเรียก: ชื่อระบบ `Asset Flow`, รหัสทางเทคนิค `assetflow` (proto package, Go module, Keycloak realm, database, cert OU), ตัวย่อ `af` (bucket, cookie), repo `asset-flow/` — ส่วนที่อ้างถึงระบบเดิม (role code `SSM_NitiFlow_*`, path โค้ดเดิม) ยังใช้ชื่อเดิม; โฟลเดอร์ชุดเอกสารนี้ชื่อ `asset-flow-system/` (เดิม `nitiflow-system/`)

| เรื่อง | ระบบใหม่ |
|---|---|
| Backend | Go (latest) แยก microservices โครงสร้าง **clean architecture** (entity → usecase → adapter → infrastructure) คุยกันด้วย gRPC (proto) |
| Message broker | **Apache Kafka 4.4** (ภายใน Asset Flow เอง) สำหรับงาน async ที่ถี่มาก: ยืนยันการลงบัญชี, แจ้งเตือน, audit, การ์ด, งานรอบเดือนแบบกระจายหลายเครื่อง — เขียนผ่าน outbox ใน transaction เดียวกับข้อมูล จึงไม่หายไม่ซ้ำ |
| Frontend | Next.js (latest) ทำหน้าที่ BFF — token ไม่ออกไปถึง browser |
| ฐานข้อมูล | PostgreSQL 18 แยก schema ต่อ service + read replica สำหรับรายงาน; **ทุกตารางมี PK ชื่อ `id`** |
| Login | Keycloak (ตั้งค่าเข้มงวด, MFA สำหรับสิทธิ์สูง) แทน AP SSO |
| ไฟล์ | MinIO (S3) ผ่าน service `platform` ตรวจไวรัส/ชนิดไฟล์จริง |
| การเชื่อมระบบอื่น | **ตัดออกทั้งหมด** (CRM, Smart World, Site Service, SSM, asset-management ที่เคยส่งผ่าน Kafka/RabbitMQ ของระบบอื่น, AP Mail, BEAM) — อีเมลเปลี่ยนเป็นแจ้งเตือนในระบบ; Kafka ของ v2 ใช้ภายในเท่านั้น |
| หน้าจอ | เรียบง่าย ตัวอักษรเริ่ม 18px ปรับใหญ่ได้ 3 ระดับ เลือกสีธีมเองได้ ผ่าน WCAG 2.2 AA |
| Phase 2 | ออกแบบไว้แล้ว 11 โมดูล (`spec/40-phase2.md`) |

## โครงสร้างโฟลเดอร์
```
asset-flow-system/
  00-MASTER-PROMPT.md      ← วางทุกครั้งที่เริ่ม session ใหม่กับ AI (คู่กับ prompts/_COMMON.md)
  README.md                ← ไฟล์นี้
  spec/                    ← ข้อกำหนดทั้งหมด (สัญญาที่ AI ต้องทำตาม)
    00 ภาพรวม/คำศัพท์ · 01 สถาปัตยกรรม · 02 กติกาเขียนโค้ด · 03 ความปลอดภัย/Keycloak · 04 สิทธิ์
    05 UX/UI · 06 ไฟล์/แจ้งเตือน (+ catalogue อีเมลเดิมทุกตัว) · 07 เลขที่เอกสาร · 08 งานเบื้องหลัง · 09 gRPC · 10 ฐานข้อมูล/ย้ายข้อมูล
    14 พารามิเตอร์ (mas_param) + ตาราง lookup ทั้งหมด · 15 Kafka (topic, outbox/inbox, ความปลอดภัย, คิวงาน)
    11–13 ข้อมูลหลัก · 20–23 รายรับ · 24–27 รายจ่าย · 28–32 บัญชี · 33 รายงาน · 34 เอกสารพิมพ์ · 35 หน้ารายการที่ต้องทำ
    40 Phase 2
    db/        ← DDL PostgreSQL (ทดสอบรันบน PostgreSQL 18.7 แล้ว)
    proto/     ← ไฟล์ .proto ทั้ง API และ event ของ Kafka (ผ่าน buf lint/build และ compile Go 1.27 แล้ว)
    keycloak/  ← realm export (import เข้า Keycloak 26.8.2 และทดสอบ token แล้ว)
  prompts/                 ← คำสั่งทีละขั้น P00 → P16 (+ แม่แบบ Phase 2) และ _COMMON.md (กติกากลาง/DoD/handoff/การแบ่ง session)
  checklists/              ← QA gates, ความปลอดภัย, cut-over, go-live, traceability, ข้อขัดแย้ง/สิ่งที่ต้องตัดสินใจ, บันทึกการทดสอบ, requirements-compliance (ไล่ prompt แรกทีละข้อ), legacy-baseline (commit ระบบเดิมที่ spec อ้างอิง + วิธีเช็ก drift)
  _research/               ← โน้ตที่สรุปจากการอ่านโค้ดเดิม (ใช้อ้างอิง ไม่ใช่ข้อกำหนด)
    audit/                 ← สคริปต์ตรวจ: validate_ddl.sh, check_refs.py, legacy_drift.sh + log การตรวจแต่ละรอบ
```

## วิธีใช้ (ทีละขั้น)
1. **เตรียม**: ให้ AI ทำงานในโฟลเดอร์ `develop/` ที่มีทั้ง `asset-flow-system/` และโค้ดเดิม (`api/`, `web/backoffice/`, `scaffold/`) เพราะ spec อ้างถึงไฟล์โค้ดเดิมเป็นแหล่งรายละเอียด
2. **อ่าน `checklists/conflicts-and-decisions.md`** — หัวข้อ §C ตัดสินแล้วใน §D/§E (เจ้าของมอบหมาย) ถ้าจะเปลี่ยน ให้แก้ก่อนเริ่ม
   **ก่อนเริ่มทุกขั้น:** `git fetch` ทุก repo ระบบเดิม แล้วรัน `bash _research/audit/legacy_drift.sh` — ถ้ามี commit ใหม่หลัง baseline (`checklists/legacy-baseline.md`) ต้องอัปเดต spec ก่อน (ระบบเดิมยังแก้อยู่ทุกวัน)
3. เปิด session ใหม่กับ AI → วาง `00-MASTER-PROMPT.md` + `prompts/_COMMON.md` → ตามด้วยไฟล์ prompt ขั้นนั้น เช่น `prompts/P00-repo-bootstrap.md` (แต่ละขั้นแบ่งเป็น session A, B, C… ทำทีละ session)
4. ให้ AI ทำงานจนครบ "Acceptance" ของขั้นนั้น แล้วตรวจตาม `checklists/qa-gates.md` ก่อนไปขั้นถัดไป
5. ถ้า session เต็มกลางทาง ให้สั่ง AI เขียน `docs/HANDOFF.md` แล้วเปิด session ใหม่ วาง master prompt + prompt ขั้นเดิม + บอกให้อ่าน HANDOFF
6. ลำดับแนะนำ: P00 → P01 → P02 → P03 → P04 → P05 → P06 → P07 → P08 → P09 → P10 → P11 → P12 → P13 → P14 → P15 → P16 (Phase 2 ใช้ `prompts/P2x-phase2-template.md` หลังขึ้นระบบแล้ว)

## สิ่งที่ตรวจจริงแล้วระหว่างทำชุดนี้ (รายละเอียด `checklists/validation-log.md`)
- realm Keycloak: import ผ่าน, token ES256 มี `aud=assetflow-api` + `emp_code`, รหัสผ่านอ่อนถูกปฏิเสธ, ล็อกหลังผิด 5 ครั้ง
- DDL: รันครบทุก schema บน PostgreSQL 18.7, ทุกตารางมี PK ชื่อ `id` (ตรวจด้วย query จาก catalog), 56 การทดสอบ constraint ผ่าน (งวดซ้อน, ช่วงเช็คซ้อน, JV ไม่ดุล, ลูกค้าปิดใช้งานไม่ต้องมีเหตุผล, brand/developer, outbox/inbox/dead letter ฯลฯ), สิทธิ์ข้าม schema ถูกปฏิเสธ, ออกเลขเอกสารพร้อมกัน 50 รายการไม่ซ้ำไม่ข้าม (สคริปต์ `_research/audit/validate_ddl.sh`)
- proto: buf lint/build/format ผ่าน, generate Go/TS แล้ว compile ด้วย Go 1.27.4 ผ่าน, ทดสอบห่อ event ใน `EventEnvelope` แล้วแกะกลับได้
- Kafka 4.4.0: config dev (สร้าง topic, ส่ง/รับ, topic ที่ไม่ประกาศถูกปฏิเสธ) และ config ความปลอดภัย mTLS + ACL (service ที่ไม่มีสิทธิ์ถูกปฏิเสธ, ไม่มี cert ต่อไม่ได้) รันจริงผ่าน

## ผลตรวจความครบถ้วน (audit 3 ธ.ค. 2569)
- เทียบกับระบบเดิม: หน้าจอ 113 หน้า (รอบ 4: 115 หน้า) map ครบ 0 ตกหล่น, route backend 732 บรรทัด map ตามกลุ่มครบ (ส่วนที่เชื่อมระบบภายนอกระบุว่าตัด), cron ทุกตัว, parameter (`mas_param`), อีเมลเดิมทุก subject, PDF/Excel export ทุกตัว
- แก้ข้อผิดพลาดที่เจอ: งานค่าน้ำ/ค่าส่วนกลางห้องว่าง/ค่าส่วนกลางอัตโนมัติ/ใบแจ้งหนี้จาก Auto-PO/สัญญารับ เขียนใหม่ตามโค้ดเดิม, สถานะฟ้องร้อง, ประเภทที่อยู่และประเภทผู้อยู่อาศัย, BU ของ Auto-PO
- เพิ่มส่วนที่ขาด: import มิเตอร์น้ำ, ยกเลิกหักรับล่วงหน้า, หลักฐานการจ่าย PO, แก้ไขรับล่วงหน้านำเข้า, เลขเอกสารแบบ block, catalogue พารามิเตอร์/lookup, catalogue แจ้งเตือน, รายการ Excel export
- ตรวจอัตโนมัติ: cross-reference ระหว่าง spec 0 จุดเสีย, ชื่อ RPC ตรง proto, ทุก acceptance section มี prompt รับผิดชอบ, DDL รันผ่านใหม่บน PostgreSQL 18
- สุ่มตรวจ spec ที่เขียนจาก PRD เทียบโค้ด: เจอและแก้เพิ่ม (import ยอดยกมาไม่ลง GL, กฎตรวจ AR import, รหัสผู้จำหน่าย V01/V02/V03, การ์ด to-do ที่ระบบเดิมยังไม่ได้ทำ)
- รายละเอียด: `_research/audit/findings.md`, `checklists/traceability.md`, `checklists/conflicts-and-decisions.md`

## ผลตรวจรอบ 2 (3–4 ธ.ค. 2569)
- ไล่ prompt แรกของเจ้าของระบบทีละข้อ → `checklists/requirements-compliance.md` (role prompt §1–§9 + ความต้องการ 20 ข้อ พร้อมตำแหน่งที่รองรับใน package) และเขียน `00-MASTER-PROMPT.md` ใหม่ให้มีขั้นตอนทำงาน 7 ขั้น, กฎ 13 ข้อ, รายงานแยก 4 หมวด (ข้อเท็จจริงจากโค้ด / logic ที่ทดสอบแล้ว / ข้อสันนิษฐาน / คำถาม)
- เพิ่มตามที่สั่ง: Apache Kafka (`spec/15`), PK ชื่อ `id` ทุกตาราง, Go แบบ clean architecture (`spec/02 §1`)
- ตรวจ spec เทียบโค้ดทีละประโยค: 11, 13, 21 (การ์ด), 23, 24 (การ์ด/ผู้รับเงินเป็นลูกค้า), 25, 27, 29, 30, 32 — แก้จุดที่ไม่ตรงโค้ดทั้งหมด รายละเอียดใน `_research/audit/round2-log.md`
- ข้อที่เคยค้าง (C-17, C-18, B-5, B-8, B-10, B-11, B-13, C-1, C-10, B-16/17) ตัดสินแล้วตามที่เจ้าของมอบหมาย (4 ธ.ค. 2569) — ดู `checklists/conflicts-and-decisions.md` §D

## ผลตรวจรอบ 3 (4 ธ.ค. 2569)
- เปลี่ยนชื่อระบบใหม่เป็น **Asset Flow** ทั้งชุด แล้วทดสอบซ้ำ: DDL, proto, Keycloak realm `assetflow`, Kafka mTLS — ผ่านทั้งหมด
- ตรวจข้อความไทย/อังกฤษและรหัส error ทุกตัวใน spec (700+ ตัว) เทียบโค้ดเดิมแบบอัตโนมัติ + อ่านเพดาน/กฎที่เหลือ — แก้จุดที่ไม่ตรง เช่น เลขเอกสารเกิน 9999 ระบบเดิมไม่บล็อก, ชื่อ profile ผ่านรายการ, ชื่อ parameter `OVERPAY_NONVAT`, ข้อความใบแจ้งหนี้ห้องว่าง, การสร้างใบแจ้งหนี้จาก draft เป็น background เสมอ
- เรื่องที่เคยรอเจ้าของระบบ ตัดสินแล้วตามที่มอบหมาย (`checklists/conflicts-and-decisions.md` §D)
- รายละเอียด: `_research/audit/round3-log.md`

## ข้อจำกัดที่ต้องรู้ (ตรงไปตรงมา)
- **ไม่มีชุด prompt ใดรับประกัน "100%" ได้** — ความพร้อมใช้งานจริงมาจากการทำตาม QA gates, UAT, การย้ายข้อมูลซ้อม 3 รอบ และ parallel run ตามที่กำหนดใน checklists
- ระหว่างทำชุดนี้ **ไม่ได้อ่านโฟลเดอร์ `develop/database/`** ตามที่เจ้าของระบบสั่ง ข้อมูลที่อยู่เฉพาะในฐานข้อมูลเดิม (ตาราง role↔permission, prefix เลขที่เอกสารบางตัว, รายการประเภทใบแจ้งหนี้ครบชุด) จึงให้ export ตอน P03/P15 พร้อม SQL ที่เตรียมไว้
- MinIO รุ่น community หยุดพัฒนาและไม่ออก image แล้ว (archived ก.พ. 2026) — ชุดนี้ยังใช้ MinIO ตามที่ต้องการ แต่ให้ build จาก source ที่ pin version หรือใช้ build ที่มีผู้ดูแล และเขียนโค้ดผ่าน S3 API เพื่อเปลี่ยน storage ได้ภายหลัง
- เวอร์ชันซอฟต์แวร์ตรวจเมื่อ 2 ธ.ค. 2569 — ขั้น P00 ให้ AI ตรวจเวอร์ชันล่าสุดอีกครั้งและ pin ไว้

## ผลตรวจรอบ 4 (6 ธ.ค. 2569) — ระบบเดิมเปลี่ยนหลังเขียน spec
- พบว่าโค้ดเดิมยังแก้ต่อเนื่อง (~80 commit ตั้งแต่ 28 พ.ย.) และโฟลเดอร์ในเครื่องหลายตัวอยู่ branch ส่วนตัวที่ตามหลัง `origin/develop` → ล็อก **baseline** commit ของทุก repo ไว้ที่ `checklists/legacy-baseline.md` + สคริปต์ `_research/audit/legacy_drift.sh` + กฎใน master prompt/`_COMMON.md`/P15/P16/go-live (D-11)
- ไล่ทุก commit หลัง 28 พ.ย. เทียบ spec แล้วแก้: หน้าใหม่ แบรนด์/ผู้พัฒนาโครงการ (spec/13 §2.1, ตาราง, เมนู, สิทธิ์), ใบแจ้งหนี้เลือกเจ้าของ ณ วันที่ใบแจ้งหนี้ + คำเตือนห้องที่ข้าม, ชื่อลูกค้า (คำนำหน้า is_space), Auto-PO invoice วันสิ้นเดือน, auto-clear เงินโอนรอตรวจสอบ (ยอดตรง/วันเวลาตรง ไม่ใช่ FIFO, cross bank ตัดบางส่วนได้), เงินสดย่อยค้าง (ยกเว้นร่างที่ WHT อนุมัติ), PV ยกเลิกคืนสถานะเงินทดรอง, PA ค่าบริหาร, รายการเช็คใน lot, ฐาน WHT ของ PO, งาน PO จากสัญญา (batch 100, แนบไฟล์), สิทธิ์อนุมัติคำขอ COA/สัญญา, vendor ซ้ำไม่นับที่ปิดใช้งาน, export ลูกบ้าน, รายงานแยกประเภททุกโครงการ ฯลฯ — รายละเอียด `_research/audit/round4-log.md`
- DDL แก้: customer เก็บ `customer_type_id`/`title_id`, ตัด CHECK เหตุผลปิดใช้งาน, ตาราง `brand`/`developer`, petty cash เลิกใช้ unique index (กฎอยู่ใน use case), `journal.is_cross_bank`; seed 62 เมนู 268 keys; proto `CustomerSnapshot` — ทดสอบซ้ำผ่านทั้งหมด
- ตัดสินใจเพิ่ม D-11…D-16 (`checklists/conflicts-and-decisions.md` §E)

