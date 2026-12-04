# 35 — To-do dashboards (รายการที่ต้องทำ)

> **สรุป (TH):** หน้าแรกของฝ่ายบัญชีและฝ่ายการเงิน แสดงการ์ดงานค้าง (จำนวน + ยอดเงิน) คลิกแล้วไปหน้าทำงานนั้น
> v2 ทำ "advance clear" ให้ใช้งานจริง (เดิมเป็น placeholder 0) และเพิ่มการ์ด "รออนุมัติของฉัน" สำหรับผู้อนุมัติทุก role

Legacy status (code-verified): the Next.js route handlers `web/backoffice/src/app/api/todo-list/**` aggregate the cards; only **PO approval** (AP `/v1/accounting-todo`), **receipt cancel** and **WHT post** are wired to real data — the other cards fall back to `{count: 0, totalAmount: 0}`. v2 implements every card from the PRD with the queries below (deviation logged in conflicts B-13).

Owner: `web` aggregates via each service's `TodoService/Summary` (count + amount, project/date filters, scope-aware) and `TodoService/List…` (paginated details). Legacy: PRDs `scaffold/docs/01-modules/todo-list/{accounting,finance}-todo-list/prd.md`, UI `app/todo-list/**`.

## 1. Accounting dashboard (roles Accounting, AccountingManager; legacy also SeniorAccounting per data)
Header `ณ วันที่ DD เดือน YYYY` (BE); filters project + date range; 8 cards (grid 4×2):
| Card | Source | Shows |
|---|---|---|
| รอบัญชีอนุมัติยกเลิกใบเสร็จ | receipts status 3 | count + amount; approve/reject inline with optimistic concurrency |
| รายการที่รอผ่านใบเสร็จ | receipts (status 1) whose payment lines are not yet cleared (no auto-clear/pass JV) — no legacy query exists (PRD open question 2); confirm the definition with Accounting before P14 (`docs/OPEN_QUESTIONS.md`) | count + amount |
| รอบัญชีอนุมัติรายการจ่าย | PO at PM-APPROVE/RM-APPROVE awaiting ACC | count + amount |
| รอบัญชีอนุมัติเคลียร์เงินทดรองจ่าย | advance status 12 CLEAR_UNDER_REVIEW | count + amount (**v2 implements it**; legacy hard-coded 0) |
| รออนุมัติ Post WHT | petty-cash WHT requests REQUESTED | count + WHT amount |
| รายการที่รอโอนภาษี | PO SUBMIT-PV with VAT not cleared | count + amount; 11-column detail, page size 10, vendor autocomplete (≥ 2 chars) |
| งบการเงินที่ Reject รอแก้ไข | requests status 4 for previous month-end close, excluding projects having APPROVE for the same date | count |
| งบการเงิน รอตรวจสอบ | requests status 2 for previous month-end close | count |
Clicking a card opens the module page in a new tab with the matching filter.

## 2. Finance dashboard (roles Finance, FinanceManager)
Filters company + project; 3 cards: เช็คคงเหลือ (active lots with remaining < 20 — count of lots + remaining cheques; 13-column table), PA คงค้างรอทำจ่าย (PA approved without PAID PV; select PAs → `สร้าง Payment Voucher`; print), เช็ครอขึ้นเงิน (PV PAID by cheque not posted; select → `ผ่านรายการ` dialog with count, total, remark → `spec/25 §2`).

## 3. Approver inbox (new, all roles)
Card list of items waiting for the user's approval (PO steps, petty cash, advance, contracts, vendor, COA, invoice cancel requests, receipt cancel requests, financial reports), using the P-APPROVAL pattern.

## 4. Acceptance tests
1. Non-accounting role opening the accounting dashboard → 403 page `ไม่มีสิทธิเข้าใช้งาน`.
2. Card counts equal the module lists with the same filter.
3. Financial-report "rejected" card excludes a project that also has an APPROVE request for the same date.
