-- identity seed: canonical roles, hierarchy, menus and permission keys (spec/04).
-- The ROLE → PERMISSION matrix is NOT seeded here: it is migrated from legacy data (spec/04 §3.3)
-- or configured by AdminAF in Role Management for a fresh install.
\set ON_ERROR_STOP on
SET search_path = identity;

-- system user used by jobs (emp_code 'system', legacy convention)
INSERT INTO app_user (id, emp_code, first_name, last_name, display_name, is_system, created_by)
VALUES ('00000000-0000-7000-8000-000000000001', 'system', 'System', 'Asset Flow', 'ระบบ Asset Flow', true, '00000000-0000-7000-8000-000000000001')
ON CONFLICT (emp_code) DO NOTHING;

INSERT INTO role (code, name, role_group, legacy_codes, is_project_customized, is_read_only, sort_order, created_by) VALUES
 ('FinAccDirector','ผู้อำนวยการฝ่ายบัญชีและการเงิน','Accounting','{accounting_director}',false,false,10,'00000000-0000-7000-8000-000000000001'),
 ('AccountingManager','ผู้จัดการฝ่ายบัญชี','Accounting','{SMN-Accountingmg,ssm_accountingmg}',false,false,20,'00000000-0000-7000-8000-000000000001'),
 ('SeniorAccounting','เจ้าหน้าที่บัญชีอาวุโส','Accounting','{SMN-SeniorAccounting}',false,false,30,'00000000-0000-7000-8000-000000000001'),
 ('Accounting','เจ้าหน้าที่บัญชี','Accounting','{SMN-Accounting}',false,false,40,'00000000-0000-7000-8000-000000000001'),
 ('FinanceManager','ผู้จัดการฝ่ายการเงิน','Finance','{SMN-Financemg}',false,false,50,'00000000-0000-7000-8000-000000000001'),
 ('Finance','เจ้าหน้าที่การเงิน','Finance','{SMN-Finance}',false,false,60,'00000000-0000-7000-8000-000000000001'),
 ('Director','ผู้อำนวยการ','Management','{SMN-Director}',false,false,70,'00000000-0000-7000-8000-000000000001'),
 ('RegionalManager','ผู้จัดการภาค (RM)','RM','{SMN-Areamg,SMN-Zonemg,SMN-Regionalmg,ssm_regionalmg}',true,false,80,'00000000-0000-7000-8000-000000000001'),
 ('ProjectManager','ผู้จัดการโครงการ (PM)','Management','{SMN-Projectmg}',false,false,90,'00000000-0000-7000-8000-000000000001'),
 ('VillageManager','ผู้จัดการหมู่บ้าน (VM)','BM/VM','{SMN-Villagemg}',true,false,100,'00000000-0000-7000-8000-000000000001'),
 ('BuildingManager','ผู้จัดการอาคาร (BM)','BM/VM','{SMN-Buildingmg}',false,false,110,'00000000-0000-7000-8000-000000000001'),
 ('OnsiteAdmin','เจ้าหน้าที่ธุรการประจำโครงการ','On-site','{SMN-Officer}',false,false,120,'00000000-0000-7000-8000-000000000001'),
 ('BocSmart','BOC Supervisor','Back office','{ssm_sf_admin}',false,false,130,'00000000-0000-7000-8000-000000000001'),
 ('AdminAF','ผู้ดูแลระบบ Asset Flow','Admin','{SMN-Admin}',false,false,140,'00000000-0000-7000-8000-000000000001'),
 ('Auditor','ผู้ตรวจสอบ','Audit','{SMN-Auditor}',false,true,150,'00000000-0000-7000-8000-000000000001'),
 ('CallCenter','Call Center','Service','{CallCenter-Agent}',false,false,160,'00000000-0000-7000-8000-000000000001'),
 ('LegalManager','ผู้จัดการฝ่ายกฎหมาย','Legal','{ssm_legalmanager}',false,false,170,'00000000-0000-7000-8000-000000000001'),
 ('Legal','เจ้าหน้าที่กฎหมาย','Legal','{ssm_legalofficer}',false,false,180,'00000000-0000-7000-8000-000000000001'),
 ('CS_Director','Contractor & Sourcing Director','Management','{CS_Director}',false,false,190,'00000000-0000-7000-8000-000000000001'),
 ('MD','Managing Director','Management','{ssm_md}',false,false,200,'00000000-0000-7000-8000-000000000001')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_hierarchy (parent_role_id, child_role_id)
SELECT p.id, c.id FROM (VALUES
 ('MD','CS_Director'),('MD','Director'),('CS_Director','BocSmart'),('Director','RegionalManager'),
 ('RegionalManager','VillageManager'),('RegionalManager','BuildingManager'),('RegionalManager','OnsiteAdmin'),
 ('FinAccDirector','AccountingManager'),('FinAccDirector','FinanceManager'),
 ('AccountingManager','SeniorAccounting'),('SeniorAccounting','Accounting'),('FinanceManager','Finance')
) AS h(parent, child)
JOIN role p ON p.code = h.parent JOIN role c ON c.code = h.child
ON CONFLICT DO NOTHING;

-- sidebar groups and menus (spec/04 §3.2)
INSERT INTO menu (code, name_th, path, parent_id, sort_order) VALUES
 ('grp-home','หน้าแรก',NULL,NULL,10),('grp-ar','รายรับ',NULL,NULL,20),('grp-ap','รายจ่าย',NULL,NULL,30),
 ('grp-gl','บัญชี',NULL,NULL,40),('grp-master','ข้อมูลหลัก',NULL,NULL,50),('grp-users','จัดการผู้ใช้',NULL,NULL,60),
 ('grp-report','รายงาน',NULL,NULL,70)
ON CONFLICT (code) DO NOTHING;

INSERT INTO menu (code, name_th, path, parent_id, sort_order)
SELECT m.code, m.name_th, m.path, g.id, m.sort_order FROM (VALUES
 ('todo-list','รายการที่ต้องทำ','/todo-list','grp-home',1),
 ('invoice','ใบแจ้งหนี้','/ar/invoice','grp-ar',1),('receipt','ใบเสร็จรับเงิน','/ar/receipt','grp-ar',2),
 ('statement','อัปโหลด Statement','/ar/statement','grp-ar',3),('validate-ar','ตรวจสอบลูกหนี้ยกมา','/master/validate-ar','grp-ar',4),
 ('purchase-order','ใบตั้งเบิก (PO)','/ap/purchase-order','grp-ap',1),('pa','ใบอนุมัติจ่าย (PA)','/ap/pa','grp-ap',2),
 ('pv','Payment Voucher','/ap/pv','grp-ap',3),('direct-po','จ่ายตรง','/ap/direct-po','grp-ap',4),
 ('petty-cash','เงินสดย่อย','/ap/petty-cash','grp-ap',5),('adv-payment','เงินทดรองจ่าย','/ap/adv-payment','grp-ap',6),
 ('textfile','Text File ธนาคาร','/ap/textfile','grp-ap',7),('auto-po-payment','ค่าบริการ/ค่าซ่อมรายเดือน','/ap/auto-po-payment','grp-ap',8),
 ('adj-account','ปรับปรุงรายการ','/gl/adj-account','grp-gl',1),('card-recurring','Card Recurring','/gl/card-recurring','grp-gl',2),
 ('cheque-account','ทะเบียนเช็คจ่ายเงิน','/gl/cheque-account','grp-gl',3),('coa-account','ผังบัญชี','/gl/coa-account','grp-gl',4),
 ('period-close','ปิดงวดบัญชี','/gl/period-close','grp-gl',5),('report-template','แบบฟอร์มงบการเงิน','/gl/report-template','grp-gl',6),
 ('tax-account','โอนภาษีซื้อ','/gl/tax-account','grp-gl',7),('send-finance-report','ส่งงบการเงิน','/gl/send-finance-report','grp-gl',8),
 ('monthend-config','การตั้งค่าปิดงวด','/gl/monthend-config','grp-gl',9),
 ('project','โครงการ','/master/project','grp-master',1),('unit','ห้อง/แปลง','/master/unit','grp-master',2),
 ('customer','ลูกบ้าน/ลูกค้า','/master/customer','grp-master',3),('vendor','ผู้จำหน่าย','/master/vendor','grp-master',4),
 ('bankbranch','สาขาธนาคาร','/master/bankbranch','grp-master',5),('config-gl','ตั้งค่าคู่บัญชี','/master/config-gl','grp-master',6),
 ('import-new-project','นำเข้าโครงการใหม่','/master/import-new-project','grp-master',7),
 ('brand','แบรนด์','/master/brand','grp-master',8),('developer','ผู้พัฒนาโครงการ','/master/developer','grp-master',9),
 ('account-management','จัดการสิทธิ์ฝ่ายบัญชี','/management/account-management','grp-users',1),
 ('role-management','จัดการบทบาท','/management/role-management','grp-users',2),
 ('user-management','จัดการผู้ใช้','/management/user-management','grp-users',3),
 ('job-admin','งานเบื้องหลัง','/management/jobs','grp-users',4),('audit-log','ประวัติการใช้งาน','/management/audit','grp-users',5),
 ('report','รายงาน','/report','grp-report',1)
) AS m(code, name_th, path, grp, sort_order)
JOIN menu g ON g.code = m.grp
ON CONFLICT (code) DO NOTHING;

INSERT INTO menu (code, name_th, path, parent_id, sort_order)
SELECT r.code, r.name_th, '/report/' || r.code, g.id, r.sort_order FROM (VALUES
 ('report-1','งบการเงินตามแบบฟอร์ม',10),('report-2','งบกระแสเงินสด',20),('report-3','รายงานสรุปรับเงิน',30),
 ('report-4','รายงานสรุปจ่ายเงิน',40),('report-5','บัญชีแยกประเภท',50),('report-6','งบทดลอง',60),
 ('report-7','รายงานใบแจ้งหนี้',70),('report-8','รายงาน Aging ลูกหนี้',80),('report-10','รายงานภาษีหัก ณ ที่จ่าย',100),
 ('report-11','รายงานภาษีซื้อ',110),('report-12','รายงานภาษีขาย',120),('report-17','รายงานเลขที่เอกสาร',170),
 ('report-20','รายงานเคลื่อนไหวลูกหนี้',200),('report-21','ใบแจ้งหนี้แยกตามประเภทรายการบัญชี',210),
 ('report-24','สรุปมูลค่ารับล่วงหน้าคงเหลือ',240),('report-25','แยกประเภท (กระทบยอดธนาคาร)',250),
 ('report-28','รายงานรับเงินประจำวัน',280),('statement-report','รายงาน Statement',290)
) AS r(code, name_th, sort_order)
JOIN menu g ON g.code = 'grp-report'
ON CONFLICT (code) DO NOTHING;

-- permission keys per menu (action sets from the module specs)
WITH actions(menu_code, action_list) AS (VALUES
 ('todo-list',          '{view,view:accounting,view:finance}'),
 ('invoice',            '{view,create,save_draft,update,cancel,approval,reject,print,send_mail,export,preview_gl,post_gl}'),
 ('receipt',            '{view,create,cancel,approval,reject,print,send_mail,export,preview_gl}'),
 ('statement',          '{view,create,delete,download}'),
 ('validate-ar',        '{view,export}'),
 ('purchase-order',     '{view,create,update,submit,approval:vm_bm,approval:rm,approval:pm,approval:acc,reject,cancel,print,export,preview_gl,post_gl}'),
 ('pa',                 '{view,create,update,approval,reject,cancel,print,export}'),
 ('pv',                 '{view,update,approval,cancel,print,send_mail,export,post_gl,preview_gl}'),
 ('direct-po',          '{view,create,update,submit,cancel,print,export,preview_gl}'),
 ('petty-cash',         '{view,create,update,submit,approval:vm_bm,approval:rm,approval:pm,approval:acc,reject,cancel,print,export,post_gl,reverse,make_a_copy}'),
 ('adv-payment',        '{view,create,update,submit,approval:vm_bm,approval:rm,approval:pm,approval:acc,reject,cancel,print,export,post_gl}'),
 ('textfile',           '{view,create,update,delete,download}'),
 ('auto-po-payment',    '{view,create,update,delete,import}'),
 ('adj-account',        '{view,create,delete,import,make_a_copy,reverse,print,export}'),
 ('card-recurring',     '{view,create,update,delete,post_gl,cancel,print,export}'),
 ('cheque-account',     '{view,create,update,delete,activate,deactivate,export}'),
 ('coa-account',        '{view,create,update,approval,reject,cancel,activate,deactivate,export}'),
 ('period-close',       '{view,create,update}'),
 ('report-template',    '{view,create,update,delete}'),
 ('tax-account',        '{view,create,export}'),
 ('send-finance-report','{view,create,approval,reject,send_mail,download,delete,export}'),
 ('monthend-config',    '{view,update}'),
 ('project',            '{view,create,update,delete,export,income_type:approval,income_type:reject,expense_type:approval,expense_type:reject,coa:direct_create,coa:direct_update}'),
 ('unit',               '{view,update,export,export_deed}'),
 ('customer',           '{view,create,update,activate,deactivate,export,pii:view}'),
 ('vendor',             '{view,create,update,delete,approval,reject,activate,deactivate,export}'),
 ('bankbranch',         '{view,create,update,delete}'),
 ('brand',              '{view,create,update,delete}'),
 ('developer',          '{view,create,update,delete}'),
 ('config-gl',          '{view,create,update,delete,activate,deactivate}'),
 ('import-new-project', '{view,import,download,delete}'),
 ('account-management', '{view,update,import,export}'),
 ('role-management',    '{view,create,update,activate,deactivate}'),
 ('user-management',    '{view,create,update,activate,deactivate}'),
 ('job-admin',          '{view,update}'),
 ('audit-log',          '{view,export}'),
 ('report',             '{view}')
)
INSERT INTO permission (key, menu_id, name_th, is_mutating)
SELECT a.menu_code || ':' || act, m.id, act,
       act NOT IN ('view','print','export','download','preview_gl','view:accounting','view:finance','view:management','pii:view')
FROM actions a
CROSS JOIN LATERAL unnest(a.action_list::text[]) AS act
JOIN menu m ON m.code = a.menu_code
ON CONFLICT (key) DO NOTHING;

INSERT INTO permission (key, menu_id, name_th, is_mutating)
SELECT m.code || ':' || act, m.id, act, false
FROM menu m CROSS JOIN unnest(ARRAY['view','export']) AS act
WHERE m.code LIKE 'report-%' OR m.code = 'statement-report'
ON CONFLICT (key) DO NOTHING;
-- Per-tab keys of project/unit/customer (e.g. 'project:project_bank:detail') are added by P05 from the legacy key list.
