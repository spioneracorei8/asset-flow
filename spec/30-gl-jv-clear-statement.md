# 30 — GL: Adjusting entries (JV), open-item clearing, pending transfers, statement upload

> **สรุป (TH):** ปรับปรุงรายการ (JV ลงบัญชีทันที ไม่มีร่าง), คัดลอก, กลับรายการ, ผ่านรายการจาก open item, ล้างรายการค้าง (Account Clear),
> ตั้งพัก/ตัดเงินโอนรอตรวจสอบ, นำเข้าเงินโอนจาก Excel และอัปโหลดไฟล์ Statement รายเดือน — ตามโค้ดเดิม

Owner: `ledger`. Legacy: `gl-service/internal/core/services/{journal_voucher_impl,journal_voucher_reverse_impl,journal_voucher_pending_transfer_impl,import_pending_transfer_impl,account_clear_impl,clear_item_impl,journal_voucher_print_gl_impl,bank_statement_impl}.go`, PRDs `scaffold/docs/01-modules/GL/{adjust-entries,upload-statement}/prd.md` (+ `data/data-dictionary.md`), UI `app/gl/adj-account/**`, `app/ar/statement/**`.

## 1. Adjusting entry (ปรับปรุงรายการ, menu `adj-account`)
- Posted on save (no draft); profile `ADJ` 17 (never from client); `doc_no_type` `AR|AP|JV` chosen; `gl_type = ADJUST`.
- Validation (exact messages): `ต้องมีรายการบัญชีอย่างน้อย 1 รายการ`; `วันที่บันทึกบัญชีไม่ถูกต้อง (YYYY-MM-DD)`; project scope `ไม่มีสิทธิ์ในโครงการนี้`; period `ไม่พบงวดบัญชีสำหรับวันที่บันทึก` / `งวดบัญชีปิดแล้ว`; amounts `จำนวนเงินต้องไม่ติดลบ`, `รายการที่ {n} ต้องเป็น Debit หรือ Credit อย่างใดอย่างหนึ่ง`, `รายการที่ {n} ต้องระบุจำนวนเงิน`, `รายการที่ {n} coaId ไม่ถูกต้อง`, `ไม่พบผังบัญชี (coaId={id})`; balance → unbalanced message (`spec/28`).
- Optional header data: customer or vendor, unit, house no, vendor/customer name, bank account (stores the **balance COA** id) + transfer date-time (RFC 3339), reference document number, description.
- **Source document** (`typeId`): 1 invoice, 2 receipt, 13 PV (ref module by type, others JV). The non-cancel JV of the source is located; reference number defaults to it. A reference already fully cleared → `เลขที่เอกสารอ้างอิงถูกใช้งานแล้ว กรุณาตรวจสอบอีกครั้ง`. When the lines use an account that has an active month-end config for Reconcile-In (types 1, 2) or Reconcile-Out (type 13) and not from open items → the **whole source JV is stamped cleared** and source = CLEAR.
- **Copy** (`make_a_copy`): from a non-reversed JV (`jvCopyReversedMessage`); new document without reference number; `original_journal_id` + audit keep the trace; customer/vendor/unit/pending-transfer data reset.
- **Reverse** (`reverse`, managers): not already reversed (`เอกสารนี้ถูกกลับรายการแล้ว`), period of the reverse date open, swap Dr/Cr (Dr first then code), reference to the original, profile 20 (or 31 for auto-clear reversal), source REVERSE, `gl_type` copied, pending-transfer usages returned.
- **Delete**: soft delete only when not reversed (legacy rule from PRD; code: officers create/delete/import/copy/clear; managers reverse).
- **Print GL** PDF per journal (`spec/34`).
- List filters: project(s), document type (JV/AR/AP), number range on document or reference number, accounts, description, date range; sort doc number, reference, posting date, amount, created; page ≤ 500 (`jvListPageMaxLimit`). Rows show reference links (from `journal_ref`).

## 2. Open items and clearing
- Open item = journal line not cleared whose chart-of-account flag `is_clear_item` is set, in a journal that is not reversed; remaining = amount − cleared amount. (An earlier draft named a project-COA flag `is_open_item`; it does not exist in legacy.) Open-item and JV lists page at most 500 rows.
- **Account picker of the open-item / adjusting screens** (legacy master `GET /mas-gl/open-item`, `FetchOpenItemFromProject`): union of every active chart account (status 2) that is mapped in any active project COA (not scoped to the project — legacy C# behaviour), the project's active receiving/paying bank accounts' COA, and their balance COA; ordered by code; text search on code, name, bank suffix. Since legacy `026ffc6` (2026-12-04) the `isOpenItem` filter is **ignored** (accounts are listed whether or not `is_clear_item` is set).
- **Pass entry from open items** (`fromOpenItem`): JV lines carry `docReferId` = source line id; each referenced once (`รายการที่ {n} อ้างอิงรายการต้นทางซ้ำกับรายการที่ {m}`), at least one (`ผ่านรายการต้องมีรายการที่อ้างอิงรายการต้นทางอย่างน้อย 1 รายการ`); not combinable with copy or with `docReferId` header.
- **Account clear** (`trans_clear_item`, profile 32, prefix 42): select ≥ 2 items (`ต้องเลือกรายการอย่างน้อย 2 รายการ`), unique ids, optional partial amounts (> 0, ≤ remaining: `รายการที่ {n} ยอดที่เคลียร์เกินยอดคงเหลือ ({remaining})`), item checks (`ไม่อยู่ในโครงการที่เลือก`, `ไม่ใช่บัญชีที่เคลียร์ได้`, `อยู่ในเอกสารที่ถูกกลับรายการแล้ว`, `ถูกเคลียร์แล้ว`). The clear JV swaps each item's side, must balance, lines sorted Dr first; header copies unit/house/customer/name when all items share them; refs point to the **real source documents** (invoice/receipt/PV; PO keeps module PO but shows the JV number). Stamps `cleared_amount += amount` and `is_cleared` when fully cleared.

## 3. Pending transfers (เงินโอนรอตรวจสอบ)
- **Import** (Excel; ≤ 10 MB — `ไฟล์มีขนาดเกิน 10MB`; legacy code has no row cap (the PRD's 1,000 rows is not enforced); all-or-nothing): per row project code (A), receiving bank account number (B), amount, transfer date (D) + time. Creates one JV per row: Dr balance COA of the receiving account, Cr pending-transfer COA (parameter by project VAT), posting date = transfer date, source IMPORT, profile 17. Row errors with column letters: `ไม่พบรหัสโครงการ`, `ไม่พบบัญชีเงินโอนรอตรวจสอบ (mas_param)`, `ไม่พบงวดบัญชีของวันที่โอน … (โครงการ …)`, `งวดบัญชีของวันที่โอน … ปิดแล้ว (โครงการ …)`, `ไม่พบบัญชีธนาคาร (บัญชีรับ) ของเลขบัญชีนี้ในโครงการ`, `วันเวลาที่โอนเงินไม่ถูกต้อง`.
- **Manual pending-transfer JV** (adjusting-entry form with the `ตั้งพักเงินโอนรอตรวจสอบ` tick: receiving bank account + transfer date + time): an extra tick **`ยอดยกมาก่อนบริหาร/cross bank`** is shown only while the pending-transfer tick is on (removing that tick clears it) and is stored as `journal.is_cross_bank` — the server keeps it only when a transfer date is present (legacy `gl-service` `833fdbb`, 2026-12-04, `IsCrossBank: req.IsCrossBank && transferDate != nil`). Imported deposits are never cross bank. A cross-bank deposit may be consumed **partially** by receipts (`spec/22 §4.1`); any other deposit only by an exact-amount receipt.
- **Fully used deposit**: when the deposit (credit) legs of a pending-transfer JV are all cleared — by a receipt's auto-clear or by an account clear — the balance (debit) leg of the same JV is stamped cleared too (`cleared_amount` = full amount, same `clear_id`), so neither leg appears as an open item; reversing the clearing JV resets both through `clear_id` (legacy `clearPendingTransferBankLegsTx`). An open-item search never lists a line that is already cleared, even when an old usage-history row still shows a remaining amount.
- **Usage** (type 32): JV that uses a deposit: requires the deposit (`กรุณาเลือกเอกสารเงินโอนรอตรวจสอบ (docReferId)`), not with open items, deposit has a credit line (`เอกสารเงินโอนรอตรวจสอบไม่มีรายการ Credit`), not reversed, remaining > 0 (`เลขที่เอกสารอ้างอิงถูกใช้งานแล้ว…`), used = total credit ≤ remaining (`ยอดเงินโอนรอตรวจสอบคงเหลือไม่พอ (คงเหลือ x)`); profile 32; history row `pending_transfer_history(bank line, deposit journal/line, target journal, used, remaining)`.
- Receipts with cross-month transfers consume deposits automatically (`spec/22 §4.1`).

## 4. Typeahead / reference APIs
`ListClearReferences(documentNumberCode, project, search, transfers match)`, code options by profile, open-item search (filters: project, account, date, document/ref number range, customer, unit).

## 5. Upload statement (menu `statement` under AR; `upload-statement` permissions)
- Grid of the project's **receiving** bank accounts × 12 months for a selected BE year (min year 2025); columns: ลำดับ, โครงการ, ชื่อธนาคาร, เลขที่บัญชีธนาคาร, ปี, เดือน, ไฟล์ Statement (`📎 n Files` or `-`), วันที่บันทึก (`dd/mm/yyyy HH:mm:ss` BE), ผู้บันทึก, การจัดการ.
- Per cell: up to **3** files; types csv, xlsx, txt, pdf, png, jpg, jpeg; size ≤ 15 MB (code); unique (project, bank account, year, month); upload and delete audited (`UPLOAD`, `DELETE_FILE`) in the same transaction; delete is soft + removes the object; download with original file name; zip download of many.
- Messages: `อัปโหลดสำเร็จ`, `ลบไฟล์สำเร็จ`.

## 6. Acceptance tests
1. JV with one line Dr 100 and Cr 100 on the same line → `รายการที่ 1 ต้องเป็น Debit หรือ Credit อย่างใดอย่างหนึ่ง`.
2. Copy a reversed JV → rejected; copy normal → new number, no reference number.
3. Account clear of invoice open item 1,070 with receipt open item 1,000 and partial 1,000 → unbalanced error unless amounts equal; balanced clear → items stamped, refs to both documents.
4. Import pending transfers with one row in a closed period → nothing created, row error column D.
5. Usage larger than remaining → error with remaining amount.
6. Upload 4th statement file → blocked.
7. Manual pending-transfer JV with the cross-bank tick → `is_cross_bank = true`; the same tick sent without a transfer date → stored false; when its deposit is fully used, both legs leave the open-item list and reversing the clearing JV brings both back.
