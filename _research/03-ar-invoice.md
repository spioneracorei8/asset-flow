# AR INVOICE notes
Invoice status ids: 1 DRAFT แบบร่าง,2 รอชำระเงิน,3 ชำระบางส่วน,4 ชำระแล้ว,5 เกินกำหนดชำระ,6 ยกเลิก?,7 รออนุมัติยกเลิก? (verify). Invoice type ids: 5 fine, 6 collection fee, 7 project_wide ทั้งโครงการ, 8 per room รายห้อง, (customer?) verify
prosecute_status: NULL none, 1 in litigation (blocks receipt), 2 finished (receipt only by accounting)
calculate types: AMOUNT_TIMES_AREA, AMOUNT, AMOUNT_ALLOCATE_BY_AREA(remainder on last unit)
VAT: Mode A exclusive (water): vat=amount*rate/100; Mode B inclusive (common fee/others): vat=total*rate/(100+rate)
Draft: 1 user+1 project = 1 draft; resume; temp attachments temp/invoice/attach/YYYYMMDD -> invoice/attach; async create with status polling; max 2000 rows per action
Periods: common fee by project cycle (monthly/quarterly...), only not-yet-invoiced; water monthly from manage_start_date to current month; meter snapshot
CN/DN: CN >0 & <= line outstanding; DN>0; posting date required; only when invoice status in (2,3,5); cancel needs posting date>= note date + reason; GL: CN DR deferred/income CR AR ; DN DR AR CR deferred
Outstanding carry-forward: from OVERDUE invoices same unit, snapshot table, grand_total = total+outstanding (computed), source->target unique
Fine: cascade cancel main+fines; cancel fine seq n -> ask also n+1.. (not PAID)
Cancel invoice: VM/BM/Officer -> PENDING_CANCEL -> accounting approve; accounting direct. Recognized income (card recurring) => accounting approval. date >= invoice date.
JOBS: customer auto invoice daily 06:00 (phase1 stamp autoinvoice = move_in+1; phase2 generate rounds 1..2, due +30d, idempotent (unit_customer, round), co-owner joins existing unit round invoice; AR period open check; GL in same tx); fine day3 00:01 (formulas captured in fine_invoice_calc.go: high-rise common: rate/yr/365 with 180-day split; low: F03 per year, F04 per month, F05 per amount; other COA: fixed per bill F06/F07 or ratio F08/F09; collection fee ratio when debt_fine_id in (8,9) else fixed; partial payments sum 2 windows; rounding half away from zero; due = end of next month; invoice date = last day prev month); water day2 01:00 for AP customer highrise; vacant unit common fee day2 02:00; contract AR installments invoice; AR import invoice; update overdue; auto PO invoice every 30m (from auto PO, remap COA by mas_param PO/AUTO_INVOICE src|dst). All: advisory lock, log_job_execution, per-candidate isolation, manual trigger.
Round1 fee = rate(ex VAT)*area*months; months= promotion|first_common_fee|period; end=start+period-1d; round2 aligned to project cycle (start day/month), prorate by days.
mas_param: INVOICE/COMMON_FEE, FINE, COLLECTION_FEE (coa codes 1050101,1050303,1050304)
PRD phase 2 list: e-Tax invoice/receipt, QR/Bill payment auto receive, bank reconciliation, debt/legal.
## confirmed in code
status: 1 DRAFT 2 WAITING 3 PARTIAL 4 PAID 5 OVERDUE 6 CANCELLED 7 CANCEL_REQUESTED
note create status: settled(<0.005): 2->4,3->4,4->4,5->3 ; still owing: 2->2 if debit note(เพิ่มหนี้) / ->3 if credit note; 3->3;4->3;5->5
cancel: OnsiteAdmin/VM/BM -> status 7 (request, notify RM of project email+in-app); others -> 6. Recognised card recurring & caller not accounting -> 7. Active receipt blocks. cancel date >= invoice date. cancel doc no from profile "cancel invoice" only on real cancel. GL Cancel + restore accrued in same tx; afterwards cancel card recurring. mode include (sync) / all (async job, one processing per project, max 2000). already cancelled msg "ใบแจ้งหนี้ใบนี้ถูกยกเลิกไปแล้ว". reject 7->2 history REJECT_CANCEL
period guard: locked_ar && !special_open -> "AR" ; locked_gl -> "JV"; not found -> error
accrued (advance receipt) auto deduction at invoice creation: by unit + project coa, FIFO list; deduct min(balance, remaining); history ACTIVE -> REVERSED on cancel; then status 2->4 or 2->3; GL line isAccrued with coa_advance_id and ex-VAT base share
zero-amount items skipped from GL; mixed AR/AP mapping rejected
card recurring auto created when common-fee/water collection period >= 2 months: start first day of item period month, span months; amount total; dominant COA