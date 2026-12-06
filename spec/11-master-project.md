# 11 — Master: Project (โครงการ)

> **สรุป (TH):** ข้อมูลหลักโครงการทุกแท็บเหมือนเดิม (ทั่วไป, พื้นที่, กรรมการ, ใบต้นทาง, บัญชี, ระยะเวลาบัญชี, ประเภทรายรับ/รายจ่าย,
> สัญญาจ่าย/รับ, เบอร์โทร, บัญชีธนาคาร, ประวัติ) แต่เลิกรับข้อมูลจาก CRM — โครงการสร้างผ่าน import จาก Excel (หรือหน้าสร้างใหม่ของ v2)
> โครงการที่เคยมาจาก CRM (`crm_data_flg = 1`) ย้ายมาเป็น `source = CRM`; เมื่อ CRM ถูกตัด ฟิลด์ที่ CRM เคยเป็นเจ้าของจะแก้ได้ใน Asset Flow ตามสิทธิ์ (ตัดสินใจ D-1) ยกเว้นรหัสโครงการที่ยังแก้ไม่ได้

Owner: `master`. Legacy sources (code wins): `api/apis/master-service/internal/core/services/{master_project_impl,master_project_validation,master_project_coa_impl,cal_common_fee_impl,project_import_service}.go`, repositories `project_coa_repository_*.go`, `cal_common_fee_repository_impl.go`, `project_import_repository.go`, `project_accounting_period_repository_impl.go`; request structs `internal/core/request/project_request.go`; UI `web/backoffice/src/components/masterdata/project/**`; PRD `scaffold/docs/01-modules/master/master-project/prd.md`.
Messages below are copied from the legacy code. Where legacy returned an English validation text (`must be …`), the UI showed its own generic Thai message — keep the English reason in `ErrorInfo.reason`/field details and show the Thai UI message named in the section.

## 1. Project identity and classification
| Field | Rule (legacy column) |
|---|---|
| `id` | integer = legacy `mas_project.project_id` (business-visible in reports and document numbers) |
| `project_code` | ≤ 20 chars, unique among non-deleted; **never editable after creation** (legacy strips it from every general-info update; for CRM projects a change attempt → `403` `CRM AP project cannot update projectCode`) |
| `name_th`, `name_en` | both required, ≤ 100 chars |
| `company_id` | owning company (`บริษัท`) |
| `bu_id` | business unit (legacy `mas_bu`). Code-verified hard-coded ids: **1 = Low Rise AP** (auto-PO job candidates, `spec/24 §7`), **3 = high-rise BU** (PO VAT rule, `spec/24 §3`) → parameters `AUTO_PO/BU_ID` (default 1) and `PO/HIGH_RISE_BU_ID` (default 3) |
| `brand_id`, `developer_id`, `account_system_id` | required lookups (`general-info/brands`, `/developers`, `/account-systems`); brand and developer come from `master.brand` / `master.developer` (active, not deleted — `spec/13 §2.1`); the Excel import resolves them by name: trimmed, inner spaces collapsed, case-insensitive, active and not deleted (`บ้านกลางเมือง` is read as `Baan Klang Muang` — legacy `canonicalBrand`, `project_import_repository.go`) |
| `project_type` / `dimension_id` | `dimension_id` 1 = แนวราบ (low-rise), 2 = แนวสูง (high-rise), required; drives fine formulas, invoice types, water, ใบต้นทาง steps, posting key |
| `status_id` | required legacy statuses; **4 = นิติบุคคล (juristic)**: then juristic name (≤ 100) and juristic number (≤ 13) are required — `กรุณากรอกหมายเลขนิติบุคคล`, `กรุณากรอกชื่อนิติบุคคล` (blank or `-` counts as missing) |
| `is_active` | project active flag (`Status`) |
| `is_vat`, `vat_id` | VAT registration; `vat_id` required |
| `is_developer` | project still managed by the developer (posting key) |
| `profit_center`, `cost_center`, `fund` (เงินกองทุน) | legacy kept them read-only for CRM projects; v2 (D-1) lets holders of `project:general:update` edit them (audited); a missing profit center may be filled but not with blank |
| `source` | `CRM` (legacy `crm_data_flg = 1`, migrated), `IMPORTED` (legacy import, `crm_data_flg = 0`), `MANUAL` (v2 create screen) |
| `ap_invoice_customer_id` | `บริษัทที่เรียกเก็บคชจ.ปันส่วน` — the AP/developer customer that receives project-wide invoices (`spec/21 §2, §3, §6`); jobs skip the project when empty or inactive; may be cleared explicitly (legacy tracks field presence so an explicit null clears it) |
| `katsan_flag`, `smart_world_flag`, SMART Call Center flag | legacy service flags received from CRM, shown read-only; migrated as is, no behaviour in v2; new projects false |
| new-project notice | legacy e-mailed `แจ้งโครงการใหม่ประจำวันที่ {date}` for projects arriving from CRM; v2 sends notification `PROJECT_NEW` to AdminAF + Accounting when a project is created or imported |

Project creation: legacy had **no create endpoint** — projects came from CRM or from the Excel import (`spec/12 §5`, import defaults `status_id = 4`, `vat_id = 1`, `is_vat = true`, `crm_data_flg = 0`, `is_active = true`). v2 keeps the import and adds a create screen for AdminAF with the same required fields as the general tab (the CRM feed is cut; decision D-1).

## 2. Tabs and rules
### 2.1 ทั่วไป (general) — legacy `UpdateGeneralInfo`
- Fields (labels as legacy UI): รหัสโครงการ (read-only), ชื่อโครงการ (TH), ชื่อโครงการ (EN), บริษัท, BU, Brand, Developer, ระบบบัญชี, ประเภทโครงการ, สถานะโครงการ, Status, VAT, ชื่อนิติบุคคล, หมายเลขนิติบุคคล, วันที่จัดตั้งนิติ (`manage_juristic_start_date`; end date optional), วันที่รับมอบสาธารณูปโภค (`utility_delivery_date`), วันที่เริ่มต้นบริหาร (`manage_start_date`, required), วันที่สิ้นสุดบริหาร, เงินกองทุน, Profit Center, Cost Center, address (บ้านเลขที่/อาคาร/ถนน ≤ 100 required, แขวง/ตำบล, เขต/อำเภอ, จังหวัด, รหัสไปรษณีย์ — all required), เบอร์โทรติดต่อ (≤ 50), LINE ID, EMAIL (valid, ≤ 60), เลขประจำตัวผู้เสียภาษี (required, ≤ 13; legacy has **no checksum** check), Smart World / Katsan / SMART Call Center (read-only), วันที่แก้ไขล่าสุด / แก้ไขโดย.
- Date ranges: manage start ≤ manage end; juristic start ≤ juristic end.
- Documents (platform purpose `PROJECT_DOCUMENT`, each ≤ 10 MB): หนังสือรับมอบสาธารณูปโภค (`public-utility-document`, PDF/PNG/JPG/JPEG), หนังสือจัดตั้งนิติบุคคล (`juristic-establishment-document`, PDF/PNG/JPG/JPEG), brand logo (PDF/PNG/JPG/JPEG), project cover image (PNG/JPG/JPEG only). Legacy messages: `รองรับเฉพาะไฟล์ PDF, PNG, JPG, JPEG เท่านั้น`, `ขนาดไฟล์ต้องมากกว่า 0 และไม่เกิน 10MB`, `กรุณาระบุชื่อไฟล์`.

### 2.2 พื้นที่ (area) — legacy `UpdateAreaInfo` / `validateAreaInfoCalculations`
- Fields: total area, transferred area, remaining area, sales area, shop area, common area, juristic ratio %, developer ratio %, total units (decimal), transferred units, number of rooms (`no_of_rooms`), total shops, sales units, site-service total/transferred area (legacy; kept as data), plus v2 **monthly ratio history** (effective month, developer %, juristic % — replaces the Site Service feed; used by auto-PO `spec/24 §7`).
- Every decimal 0 … 999,999,999.99 (total units 0 … 99,999,999.99), at most 2 decimals; fields that are changed may not be emptied.
- transferred area + remaining area = total area (or site-service total area when that field is submitted) within 0.01; juristic % + developer % ≤ 100; transferred, remaining, sales, shop, common and site-service total area each ≤ total area (+0.01); transferred units, sales units, rooms, shops each ≤ total units; rooms + shops ≤ total units.
- `source = CRM`: legacy allowed only common area, shop area and total shops (`403` `CRM AP project can update only commonArea, shopArea, and totalShop`) because CRM owned the rest. **v2 (decision D-1):** CRM is cut, so these fields are editable by holders of `project:area:update`; each change audited with before/after.

### 2.3 กรรมการ (committee) — legacy committee-info + juristic-person-board
- Each member: ตำแหน่ง (board-position lookup, required — `positionId is required`), ลูกบ้าน (customer of the project, required — `customerId is required`), สถานะ (active/inactive), appointment document(s) (≥ 1 required — `appointment document is required`). House no., phone and e-mail are shown from the selected customer (read-only). "ดาวน์โหลดทั้งหมด" downloads all documents. No term dates exist in legacy.
- The whole list can be replaced (committee-info PUT) or members added/edited one by one (juristic-person-board). Legacy then pushed the customers to Smart World/CRM — cut.

### 2.4 ใบต้นทาง (common-fee source document) — legacy `cal_common_fee_*`
- Steps: low-rise (dimension 1) — ข้อมูลบริหารจัดการ (cal type 1) → ข้อมูลยื่นจดกรมที่ดิน (cal type 2, locked until type 1 exists) → แนบไฟล์ใบต้นทางลงนามครบถ้วน → Complete; high-rise (dimension 2) — ข้อมูลบริหารจัดการ → แนบไฟล์ใบต้นทางลงนามครบถ้วน → Complete. Rows: income/expense sections (low-rise) or expense/labour sections (high-rise) from the cal-common-fee master; summary of `อัตราค่าใช้จ่ายส่วนกลางที่เรียกเก็บกับลูกค้า` / `อัตราค่าบริการสาธารณะที่ยื่นจดกับกรมที่ดิน`.
- Saving creates a new **version** per (project, cal type): the active row is deactivated and the new one gets `version_no + 1`; history kept. The user must be in the project's scope.
- Rules: type 1 real common-fee rate must **equal** the project's common-fee rate (accounting tab) when that rate is set — v2 text `ค่าส่วนกลางไม่เท่ากับค่าส่วนกลางในข้อมูลบัญชีของโครงการ` (legacy `ค่าส่วนกลางไม่เท่ากับค่าส่วนกลางจากระบบ CRM AP` named the cut CRM; decision D-2); type 2 requires an active type 1 — `ไม่สามารถสร้างค่าส่วนกลางได้ เนื่องจากยังไม่มีข้อมูลบริหารจัดการ` — and its real rate must be ≥ type 1's — `ไม่สามารถสร้างค่าส่วนกลางได้ เนื่องจากข้อมูลยื่นจดกรมที่ดินน้อยกว่าข้อมูลบริหารจัดการ`.

### 2.5 บัญชี (accounting settings) — legacy `UpdateAccountingInfo`
- **ข้อมูลทางบัญชี**: อัตราจัดเก็บค่าส่วนกลาง (`common_fee_rate`, unit บาท/ตร.ม. high-rise or บาท/ตร.ว. low-rise), ค่าส่วนกลางแบบเหมาจ่าย (`common_area_amount`), `collect_rate`, `payment_plan_fee`, รอบการจัดเก็บค่าส่วนกลาง (`common_fee_period_id` → PERIOD lookup with `period_month`) + วันที่ (start day/month, `collect_round`), รอบการจัดเก็บค่าส่วนกลาง (ฟรี) (`special_common_fee_period_id` + start day/month), first common fee (`first_common_fee_id`, `first_common_fee_rate`), อัตราจัดเก็บค่าน้ำ (ลบ.ม.) (`water_rate`), ค่ารักษามาตรวัดน้ำ (`water_meter_maintain_rate`), `water_meter_fee`, ค่าบำบัดน้ำเสีย (`water_treatment_rate`), รอบการจัดเก็บค่าน้ำ (`water_period_id`) + วันที่, ค่าประกันตกแต่ง / deposits (`security_deposit`, `plan_deposit`), `oil_fee`, วงเงินสดย่อย (`petty_cash_budget`, `petty_limit`), ชื่อผู้ถือเงินสดย่อย (`petty_cash_user_id`), บริษัทที่เรียกเก็บคชจ.ปันส่วน (`ap_invoice_customer_id`), เงื่อนไขการให้ส่วนลดตามมติกรรมการ (`discount_id`, `is_duedate`, `discount_duedate`), หมายเหตุ / Remark on invoices (`inv_remark`, `inv_remark_en`). All amounts ≥ 0.
- A positive common-fee rate sets the lump sum to 0 and a positive lump sum sets the rate to 0 (legacy UI rule; v2 applies it on the server too; no DB constraint because legacy rows may hold both).
- Start day/month pairs (common fee, free common fee, water) must form a valid day of a non-leap year — `วันที่ไม่ถูกต้องสำหรับเดือนที่เลือก`.
- The collection periods are business-relevant: `common_fee_period_id` / `water_period_id` months decide automatic card recurring of invoices (`spec/20 §2`); the free-common-fee period is shown to staff.
- **ข้อมูลการคิดค่าปรับ** (list `project_fines`): ชื่อรายรับ (project COA), ค่าปรับ (fine master filtered by income type: common fee vs other, and dimension), วันที่คิดค่าเบี้ยปรับ (due date or custom date — custom requires the date, `startFineDate is required when isDueDate is false`), ออกค่าทวงถาม yes/no with ค่าปรับทวงถาม + จำนวนค่าทวงถาม (debt fine id and rate both or neither). One fine row per income type — `สามารถเพิ่มค่าปรับได้เพียง 1 รายการต่อ 1 รายรับ` — except the common-fee income type of a high-rise project; the same fine may not be used twice — `ไม่สามารถเลือกค่าปรับซ้ำได้`. Fine codes F01–F09 and formulas: `spec/21 §4`.
- Promotion months are **not** a project field (legacy `promotion_flg` / `promotion_period` belong to the unit, `spec/12`).

### 2.5.1 ระยะเวลาบัญชี (accounting periods) — legacy `ReplaceProjectAccountingPeriods`
1–4 rows, `period_no` 1–4 unique (`ระยะเวลาบัญชีซ้ำ`); each row: start day/month, end day/month, effective start date, effective end date. Row 1 is required and complete (`กรุณาระบุระยะเวลาบัญชีครั้งที่ 1`, `กรุณาระบุระยะเวลาบัญชีครั้งที่ 1 ให้ครบถ้วน`); other rows complete when touched (`กรุณาระบุระยะเวลาบัญชีให้ครบถ้วน`); effective end ≥ start (`วันที่สิ้นสุดต้องไม่น้อยกว่าวันที่เริ่มใช้`); effective ranges must not overlap (`ระยะเวลาบัญชีทับซ้อนกัน`). Saved as a full replacement.

### 2.6 ประเภทรายรับ / ประเภทรายจ่าย (project COA = income/expense types)
- Row (`project_coa`, legacy `map_project_coa`): side (`is_ar`), COA, name, advance account (`coa_advance_id`), VAT (`is_vat`, `vat_id`), `account_type_id`, flags `is_fines`, `is_water`, `is_project_common`, `is_ac` (advance receive), `is_petty_cash`, `is_recurring`, active.
- Changes go through requests (`project_coa_request`, legacy `trans_project_coa_request`): action `CREATE` or `UPDATE`; status `DRAFT → PENDING → APPROVED | REJECTED`; edit only while DRAFT/REJECTED; submit only from DRAFT/REJECTED — `สามารถส่งขออนุมัติได้เฉพาะคำขอ{ประเภทรายรับ|ประเภทรายจ่าย}ที่เป็นฉบับร่างหรือถูกปฏิเสธเท่านั้น`; approve/reject only PENDING; the creator of a DRAFT CREATE request who holds the approval permission may apply it directly. Who decides (legacy 2026-12-04): approve needs the side's tab key `approval`, reject the side's tab key `reject` — legacy permission codes `project_income_type` (income side, `is_ar = true`) and `project_expense_type` (expense side), v2 keys `project:income_type:approval|reject` and `project:expense_type:approval|reject` (the hard-coded AccountingManager check was removed in legacy `d8604c5`). Legacy `552b3db` then dropped the server-side check and left it to the screen only; v2 keeps it server-side (master rule 7) — recorded as D-13 in `checklists/conflicts-and-decisions.md`.
- Conflicts (checked under a lock on project + side + COA): an active row already uses the COA — `มี{ประเภท}ที่ใช้บัญชีนี้อยู่แล้ว`; a pending request for the same COA — `มีคำขออนุมัติ{ประเภท}สำหรับบัญชีนี้ที่รอดำเนินการอยู่แล้ว`; an open UPDATE request for the same row — `PROJECT_COA_UPDATE_REQUEST_EXISTS` `มีคำขอแก้ไขรายการนี้อยู่แล้ว กรุณาเปิดคำขอเดิมจากรายการเพื่อแก้ไขหรือรอผลอนุมัติ`.
- Direct create (apply one's own DRAFT CREATE request without approval) and direct update of a row were allowed only to primary role `SSM_NitiFlow_AccountingManager` (hard-coded) — otherwise `ไม่มีสิทธิ์สร้างประเภทรายรับ/รายจ่ายโดยตรง` / `ไม่มีสิทธิ์แก้ไขประเภทรายรับ/รายจ่ายโดยตรง`. v2: permission keys `project:coa:direct_create` and `project:coa:direct_update`, granted to AccountingManager by default (same behaviour, no hard-coded role).
- Delete with the tab's update permission (legacy had no extra role check); audited (`ลบประเภทรายรับ` / `ลบประเภทรายจ่าย`).
- Default rows: the legacy CRM sync seeded a **new CRM project** from `mas_coa_template` (active templates of the project's dimension; one row per side + COA, first by `sort_order`, then id; `vat_id` = 2 when `is_vat` else 1; flags copied). v2 does the same when a project is created on the create screen **and** for every project created by the Excel import (legacy `080079c`, 2026-12-03: `seedImportedProjectCoaFromTemplateTx` — `DISTINCT ON (is_ar, coa_id)` over active templates of the project's dimension ordered by `sort_order, id`, skip a side + COA that already has a non-deleted row, rows active, created by the importing user, same transaction as the project).

### 2.7 สัญญาจ่าย (AP contracts) and สัญญารับ (AR contract parties) → `spec/13 §3`.
### 2.8 เบอร์โทรสำคัญ (phone directory)
Legacy only listed numbers synced from Smart World (GET + phone types). v2: CRUD in Asset Flow (phone type lookup, name, phone, note, sort, active). Phase-2 resident portal shows it.
### 2.9 บัญชีธนาคาร (project bank accounts) — legacy `ReplaceProjectBankInformation`
- Saved as a full replacement of the receive list (บัญชีรับ, `purpose_id = 1`) and the pay list (บัญชีจ่าย). Each account: bank, branch, account no., account name, type, movement `coa_id`, `balance_coa_id`, open/closed (closed → closed date required), main flag, credit-card flag with credit fee + fee condition (`mas_credit_fee_type`).
- At least one account overall, at least one receive and one pay account; **exactly one main** account in each non-empty list; a closed account cannot be main; the receive list has **exactly one** credit-card account; pay accounts cannot be credit-card accounts; a credit-card account needs credit fee and a valid fee condition.
- Invoice payment channels of the project: bill payment (Biller ID/Ref), cross bank, barcode (+ barcode generation type `genbarcode_type_id`); barcode cannot be chosen without bill payment or cross bank. Printed on invoices.
### 2.10 ประวัติ (history)
Audit trail of every tab change (who, when, before/after), legacy `master_project_audit.go`.

## 3. Permissions
`project:view|create|update|delete|export` (the project list's Excel export button needs `export` — legacy web `23a11e15`, 2026-12-04, had guarded it with `create`; the export accepts the status filter as `true`/`false` text, legacy `63ff3e4`), per-tab `project:<tab>:detail` read and `project:<tab>:update` write, `project:income_type:approval|reject` and `project:expense_type:approval|reject` for income/expense type requests (§2.6) (exact per-tab key list from the legacy permission data, `spec/04 §3`).

## 4. gRPC and events
`ProjectService`: `ListProjects`, `GetProject`, `CreateProject` (v2), `UpdateProjectGeneral|Area|Accounting|AccountingPeriods|Committee|SourceDocument|BankInformation`, `ListProjectCoa`, `CreateProjectCoaRequest|UpdateProjectCoaRequest|SubmitProjectCoaRequest|ApproveProjectCoaRequest|RejectProjectCoaRequest|DeleteProjectCoa`, `ListBankAccounts`, `GetPostingContext(project_id)` (is_vat, is_juristic, is_developer, dimension_id — used by ledger), `GetRatio(project_id, yyyymm)`, `SetMainResponsible`. Every change writes `ProjectSnapshot` (incl. the common-fee and water collection-period months used by receivable's card rule) / `ProjectCoaSnapshot` / `BankAccountSnapshot` to the outbox (compacted topics `master.project.v1`, `master.project-coa.v1`, `master.bank-account.v1`, `spec/15 §6`).

## 5. Acceptance tests
1. Changing `project_code` of any project is impossible (CRM project → `403`); a user with `project:area:update` changes the total area of a CRM project → saved and audited (D-1).
2. transferred area 600 + remaining area 300 with total 1,000 → validation error; rooms 80 + shops 30 with total units 100 → error.
3. Receive list with two main accounts → error; receive list without a credit-card account → error; pay account flagged credit card → error.
4. ใบต้นทาง: type 2 before type 1 → `ไม่สามารถสร้างค่าส่วนกลางได้ เนื่องจากยังไม่มีข้อมูลบริหารจัดการ`; type 2 rate below type 1 → legacy message; saving again → version 2 active, version 1 inactive.
5. Income type request for a COA that has a PENDING request → `มีคำขออนุมัติประเภทรายรับสำหรับบัญชีนี้ที่รอดำเนินการอยู่แล้ว`.
6. Accounting periods with overlapping effective ranges → `ระยะเวลาบัญชีทับซ้อนกัน`.
7. Second fine row on the same non-common-fee income type → `สามารถเพิ่มค่าปรับได้เพียง 1 รายการต่อ 1 รายรับ`; high-rise common fee with two different fines → OK.
