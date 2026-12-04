# 40 — Phase 2 features (designed for v2, built after go-live of phase 1)

> **สรุป (TH):** ฟีเจอร์รอบที่ 2 ที่ออกแบบให้ต่อยอดจาก phase 1 ได้ทันที — ติดตามหนี้และคดี, กระทบยอดธนาคารเต็มรูปแบบ,
> QR รับชำระ + จับคู่ statement อัตโนมัติ, สินทรัพย์ถาวร, งบประมาณและประมาณการเงินสด, รายงานผู้บริหาร, ใบขอซื้อ (PR),
> พอร์ทัลลูกบ้าน, ตั้งค่าสายอนุมัติเอง, ปิดบัญชีสิ้นปี, e-Tax แบบสร้างไฟล์ในระบบ — ทุกตัวอยู่ในระบบเดียว ไม่ส่งข้อมูลออกนอกระบบ

Rules for every phase-2 module: same architecture (`spec/01`), clean-architecture layout and `id` primary keys (`spec/02`), Kafka messaging rules (`spec/15`: new topics added to the catalogue, outbox/inbox, ACLs — e.g. `collection` consumes `receivable.invoice.v1` and publishes `collection.case.v1` so receivable updates `prosecute_status`; `portal` consumes `platform.notification-push.v1` for the resident inbox), conventions, security, UI patterns; new menus and permission keys registered in `identity`; posting only through `ledger` (`spec/28`); no external connections. Priorities (suggested build order): P2-1 → P2-11.

## P2-1 Debt collection & legal (ติดตามหนี้และคดี) — service `collection`
Purpose: replace manual Excel tracking; drive invoice `prosecute_status`.
- **Debtor worklist**: units with OVERDUE invoices, aging buckets (1–30, 31–90, 91–180, 181–365, > 365), last contact, promise-to-pay, assigned collector; filters project/bucket/amount.
- **Contact log** (call/visit/letter/LINE-in-person): date, channel, result code (`ติดต่อได้`, `ไม่รับสาย`, `นัดชำระ`, `ปฏิเสธ`), promised date/amount, note, attachments.
- **Letters**: ฉ.1 / ฉ.2 (หนังสือเตือน), Notice 1 / Notice 2 — templates per project type, numbered (profile `DEBT` 19), generated PDF into the unit owner's portal inbox and printable for registered mail (tracking number field).
- **Legal case**: open case (units, invoices, total claimed, lawyer, court, case no) → stages `ฟ้องร้อง` → `พิพากษา` → `อายัด` → `บังคับคดี` → `ปิดคดี`; each stage dated with documents and costs (costs can be billed to the debtor as invoice type "ค่าใช้จ่ายทางคดี" through `receivable`). Opening a case sets `prosecute_status = 1` on the included invoices; closing sets `2`.
- Roles: Legal, LegalManager (existing), CallCenter (contact log only), RM/VM/BM (view).
- Acceptance: opening a case blocks receipts for its invoices with the legacy message; closing allows accounting-only receipts.

## P2-2 QR payment & statement auto-matching — `receivable` + `ledger`
- Invoice PDF gets a **Thai QR Payment (PromptPay Bill Payment, EMVCo tag 30)** with Biller ID from the project receiving account and Ref1 = invoice number, Ref2 = house no (generated offline, no bank API).
- Statement import parsers (CSV/XLSX/TXT per bank: KBANK, SCB, BBL, KTB, BAY first) on top of `spec/30 §5` uploads → statement lines table.
- Matching engine: exact Ref1 → invoice; else amount + date ± 1 day + house no fuzzy; candidates scored; accountant confirms in a P-WIZARD; confirmation creates receipts (type 1, method transfer) in batch with the same rules as `spec/22`; unmatched lines can become pending transfers (`spec/30 §3`).
- Acceptance: 1,000 statement lines with Ref1 → ≥ 99 % auto-matched; no receipt is created without confirmation.

## P2-3 Bank reconciliation (กระทบยอดธนาคาร) — `ledger`
Per bank account and month: book balance (GL balance COA), bank balance (statement), list of outstanding cheques (PV cheques not encashed), deposits in transit (pending transfers), bank charges/interest not booked (create JV from the screen); reconciliation report (signed by preparer/reviewer); lock the month's reconciliation; integrates with report-25.

## P2-4 Fixed assets (สินทรัพย์ถาวร) — service `asset`
Register (category, cost, acquisition date from PO/PV link, location/building, useful life, residual value, method straight-line), monthly depreciation job posting JV (Dr depreciation expense / Cr accumulated depreciation per category config), disposal/sale/write-off with gain/loss JV, transfer between locations, tagging with QR labels, asset register report.

## P2-5 Budget & cash forecast (งบประมาณ / ประมาณการเงินสด) — service `treasury`
- Annual budget per project × expense/income COA × month (import from Excel, approval by committee proxy role), revisions with versions.
- Budget check on PO create: warning at 80 %, block at 100 % unless `budget:override` (configurable per project).
- Budget vs actual report (monthly, YTD, variance %, charts).
- Cash forecast: opening cash (bank balances) + expected receipts (invoices due × historical collection rate per aging bucket) − expected payments (approved PA/PV, recurring contracts, payroll-like fixed costs) → 13-week and 12-month view; alerts when forecast < minimum cash parameter.

## P2-6 Management reports & dashboards — `report`
Executive dashboard (collection rate, overdue trend, cash position, budget variance, top debtors, AP aging, period-close status per project), RM/Director portfolio view, drill-down to documents; scheduled monthly management pack into inbox. Charts follow the accessible palette (`spec/05`), every chart has a data table toggle.

## P2-7 Procurement (PR → RFQ → PO) — service `procurement`
Purchase request by on-site staff (items, estimated amounts, attachments), approval by the same hierarchy as PO, request for quotation to ≥ 3 vendors (quotes recorded manually), comparison sheet, award → creates PO draft in `payable`. Thresholds per project parameter (e.g. > 50,000 needs 3 quotes).

## P2-8 Resident portal — service `portal` + separate Next.js app (mobile-first)
Keycloak realm `assetflow-resident` (separate realm, passwordless e-mail/phone OTP **without** external SMS: OTP shown via LINE-less channel → decision D-9: one-time activation code printed on the invoice by default, e-mail OTP only when the own SMTP relay is enabled). Features: view invoices/receipts/statements, download PDFs, Thai QR to pay, payment-slip upload (creates pending transfer for accounting to verify), announcements and phone directory (`spec/11 §2.8`), maintenance request (ticket) — staff side in Asset Flow. Strict tenant isolation: a resident sees only units they own/rent.

## P2-9 Configurable approval workflows — `identity` + each service
Rule table per document type: conditions (project type, amount range, COA group) → ordered steps (role, any/all, SLA hours, escalation role). Phase-1 hard-coded chains (PO, petty cash, advance) become default rules with identical behaviour; changing rules requires AdminAF + audit. Escalation notifications when SLA breached.

## P2-10 Year-end close (ปิดบัญชีสิ้นปี) — `ledger`
Wizard: verify all 12 periods locked, no PENDING postings, trial balance balanced → generate closing JV (income/expense to retained earnings per project COA config) dated last day of fiscal year → opening balances for the next year (balance-sheet accounts carried forward) → lock year. Reversible only by AccountingManager + FinAccDirector (two approvals).

## P2-11 e-Tax invoice / receipt (in-system generation only)
Generate e-Tax invoice/receipt files (XML per ETDA ขมธอ.3-2560 + PDF/A-3 with embedded XML) signed with the company certificate stored in an HSM/KMS-backed signer inside the cluster; files available for download and manual submission by authorised staff. **No automatic transmission** to the Revenue Department or service providers (requirement: no data sent to other systems). Toggle per company.

## Acceptance (phase-level)
Each P2 module ships with its own spec section expanded into `prompts/P2x-*.md` using the same prompt template and must pass the same Definition of Done (`spec/02 §11`).
