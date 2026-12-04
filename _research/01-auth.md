# AUTH (authorization-service) notes
Tables: mas_role(role_id, ap_role_code, ap_role_name, app_role_name, is_active, is_project_customized), permission(permission_id,key,name,menu_id,menu_code), mas_menu(menu_id,code,name,icon,path,description,is_active,sort,parent_id), mas_menu_detail(menu_detail_id,menu_id,code,name,sort,is_active), role_has_permission, model_role_project(user_id,role_id,project_code,is_all_project,is_primary, soft delete), mas_user(user_id,first,last,display_name,email,emp_code,is_active,last_login,ap_role[]), log_role_permission(existing_data,updated_data jsonb), mas_params(PERMISSION/LIMIT_ROLE)
- Permission key format "module:detail:action"? split_part(key,':',2)=mas_menu_detail.code -> detail group
- Active role used = requested roleID if user holds it, else primary role, else first role. Menu + permissions computed for ONE active role only.
- main_resp flag: user is mas_project.vm_bm_id of project AND primary role is VM or BM.
- Primary role switch: PUT permission/primary-role.
- User has many roles (max LIMIT_ROLE param), project scope = all | bu | explicit list; is_primary project stamp -> mas_project.vm_bm_id
- role hierarchy (subordinates): MD->{CS_Director, Director}; CS_Director->{BocSmart}; Director->{RM}; RM->{VM,BM,OnsiteAdmin}; FinAccDirector->{AccountingManager,FinanceManager}; AccountingManager->{SeniorAccounting}; FinanceManager->{Finance}; SeniorAccounting->{Accounting}. Subordinate = holds descendant role AND project scope overlaps.
- 18 canonical roles SSM_NitiFlow_*: FinAccDirector CallCenter Accounting AccountingManager AdminNF RegionalManager Auditor BuildingManager Director Finance FinanceManager OnsiteAdmin ProjectManager SeniorAccounting VillageManager LegalManager Legal BocSmart (+ CS_Director, ssm_md in hierarchy)
- Role mgmt: list/create/update; dup code -> "มีข้อมูล ap_role_code นี้แล้วในระบบ"; code not editable; permission diff -> replace; log_role_permission create/update
- Admin-removed roles must not resurrect at login; login-cleared roles may
- duplicates emp_code accounts retired
- Accounting Management: only roles Accounting/SeniorAccounting; import types project_access (BU, รหัสพนักงาน) & primary_responsible (รหัสพนักงาน, โครงการหลัก); max 50000 rows, 1000 errors; all-or-nothing; import log; export headers ลำดับ/โครงการ/BU/รหัสพนักงาน/ชื่อที่แสดง/สิทธิการใช้งาน/วันที่แก้ไขล่าสุด/แก้ไขโดย (Thai Buddhist date format)
- User zone export headers Project_Id, Project_Name, BU, Director_EmpCode, Director_Name, RM_EmpId, RM_Name, BMVM_EmpId, BMVM_Name, BMVM_Role; zone import: row = project + RM + optional Director; RM replaces other RM on project; Director replaces Director on every project of that RM; employee must be active & already hold role
- API key = Ed25519 public key matching private key env -> system user (emp_code='system')
- External bits to cut: AP OAuth introspection, GetEmployeeInfo userProjects, signature URL from AP Login API, CRM user sync publish