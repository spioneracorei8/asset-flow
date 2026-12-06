# 04 — Roles, permissions, project scope (service `identity`)

> **สรุป (TH):** สิทธิ์ทำงานเหมือนระบบเดิม — ผู้ใช้มีได้หลาย role แต่ใช้งานทีละ role (active role),
> สิทธิ์ผูกกับ "เมนู + การกระทำ" และถูกจำกัดด้วยขอบเขตโครงการ (ทุกโครงการ / ตาม BU / ระบุโครงการ)
> ตาราง role ↔ permission ของจริงอยู่ในฐานข้อมูลเดิม ให้ย้ายมาด้วยสคริปต์ export ด้านล่าง

Legacy sources: `authorization-service` (`internal/core/rolecodes/reviewed.go`, `domain/role_hierarchy.go`, `auth_impl.go`), `mas_role.xlsx`, `web/backoffice/src/constants/permissionKey.ts`.

---

## 1. Roles

Canonical role codes (v2 stores these; legacy aliases are accepted only by the one-time migration):

| Code (v2) | Display (TH/EN) | Legacy codes mapped to it | Group |
|---|---|---|---|
| `FinAccDirector` | ผู้อำนวยการฝ่ายบัญชีและการเงิน / Fin & Acc Director | `accounting_director` | Accounting |
| `AccountingManager` | ผู้จัดการฝ่ายบัญชี | `SMN-Accountingmg`, `ssm_accountingmg` | Accounting |
| `SeniorAccounting` | เจ้าหน้าที่บัญชีอาวุโส | `SMN-SeniorAccounting` | Accounting |
| `Accounting` | เจ้าหน้าที่บัญชี / Accounting Officer | `SMN-Accounting` | Accounting |
| `FinanceManager` | ผู้จัดการฝ่ายการเงิน | `SMN-Financemg` | Finance |
| `Finance` | เจ้าหน้าที่การเงิน | `SMN-Finance` | Finance |
| `Director` | ผู้อำนวยการ (Business Development) | `SMN-Director` | Management |
| `RegionalManager` | ผู้จัดการภาค (RM) | `SMN-Areamg`, `SMN-Zonemg`, `SMN-Regionalmg`, `ssm_regionalmg` | RM |
| `ProjectManager` | ผู้จัดการโครงการ (PM) | `SMN-Projectmg` | Management |
| `VillageManager` | ผู้จัดการหมู่บ้าน (VM) | `SMN-Villagemg` | BM/VM |
| `BuildingManager` | ผู้จัดการอาคาร (BM) | `SMN-Buildingmg` | BM/VM |
| `OnsiteAdmin` | เจ้าหน้าที่ธุรการประจำโครงการ | `SMN-Officer` | On-site |
| `BocSmart` | BOC Supervisor | `ssm_sf_admin` | Back office |
| `AdminAF` | ผู้ดูแลระบบ Asset Flow | `SMN-Admin` | Admin |
| `Auditor` | ผู้ตรวจสอบ | `SMN-Auditor` | Audit (read-only) |
| `CallCenter` | Call Center | `CallCenter-Agent` | Service |
| `LegalManager` | ผู้จัดการฝ่ายกฎหมาย | `ssm_legalmanager` | Legal |
| `Legal` | เจ้าหน้าที่กฎหมาย | `ssm_legalofficer` | Legal |
| `CS_Director` | Contractor & Sourcing Director | `CS_Director` | Management |
| `MD` | Managing Director | `ssm_md` | Management |

Other legacy role rows (`SMN-Analyst`, `Approve other`, `SMN-AdminReconcile`, `SSM_Outsource`, `SMN-CustomerCareDirector`, `SMN-ActDirector`, `ssm_oemanager`, `SMN-System`, `SMN-Concierge`, `ssm_legalsupervisor`) have **no canonical mapping in legacy code**. The migration imports them as custom roles with their legacy permissions (inactive if they have no users) and lists them in the migration report for the owner to decide. `is_project_customized` is kept (true for VillageManager, RegionalManager variants).

### 1.1 Hierarchy (subordinates — used for approvals, notifications, "my team" filters)
```
MD → CS_Director → BocSmart
MD → Director → RegionalManager → {VillageManager, BuildingManager, OnsiteAdmin}
FinAccDirector → AccountingManager → SeniorAccounting → Accounting
FinAccDirector → FinanceManager → Finance
```
A user B is a subordinate of A when B holds a descendant role of A's active role **and** their project scopes overlap.

### 1.2 Multiple roles, active role, primary role
- A user may hold several roles (max = parameter `PERMISSION/LIMIT_ROLE`, legacy default kept).
- Exactly one role is **primary** (`is_primary`). The UI header shows a role switcher; the chosen role becomes the **active role** for the session.
- Active role resolution at login: requested role if held → primary role → first role by sort order.
- Menus, permissions and project scope are computed **for the active role only**.
- `main_resp` flag (ผู้รับผิดชอบหลัก): true when the user is the project's `vm_bm_user_id` **and** the active role is VillageManager or BuildingManager. Used by AR/AP screens to enable on-site actions.
- Admin-removed roles never come back automatically.

## 2. Project scope
Per user-role assignment: `ALL` (ทุกโครงการ) | `BU` (all projects of listed business units) | `PROJECTS` (explicit list). `is_primary` on one project-role marks the user as the project's main responsible person (writes `master.project.vm_bm_user_id` through `master.ProjectService/SetMainResponsible`).
Every query in every service MUST filter by the resolved project id set (`identity.AuthzService/Check` returns it; cached 30 s).

## 3. Menus and permission keys

### 3.1 Actions (permission key suffixes)
`view, create, update, delete, approval, reject, cancel, print, send_mail, export, submit, save_draft, import, download, post_gl, preview_gl, make_a_copy, reverse, activate, deactivate, approval:vm_bm, approval:rm, approval:pm, approval:acc, view:accounting, view:finance, view:management, export_deed` and per-tab keys `<tab>:detail` (e.g. `unit_owner:detail`, `customer_contact:detail`, `project_bank:detail`).
v2 key format: `<menu_code>:<action>` (e.g. `invoice:approval`, `project:project_bank:detail`). `send_mail` is kept as the permission to **send through the document inbox/notification** (email only when SMTP enabled).

### 3.2 Menu tree (codes are stable; Thai labels shown in the sidebar)
| Group (sidebar) | Menu code | Thai label |
|---|---|---|
| หน้าแรก | `todo-list` | รายการที่ต้องทำ (Accounting / Finance dashboards per role) |
| รายรับ (AR) | `ar` (group), `invoice`, `receipt`, `statement`, `validate-ar`, `card-recurring` | ใบแจ้งหนี้, ใบเสร็จรับเงิน, Statement, ตรวจสอบลูกหนี้ |
| รายจ่าย (AP) | `purchase-order`, `pa`, `pv`, `direct-po`, `petty-cash`, `adv-payment`, `textfile` | ใบตั้งเบิก (PO), PA, Payment Voucher, จ่ายตรง, เงินสดย่อย, เงินทดรองจ่าย, Text File ธนาคาร |
| บัญชี (GL) | `adj-account`, `card-recurring`, `cheque-account`, `coa-account`, `period-close`, `report-template`, `tax-account`, `upload-statement`, `send-finance-report` | ปรับปรุงรายการ, Card Recurring, ทะเบียนเช็ค, ผังบัญชี, ปิดงวด, แบบฟอร์มงบ, บัญชีภาษี, อัปโหลด Statement, ส่งงบการเงิน |
| ข้อมูลหลัก | `project`, `unit`, `customer`, `vendor`, `bankbranch`, `config-gl`, `import-new-project`, `brand`, `developer` | โครงการ, ห้อง/แปลง, ลูกค้า, ผู้จำหน่าย, สาขาธนาคาร, ตั้งค่าคู่บัญชี, นำเข้าโครงการใหม่, แบรนด์, ผู้พัฒนาโครงการ (legacy permission codes `mas-brand`, `mas-developer`, `spec/13 §2.1`) |
| จัดการผู้ใช้ | `account-management`, `role-management`, `user-management` | |
| รายงาน | `report` (+ `report-1` … `report-28`, `statement-report`) | see `spec/33` |
| Phase 2 | `debt-collection`, `legal-case`, `bank-recon`, `fixed-asset`, `budget`, `cash-forecast`, `procurement`, `resident-portal-admin`, `approval-workflow` | see `spec/40` |

Roles, hierarchy, menus and the permission keys per menu are seeded by `spec/db/11_identity_seed.sql` (validated 2026-12-06: 20 roles, 12 hierarchy links, 62 menus, 268 keys, idempotent re-run — `checklists/validation-log.md`); each module spec states which keys guard which action.

### 3.3 Role → permission matrix
The authoritative matrix is **data** in legacy table `role_has_permission`. It MUST be migrated, not re-typed:

```sql
-- run on the legacy database (read-only) and save as CSV for P03 migration
SELECT r.ap_role_code, r.app_role_name, m.code AS menu_code, p.key AS permission_key
FROM role_has_permission rp
JOIN mas_role r   ON r.role_id = rp.role_id
JOIN permission p ON p.permission_id = rp.permission_id
JOIN mas_menu m   ON m.menu_id = p.menu_id
WHERE r.is_active
ORDER BY 1, 3, 4;
```
`identity` imports this CSV through `migrate-permissions` (maps legacy role codes via §1, legacy keys to `<menu>:<action>`), prints unmapped rows, and refuses to finish while any row is unmapped.

Keys with no legacy row (v2 makes a screen-only or unchecked legacy action explicit) get this default grant in the same migration, then the owner reviews them in Role Management (D-12): `invoice:post_gl` (Refresh GL of an invoice — legacy had no check beyond the preview-GL page) → every role holding `invoice:preview_gl`; `project:coa:direct_create`, `project:coa:direct_update` → `AccountingManager` (`spec/11 §2.6`); `brand:*`, `developer:*` → the roles holding legacy `mas-brand` / `mas-developer` rows (when the legacy export has no such rows: no grant — AdminAF grants them in Role Management); `project:project_contract:approval` → the roles holding legacy `project_contract` `approval`. Legacy role codes are matched **case-insensitively after trimming** (legacy `rolecodes.Canonical`).

For a **fresh install without legacy data**, P03 proposes a default matrix derived from the module specs' role rules and PRD RBAC tables, the business owner approves it, and AdminAF loads it through Role Management (never hard-coded). Module specs restate the mandatory rules that do not depend on data (§4).

## 4. Rules that are hard-coded by role (not configurable) — keep exactly
| Where | Rule |
|---|---|
| Invoice cancel | OnsiteAdmin / VillageManager / BuildingManager → creates a cancel **request** (status 7) and notifies RM; other roles cancel directly (status 6). `spec/20` |
| Petty cash approval chain | DRAFT→ VM/BM → RM → Accounting/SeniorAccounting (`PettyCashNextApproverRoles`). `spec/27` |
| Direct PO cancel | only Accounting, SeniorAccounting, AccountingManager, FinAccDirector. `spec/27` |
| Contracts (AP/AR) | OnsiteAdmin submits; BocSmart approves (role id + code both checked). `spec/13` |
| Card recurring cancel by source | accounting roles (Accounting, SeniorAccounting, AccountingManager, FinAccDirector) may force. `spec/31` |
| Vendor approval / reject | BocSmart only; vendor has no import. `spec/13` |
| Financial report request delete | AdminAF only. `spec/32` |
| Accounting Management screen | lists users of roles Accounting and SeniorAccounting only. §6 |
| To-do dashboards | Accounting dashboard: Accounting, AccountingManager; Finance dashboard: Finance, FinanceManager. `spec/35` |
| Auditor | read-only everywhere: any mutating RPC denied even if a permission row exists |

## 5. Authorization check (`identity.AuthzService/Check`)
Input: `sub`, `sid`, requested `active_role`, `permission_key`, optional `project_id`. Output: `allow`, `active_role`, `project_ids` (or `ALL`), `main_resp`, `hierarchy_role_ids`. Algorithm:
1. Load user (active, not deleted) — else `PERMISSION_DENIED` `USER_INACTIVE`.
2. Resolve active role (§1.2). 3. Permission key ∈ role permissions — else deny.
4. If `project_id` given: must be in scope — else deny `PROJECT_OUT_OF_SCOPE` ("ไม่มีสิทธิ์เข้าถึงโครงการนี้").
5. Auditor + mutating key → deny.
Cache key `(sub, sid, active_role, authz_version)`; TTL 30 s; entries of the user (or of every user of a role) are evicted in every replica as soon as the broadcast Kafka message `AuthzChanged` arrives on `identity.authz-change.v1` (`spec/15 §5.4`).

## 6. Screens owned by `identity`
### 6.1 User management (`user-management`)
List/search (emp code, name, role, status), create, edit, activate/deactivate (self-deactivate forbidden; deactivation kills sessions), assign roles with scope, set primary, upload signature (PNG/JPG ≤ 2 MB, ≤ 500×500 px, magic-byte check) — signature is used on PDFs (PV, financial report package, WHT certificate) instead of the legacy AP signature URL. Reset password / reset MFA (step-up required).

### 6.2 Role management (`role-management`)
List/create/update roles; code immutable after create; duplicate code → `มีข้อมูล ap_role_code นี้แล้วในระบบ`; permission matrix editor (menu × action checkboxes, grouped by sidebar group); every change writes `role_permission_log(existing jsonb, updated jsonb)`.

### 6.3 Accounting management (`account-management`)
- Lists users holding Accounting or SeniorAccounting with their project access.
- Import types: `project_access` (columns: BU, รหัสพนักงาน) and `primary_responsible` (รหัสพนักงาน, โครงการหลัก). ≤ 50,000 rows, stop collecting after 1,000 errors, **all-or-nothing**, import log kept.
- Export headers: `ลำดับ, โครงการ, BU, รหัสพนักงาน, ชื่อที่แสดง, สิทธิการใช้งาน, วันที่แก้ไขล่าสุด, แก้ไขโดย` (date in Buddhist era).

### 6.4 User zone (project ↔ RM ↔ Director)
- Export headers: `Project_Id, Project_Name, BU, Director_EmpCode, Director_Name, RM_EmpId, RM_Name, BMVM_EmpId, BMVM_Name, BMVM_Role`.
- Import row = project + RM + optional Director. The RM replaces any other RM on that project; the Director replaces the Director on **every** project of that RM. Employees must be active and already hold the role.

### 6.5 Preferences (new in v2)
Per user: theme colour preset or custom primary colour, font size (`ปกติ`, `ใหญ่`, `ใหญ่มาก`), density (`สบายตา` default, `กระชับ`), reduced motion, default project, default landing menu. Stored in `identity.user_preference`; delivered with the session bootstrap. See `spec/05`.

## 7. Acceptance tests
1. User with roles Accounting (primary) and Finance logs in → active role Accounting; switching to Finance changes sidebar and denies `invoice:create` if Finance lacks it.
2. Scope `BU=[X]` user calls `ListInvoices` for a project of BU Y → `PERMISSION_DENIED` with `ไม่มีสิทธิ์เข้าถึงโครงการนี้`.
3. Auditor with an accidentally granted `invoice:create` → still denied.
4. Zone import sets new RM for project P → previous RM removed from P only; Director replaced on all projects of that RM.
5. Permission migration with an unknown legacy key → command fails listing the key.
6. Role permission change takes effect without re-login: normally within 2 s (Kafka eviction), at most 30 s (cache TTL) if the broadcast is delayed.
7. Migration grants `invoice:post_gl` to exactly the roles that hold `invoice:preview_gl`; legacy code `smn-regionalmg` (any case) maps to `RegionalManager`.
