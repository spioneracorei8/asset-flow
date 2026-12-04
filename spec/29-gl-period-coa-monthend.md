# 29 — GL: Accounting periods, Chart of accounts, Month-end configuration, Report templates

> **สรุป (TH):** ปิด/เปิดงวดบัญชีแยก AR/AP/GL (+BANK), เปิดงวดพิเศษ, ผังบัญชีพร้อมขั้นตอนอนุมัติ, การตั้งค่าปิดงวด (ใช้กับ Card,
> ผ่านรายการ) และแบบฟอร์มงบการเงิน — กติกาตามโค้ดเดิม

Owner: `ledger`. Legacy: `gl-service/internal/core/services/{period_close_service,chart_of_accounts_service,monthend_config_impl}.go`, domain files, PRDs `scaffold/docs/01-modules/GL/{period-close,chart-of-accounts,auto-close-special-period-job}/prd.md`, UI `app/gl/{period-close,coa-account,report-template}`.

## 1. Accounting periods (ปิดงวด)
- Fiscal year in BE (2500–2700), 12 periods per project and year = the 12 **calendar months** of Gregorian year (BE − 543): start = 1st, end = last day of the month (legacy `GeneratePeriodsForYear`; not taken from the project's accounting-period settings of `spec/11 §2.5.1`); lock flags per scope: `locked_ar`, `locked_ap`, `locked_gl`; **bank lock is derived** = AR ∧ AP ∧ GL locked (history records `BANK`) — code behaviour; PRD described an independent bank lock (conflict list).
- Create year: 12 periods, all scopes locked except the period that contains today (`ApplyDefaultLocks`: AR, AP, GL and bank flags = not current month, special open cleared); existing → `DUPLICATED_FISCAL_YEAR_AND_PROJECT` listing projects. Listing from a configured month pre-fetches the next fiscal year.
- **Close** scope S of period n: period n−1 for S must be locked → else `PRIOR_PERIOD_NOT_CLOSED`.
- **Open** scope S of period n: current month always allowed; a past month requires the next **or** the prior period open (`NEXT_PERIOD_NOT_OPEN`); a future month requires the prior period open (`PRIOR_PERIOD_NOT_OPEN`); the first period of a year only if no earlier period is open (`PRIOR_PERIOD_NOT_CLOSED`).
- **Special open** (by ids or project + year + period numbers) for AR/AP/GL only when that scope is locked (else `SPECIAL_PERIOD_ALREADY_OPEN` / `PERIOD_NOT_CLOSED`): unlock, `is_special_open=true`, `special_open_date`, history `SPECIAL_OPEN`. Close special re-locks; flag cleared when all three are locked. Job `GL_AUTO_CLOSE_SPECIAL_PERIOD` (00:00) closes all special openings.
- Bulk operations: one project + one fiscal year per request (`MIXED_PROJECT_OR_FISCAL_YEAR_IN_BULK`, `EMPTY_PERIOD_LIST`). `OpenPeriodRange` for a project | BU | all → creates missing periods, returns created/opened/skipped counts. Date-range edits check overlap (`PERIOD_DATE_OVERLAP`, `INVALID_PERIOD_DATE_RANGE`).
- Validation API used by every service: `ValidatePostingDate(project, date, scope ∈ AR|AP|GL|AR_GL)`; a period is open when not locked or special-open; no period → `ไม่พบรอบบัญชีที่เปิดอยู่`; locked → `ไม่สามารถบันทึกวันที่บันทึกบัญชีในงวดที่ปิดบัญชีแล้วได้`. `SelectableRange(project, scope)` drives date pickers.
- v2 addition: close is refused while PENDING postings exist (`spec/28 §5`).
- Step-up re-authentication for open/close (`spec/03 §3`).

## 2. Chart of accounts (ผังบัญชี)
- Fields: code ≤ 20 (required), name ≤ 200 (required), name EN ≤ 200, group (หมวด) + group 1/2/3 (required) + group 4 (optional) from a 5-level group master (level 0–4), suffix bank ≤ 50 (required when group 2 description contains `เงินสดและเงินฝาก`, else stored NULL — `กรุณาระบุ suffix_bank สำหรับบัญชีกลุ่มเงินสดและเงินฝากสถาบันการเงิน`), flags `is_sub_ledger`, `is_ar`, `is_clear_item` (open item), note, book-bank file.
- Uniqueness: (code, suffix) → `รหัสบัญชีและ suffix bank นี้มีอยู่ในระบบแล้ว`. Display code `code-suffix`.
- Status: 1 DRAFT, 2 APPROVE, 3 REJECT, 4 INACTIVE, 5 CANCEL. Transitions: DRAFT → APPROVE | REJECT | CANCEL; APPROVE → DRAFT (edit = re-approval) | INACTIVE; REJECT → DRAFT; INACTIVE → APPROVE. CANCEL soft-deletes. Same status → `สถานะปัจจุบันตรงกับสถานะเป้าหมายอยู่แล้ว`; invalid → `INVALID_STATUS_TRANSITION: การเปลี่ยนสถานะไม่ถูกต้อง`.
- Create by a user holding `coa-account:approval` → APPROVE directly unless the name contains `balance` and no book-bank file is attached; otherwise DRAFT and approvers are notified (`COA_APPROVAL`).
- Edit allowed in APPROVE/REJECT/DRAFT → becomes DRAFT, code immutable, changed fields stored in audit (`{field: {from, to}}`), new book-bank file replaces the old one.
- Reasons: reject and cancel (of DRAFT) mandatory; deactivate/reactivate optional.
- Approve an account whose name contains `balance` requires ≥ 1 book-bank file: `บัญชีที่มีคำว่า 'balance' ต้องแนบไฟล์ Book Bank อย่างน้อย 1 ไฟล์ก่อนอนุมัติ`.
- Export columns: `เลขที่บัญชี, ชื่อบัญชี, หมวดบัญชี, บัญชีกลุ่ม 1, บัญชีกลุ่ม 2, บัญชีกลุ่ม 3, บัญชีกลุ่ม 4, สถานะ, สร้างโดย, สร้างเวลา` (sheet `ผังบัญชี`, date `dd/MM/yyyy HH:mm` BE).
- Option typeahead: search, code-start, paging.

## 3. Month-end configuration (การตั้งค่าปิดงวด)
`monthend_config(monthend_id, target_coa_id, side, coa_id, type_doc, detail, is_active)`. Known `monthend_id`: 4 = AMORTIZE (card recurring, `spec/31 §2`), Reconcile-In (invoice/receipt adjust & auto-clear balance accounts), Reconcile-Out (PV). Screens list target accounts and their side rows; AdminNF/AccountingManager edit. Business constants kept: receivable doc credit COA 2217 (doc 21), payable doc credit COA 19 (doc 31) used to look up targets.

## 4. Report templates (แบบฟอร์มงบ, menu `report-template`)
Templates define the lines of the balance sheet / P&L / notes (group → account ranges, signs, subtotals) used by report-1 and the financial report package (`spec/32`, `spec/33`). Legacy: `mas_report_template` + `report-accounting-service/internal/core/services/{financial_statements_report,balance_sheet_report,notes_report}.go`. CRUD by AccountingManager; versioned; active flag.

## 5. Acceptance tests
1. Close GL of 2569/05 while 2569/04 GL open → `PRIOR_PERIOD_NOT_CLOSED`.
2. Open 2569/03 when 04 and 02 closed → `NEXT_PERIOD_NOT_OPEN`.
3. Special open AR of a locked period, post an invoice, auto-close job at midnight → locked again; posting next day fails.
4. Bank lock shows locked only when AR, AP and GL are all locked.
5. COA "S/A SCB … Balance" approve without file → error; with file → APPROVE.
6. Edit approved COA → DRAFT with changed-field audit.
