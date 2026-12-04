# S26 — Bank Text File (ไฟล์โอนเงินธนาคาร)

> สรุปไทย: รวม PV ที่จ่ายด้วยเงินโอนและสถานะจ่ายแล้วเป็นไฟล์เดียวตามรูปแบบธนาคาร (KBANK DCT/MCL, SCB DCT/MCL) เก็บใน MinIO แล้วให้ผู้ใช้ดาวน์โหลดไปอัปโหลดเองที่ corporate banking ระบบไม่ส่งไปธนาคารเอง
> Parity rule: widths, order and quirks below were read from the production generator. They are what the banks accept today. Do not "fix" them against the bank PDF/XLSX spec.

## 1. Business rules

| Rule | Detail |
|---|---|
| Eligible PV | `status = PAID`, `payment_method = TRANSFER`, same `project_id` as the file, not already in another non-cancelled text file |
| Minimum | at least 1 PV, else `text file requires at least one payment voucher` |
| Effective date | `>= today` (Asia/Bangkok) on create and on update, else `effective date must not be in the past` |
| Ineligible | if any selected PV fails the checks: `some payment vouchers are not eligible or already included in another text file` |
| Totals | header subtotal / vat / total_after_vat / wht / grand_total = SUM over selected PVs; `grand_total = SUM(net_amount)`. On export recompute from the PVs actually written (a cancelled PV drops out) |
| File code | `{projectCode}{serviceTypeCode}{YY(BE)}{MM}{DD}{seq}`; `seq` is a 2-digit running number per project + service type + day (legacy hard-coded `01`; v2 must increment so two files on one day never collide) |
| Status | `CREATED(1)`, `CANCELLED(2)`. Edit and cancel only while CREATED |
| Cancel | reason required (max 500). Sets `cancelled_at/by` on header and every voucher row, so the PVs become selectable again |
| Audit | actions `CREATE`, `UPDATE`, `DOWNLOAD`, `CANCEL` |
| Bank selection | builder = payer bank short name × service type. Only `KBANK` or `SCB` with `DCT` or `MCL`; anything else: `text file export does not support this bank service type` |
| SCB company id | `bank_account.company_id` required for SCB: `bank account is missing SCB company id required for text file export` |
| Storage | MinIO bucket `bank-text-file`, key `{bank}/{yyyy}/{MM}/{fileCode}.txt` where bank is `kbank` or `scb`. Download through a presigned URL, log `DOWNLOAD` |
| Encoding | TIS-620 bytes, CRLF line ends. Unmappable rune becomes `?` (1 byte) so widths never shift |
| Summary PDF | one file or many files merged into one PDF |

Text file list filters: project, bank account, service type, file code, PV code range, created date range, effective date range, status.

## 2. Encoding and field helpers (exact semantics)

Widths are counted in **runes before encoding**. `generateRecord(width, fields…)` joins the fields and returns an error when the rune count differs from `width`; that error aborts the whole export.

| Helper | Rule |
|---|---|
| `TIS620` | rune `< 0x80` → same byte; `0x0E01..0x0E5B` → `r - 0x0E00 + 0xA0`; otherwise `?` |
| `trunc(s,w)` | first `w` runes |
| `padR(s,w)` | truncate, then right-pad with spaces |
| `padL0(s,w)` | truncate, then left-pad with `0` |
| `amt2(a,w)` | round 2, shift 2 (no dot), padL0. `12345678.91,15` → `000001234567891` |
| `amtDot(a,w)` | round 2, fixed 2 decimals with dot, padL0. `300,13` → `0000000300.00` |
| `amt3(a,w)` | round 3, shift 3 (no dot), padL0. `125.25,16` → `0000000000125250` |
| `taxRateKbank(r,6)` | fixed 2 decimals with dot, padL0. `3` → `003.00` |
| `taxRateSCB(r,5)` | decimal string without trailing zeros, padL0. `3` → `00003`, `1.5` → `001.5` |
| dates | `YYMMDD`, `DD-MM-YYYY`, `CCYYMMDD`, `HHMMSS`, always Gregorian, Asia/Bangkok wall clock |

Rounding of amounts is decimal half-away-from-zero (`Round`), never binary float.

## 3. KBANK DCT (same bank) — record order `H`, then per PV `D`, `T`×n

**H — width 178**

| # | Value |
|---|---|
| 1 | `H` |
| 2 | `DCT` |
| 3 | padR(fileCode,16) |
| 4 | `000000` |
| 5 | 14 spaces |
| 6 | trunc(payerAccountNo,10) |
| 7 | 1 space |
| 8 | amt2(grandTotal,15) |
| 9 | 1 space |
| 10 | today `YYMMDD` |
| 11 | 25 spaces |
| 12 | padR(projectNameTh,50) |
| 13 | effectiveDate `YYMMDD` |
| 14 | padL0(count PV,18) |
| 15 | `Y` if fee type `PAYEE`, else `N` |
| 16 | 5 spaces |

**D — width 742** (the bank document says 487; production sends 742, last 255 are spaces)

| # | Value |
|---|---|
| 1 | `D` |
| 2 | padL0(index from 1,6) |
| 3 | 14 spaces |
| 4 | padL0(payeeAccountNo,10) |
| 5 | 1 space |
| 6 | amt2(netAmount,15) |
| 7 | 1 space |
| 8 | today `YYMMDD` |
| 9 | 25 spaces |
| 10 | padR(paVendorName,50) |
| 11 | paymentDate `YYMMDD` |
| 12 | padL0(count WHT lines,3) |
| 13 | padR(pvCode with `-` replaced by `0`,16) |
| 14 | 50 spaces |
| 15 | advice mode: `F` FAX, `E` EMAIL, else space |
| 16 | padR(fax only when mode F,50) |
| 17 | padR(email only when mode E,50) |
| 18 | amtDot(subtotal,13) |
| 19 | amtDot(whtAmount,13) |
| 20 | amtDot(totalAfterVat,13) |
| 21 | 10 spaces |
| 22 | padR(vendorTaxId,13) |
| 23 | padR(vendorAddress single string,120) |
| 24 | 255 spaces |

**T — width 99** (shared by DCT and MCL)

| # | Value |
|---|---|
| 1 | `T` |
| 2 | padL0(`05` individual / `07` juristic, 2) |
| 3 | padL0(PV line no,10) — same number on every T of one PV |
| 4 | taxRateKbank(rate,6) |
| 5 | padR(whtName,40) |
| 6 | amtDot(baseAmount,13) |
| 7 | amtDot(whtAmount,13) |
| 8 | amtDot(base × 1.07 when the PV has VAT, else base,13) |
| 9 | `1` |

Message record `M` is intentionally not produced.

## 4. KBANK MCL (other bank)

**H — width 82:** `H` · `MCL` · padR(payerAccountNo,10) · padR(fileCode,16) · effectiveDate `DD-MM-YYYY` (10) · 5 spaces · padL0(count,18) · amtDot(grandTotal,18) · `Y`/`N` charge flag.

**D — width 738:** `D` · padL0(index,10) · amtDot(net,13) · padR(vendorName,80) · padR(vendorAddress,120) · padL0(payeeAccountNo,20) · padR(pvCode `-`→`0`,16) · padR(vendorTaxId,13) · padR(payeeBranchCode,4) · padR(payeeBankCode,3) · padR(description,255) · 10 spaces · 50 spaces · advice mode (1) · padR(fax,50) · padR(email,50) · amtDot(subtotal,13) · amtDot(wht,13) · amtDot(totalAfterVat,13) · padL0(count WHT,3).

Then `T` records as in section 3.

## 5. SCB (BCM Domestic Payments) — DCT and MCL

Order: line 1 = checksum, `001`, `002`, per PV `003` `004` `005`×n `006`×(0..1), `999`.
Checksum = uppercase hex SHA-1 of the TIS-620 encoded body (everything after the checksum line), followed by CRLF. This SHA-1 is a file checksum required by the bank, not a security control.

`internalRef = 00000001` · `creditSeq = padL0(index,6)` · `accountType = "0" + digit 4 of payer account` · `branchCode = "0" + digits 1-3` (account shorter than 4 → `00`, `0000`).

| Rec | Width | Fields in order |
|---|---|---|
| 001 | 96 | `001` · padR(companyId,12) · padR(fileCode,32) · today `CCYYMMDD` · time `HHMMSS` · `BCM` · padR(fileCode,32) |
| 002 | 109 | `002` · product (`DCT`→`DCP`, `MCL`→`MCL`) padR 3 · effectiveDate `CCYYMMDD` · padR(payerAccount,25) · accountType(2) · branchCode(4) · `THB` · amt3(grandTotal,16) · internalRef(8) · padL0(count,6) · padR(payerAccount,15) · 9 spaces · 1 space · accountType · branchCode |
| 003 | 355 | `003` · creditSeq · padR(payeeAccount,25) · amt3(net,16) · `THB` · internalRef · WHT present `Y/N` · invoice present `Y/N` (Y when PV has PO code) · `Y` · `S` · 4 spaces · tax form (`00` no WHT, `03` individual, `53` juristic) · WHT running no(14) · WHT attach no(6) · padL0(count WHT,2) · amt3(sum WHT,16) · padL0(invoice count,6) · amt3(invoice total = PO subtotal,16) · WHT pay type (`3` when whtCode set, else `0`) · 40 spaces · transferDate `CCYYMMDD` · payeeBankCode(3) · padR(payeeBankShort,35) · payeeBranchCode(4) · padR(payeeBranchName,35) · `B` · notify (`F`/`E`/`N`) · 20 spaces · 1 space · 3 spaces · `04` · padR(description,50) · 18 spaces · charge (`B ` when PAYEE, else 2 spaces) |
| 004 | 816 | `004` · internalRef · creditSeq · padL0(vendorTaxId,15) · padR(vendorName,100) · padR(vendorAddress,210) · 10 spaces · 70 spaces · fax(10) · mobile(10) · email(64) · 100 spaces · 70 spaces · 70 spaces · 70 spaces |
| 005 | 138 | `005` · internalRef · creditSeq · padL0(wht seq,2) · amt3(whtAmount,16) · padR(`6`,5) · padR(whtName,77) · taxRateSCB(rate,5) · amt3(base,16) |
| 006 | 196 | `006` · internalRef · creditSeq · `000001` · padR(poInvoiceNo,15) · amt3(poSubtotal,16) · invoiceDate `CCYYMMDD` · padR(pvCode,70) · padR(poCode without `-`,15) · amt3(poVat,16) · 16 zeros · amt3(poWht,16) · `T` |
| 999 | 31 | `999` · `000001` · padL0(count,6) · amt3(grandTotal,16) |

SCB specifics:
- WHT running no: whtCode empty → 14 spaces; else runes 7–17 (index 6, length 11) padR 14.
- WHT attach no: empty → `000000`; else runes index 16 length 2, padL0 6.
- fax: empty → `0000000000`; longer than 10 → first 10; else padL0 10. mobile: remove `-` first, same rule. email: first 64, padR 64.
- `invoiceDate` fallback order: invoice date → PO date → payment date.

## 6. Acceptance tests (must exist in the repo)

1. Golden files: for each of KBANK-DCT, KBANK-MCL, SCB-DCT, SCB-MCL × {no WHT, 1 WHT, 2 WHT}; compare byte-for-byte with fixtures produced from the tables above.
2. Every line of every file has the exact width after removing CRLF.
3. Thai text in every padded field: file size in bytes equals the sum of widths plus CRLF.
4. SCB checksum re-computed by the test equals line 1.
5. Rune outside TIS-620 (emoji) becomes `?` and the width is unchanged.
6. Selecting a PV already in an active file is rejected; after cancelling that file it is accepted.
