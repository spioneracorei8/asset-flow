# Completeness audit — findings log (2026-12-02)

Legend: ❌ wrong (contradicts legacy code) · ⚠️ missing · 🔧 inconsistency inside package · ✅ fixed

## A. Content errors vs legacy code
- ❌ spec/21 §2 water job: legacy = ONE project-wide invoice (type 7, status 2) per month to `mas_project.ap_invoice_customer_id` for projects `is_developer AND dimension 2 AND active AND ap customer set` with active AR water COA (`is_water`,`is_ar`); units with `ownership_transfer_date IS NULL OR in previous month`; amount per unit = (water_meter_current − water_meter_last_month) × `water_rate`; meter < previous or NULL → project error, no invoice; total 0 → skip; VAT exclusive when COA is VAT; invoice/posting date = 1st of current month, due +30; one item per unit `ค่าน้ำ งวดเดือน {เดือน} {ปี} ห้อง {house}` with meter prev/current/units; idempotency project+type7+date+action WATER_INVOICE_JOB; lock 8102031. Spec wrongly said per-unit invoices, meter maintenance/treatment, minimum charges.
- ❌ spec/21 §3 vacant unit: legacy = project-wide invoice type 7 to AP invoice customer, same project filter, units `unit_status_id IN (1 AVAILABLE, 4 SHOP_AP)` full month `common_fee_rate × area`; plus per transferred-last-month unit difference `(rate×area)/days_prev_month × transfer_day` (rounded per unit); subtotal → VAT; item texts (see legacy doc §6); date = 1st of billing month; due +30; idempotency project+type7+date+action VACANT_UNIT_COMMON_FEE; COA `coa_id=1, is_project_common, is_ar`.
- ❌ spec/21 §1 customer auto invoice: missing eligibility (owner type UCT_1 = id 1, exclude unit_customer_type 4 Migrate / 5 AP Owner, move_out_date NULL, `crm_data_flg = TRUE`, project `is_developer`, active, `project_code NOT LIKE '%CAP%'`), Phase 1 = move-in **today**, round 1 invoice date = move-in else job date, VAT extraction `rate/(1+vat)` then VAT on top, type 8, COA 1 common, batch 500, `trans_auto_invoice_history` unique (unit_customer, round), `map_unit_customer.autoinvoice = end_date + 1`, manual params projectCode/houseNo/date.
- ❌ spec/21 §6 auto-PO invoice: legacy reads payable tables directly (`trans_auto_po.invoice_id IS NULL`, auto_po items with PO) → invoice type 7 to AP invoice customer; amounts/VAT copied from PO items; COA remap param `PO/AUTO_INVOICE` "src|dst,…" to project COA of same project; date = 1st of auto-PO month; due +30; AR period check; idempotency `UPDATE trans_auto_po SET invoice_id … WHERE invoice_id IS NULL`. v2 must do it via payable event + `MarkAutoPoInvoiced` command.
- ❌ spec/20/22 prosecute status: ids 1 & 2 (invoice-service labels 1 เตรียมฟ้องร้อง, 2 ฟ้องร้อง; receipt-service comments 1 อยู่ระหว่างฟ้องร้อง → block, 2 ฟ้องร้องเสร็จสิ้น → only users with `receipt:approval`). Update API: values NULL/1/2, not when cancelled/cancel-requested, same-status error, optimistic check.
- ❌ spec/22 §5 imported advances: there IS an adjust function: `VOID`/`ADJUST` (reason required, new amount > 0, ≥ consumed `ยอดแก้ไขต้องไม่น้อยกว่ายอดที่ถูกนำไปใช้แล้ว`, already void `ยอดรับล่วงหน้านำเข้าถูกยกเลิกแล้ว`), needs `receipt:approval`; import is payment-free, no GL, idempotency key, duplicate receipt-code check per project.
- ❌ spec/12 address types: legacy ids 1 ตามบัตรประชาชน, 2 ติดต่อได้, 3 ส่งเอกสาร, 4 สำหรับออกเอกสาร (spec/DDL invented names).
- ❌ spec/12/DDL unit-customer relation: legacy `unit_customer_type_id` lookup (1 owner/UCT_1, 4 Migrate Customer, 5 AP Owner, others from legacy table) — spec invented OWNER/CO_OWNER/TENANT/RESIDENT. Auto-invoice date lives on unit_customer (`autoinvoice`), spec/12 §1 put it on unit.
- ❌ spec/11 §2.5 "minimum charge" for water invented → remove; add `water_rate`, `ap_invoice_customer_id`, general-info brand / developer / account system.
- ❌ spec/24 §7 auto-PO categories: codes S001/R001, names from work-category master (PRD: ค่ารปภ. / ค่าคนกวาด); PRD says WHT W53031 + status "อนุมัติโดยบัญชี", code uses W03031 + "รออนุมัติโดยบัญชี" → code wins, list in conflicts.

## B. Missing features (legacy endpoints without spec)
- ⚠️ Water meter readings import (`invoice-service /meter/water/excel`, `/meter/water/validate`) — readings stored on unit (current / last month).
- ⚠️ Invoice: manual "cancel advance deduction" (`/:id/accrued`, `/:id/accrued/cancel`) with status re-derivation + GL refresh; `refresh-gl`; `prosecute-status` update; draft item move; temp cleanup.
- ⚠️ PO evidence flow (cheque-return / cheque-copy / receipt) and statuses PARTIAL_EVD / EVIDENCE_SUBMIT + petty cash sync; file param module PO_EVIDENCE.
- ⚠️ Document number block allocation (`generate-block`).
- ⚠️ Reference/lookup data catalogue (≈50 lookups from master routes: vat, wht, bank types/service/fee/alert, credit fee, genbarcode, fine, period, discount, address, title, identity type, customer type, unit status, unit-customer type, coa request status, document type, dimension, account type GL, petty cash/pv/adv statuses, bu, board positions, phone types, payment terms, contract statuses, brands, developers, account systems, work categories, invoice status/type/income category, receipt type/status/payment type, invoice detail type, report types).
- ⚠️ Parameter catalogue (mas_param modules/keys) — referenced everywhere, never listed; ownership inconsistent (01 says master + platform facade, 04 says identity).
- ⚠️ Inbound Smart World integrations not listed as cut: receipt `/sw/post-receipt`, `/:id/resend-sw`; invoice `/sync/smartworld`, `/sync/customer/:id`; master `/gateway/api/*` (CRM link), `/users/publish-*`.
- ⚠️ Preview-GL PDF print (`/:id/preview-gl/pdf`).

## C. Package consistency issues
- 🔧 spec/01: `spec/28 §9` (no such section) · `JobService/Run|List` vs proto `RunJob|ListJobs` · `AttachFiles` vs `Attach` · buf "DEFAULT" vs STANDARD · platform "numbering admin" (numbering is per service) · parameter ownership.
- 🔧 spec/12 line 27 `spec/10 §6` → `§3.1`.
- 🔧 spec/28 lists RPCs `PostManual`, `Refresh` not in proto → describe as Prepare(manual=true) / Prepare(version+1).
- 🔧 spec/20 `UpsertCardRecurringFromSource` vs spec/31/09 `UpsertFromSource`.
- 🔧 spec/08 `JobService/Run`.
- 🔧 DDL: master lacks `ap_invoice_customer_id`, `water_rate`, `is_developer` exists; unit lacks `unit_status_id`, `ownership_transfer_date`, meter columns; project_coa lacks `is_water`, `is_project_common`; customer_address types; unit_customer type; receivable lacks auto_invoice_history, water meter; payable lacks evidence, auto_po invoice link.

## D. Prompt quality
- 🔧 All prompts lack: Deliverables list, Constraints/Out of scope, explicit DoD link, Handoff, session split plan; P03–P16 lack Goal line.
- 🔧 Module prompts don't list cross-cutting specs (04 permissions, 05 UI patterns, 06 files, 07 numbering, 08 jobs, 09 proto rules, 34 PDFs).
- 🔧 Acceptance sections not referenced by any prompt: spec/07 §4 (items 2–4), spec/08 §3, spec/03 §8 items 1,4,6,7,8 (partly), spec/34 has none.
- 🔧 spec/00 not referenced by master prompt.

## Status after fixes (2026-12-03)
- ✅ A (content errors): spec/21 rewritten (§1–§8, incl. co-owner join, contract-AR grouping, overdue + two resume jobs); spec/20 prosecute + invoice types; spec/22 prosecute + imported advances; spec/12 address / unit-customer / unit fields; spec/11 water, AP invoice customer, BU, general info; spec/24 auto-PO categories, WHT, BU; contract PO grouping.
- ✅ B (missing features): water-meter import (spec/20 §2.2), advance-deduction cancel (§5.1), prosecute update (§5.2), refresh GL (§5.3), PO evidence (spec/24 §6), doc-number blocks (spec/07), parameters + lookups (new spec/14), notification catalogue (spec/06 §4.1), Excel export catalogue + preview-GL PDF (spec/34), inbound integrations listed as cut (spec/01 §1), unit export deed, customer mockup code, vendor site-service sync cut.
- ✅ C (consistency): all items; automated checks: 0 broken cross-refs, 0 RPC name mismatches, every acceptance section owned by a prompt, every spec referenced by a prompt.
- ✅ D (prompts): all 18 prompts rewritten with Goal / Depends / Read first / Legacy sources / Scope / Deliverables / Sessions / Constraints / Acceptance / DoD / Handoff + `prompts/_COMMON.md`.
- ✅ DDL re-validated on PostgreSQL 18 (validation-log 2026-12-03).

## Residual risks (not re-verified line by line in this audit)
1. Module specs 11, 13, 23, 25, 27, 29, 30, 32 were written from code-verified notes and spot-checked against routes, but not re-read sentence by sentence against code in this audit; their prompts instruct the AI to port legacy decision functions with tests (mitigation).
2. Report specs (spec/33) define the catalogue and verification method; column-level layouts are taken from legacy renderers at implementation time (legacy code available in the repo).
3. Values that live only in the legacy database (lookups, parameters, document prefixes, role-permission matrix, invoice-type names) are exported in P03/P15; migration blocks on unknown values.
4. Interactive Keycloak browser MFA flow and the full PDF visual baselines are verified only during implementation (P02/P04/P07–P13).

## Spot-check round on PRD-derived specs (2026-12-03)
- ❌→✅ spec/23 §1: AR import validation rewritten from code (codes + Thai messages; total must equal ex-VAT + VAT **exactly**, not ±0.01; invoice date strictly before due date; consistency per invoice code).
- ❌→✅ spec/23 §1–2: imported AR invoices keep the legacy invoice code and status and are **not posted to GL**; imported advances are payment-free and **not posted**.
- ❌→✅ spec/13 §1 + DDL: vendor code prefix by business type V01/V02/V03; save actions DRAFT / APPROVE_REQUEST / SUBMIT.
- ⚠️→✅ spec/35: documented that legacy wires only 3 of 8 accounting cards; "receipts pending pass" has no legacy query → open question.
Lesson: specs written from PRDs had a higher error rate than those written from code notes; P05/P08/P14 prompts instruct porting from code with tests.

## Round 2 (2026-12-03/04)
Owner additions (Kafka, PK `id`, clean architecture) implemented across specs, DDL, protos and prompts; original prompt re-checked item by item (`checklists/requirements-compliance.md`); specs 11, 13, 23, 25, 27, 29, 30, 32 re-read against code sentence by sentence plus the card-recurring flows of 20/24/31. Full list of corrections and residual risks: `_research/audit/round2-log.md`.

## Round 3 (2026-12-04)
Rename to Asset Flow, automated message/code audit of all specs against legacy code, delegated decisions (§D). Details: `_research/audit/round3-log.md`.
