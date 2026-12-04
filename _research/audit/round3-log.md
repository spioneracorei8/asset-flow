# Audit round 3 (2026-12-04) — working log

Owner request: re-check the first prompt item by item and fix; verify the remaining specs against code sentence by sentence; rename the system to Asset Flow; decide open points so they follow the system's flow.

## 1. Spec verification against legacy code
Method: (a) automated — every backtick-quoted Thai message and UPPER_SNAKE code in `spec/*.md` (676) and every quoted English message (27) searched in the legacy Go/TS sources (`api/**`, `web/backoffice/src/**`); each miss classified (v2 identifier: job / template / file-purpose / v2 error code) or investigated; (b) targeted reading of numeric limits and rules in specs 20, 22, 24, 26, 28, 31, 33, 34, 35.

Fixed (legacy code wins):
- spec/07 + DDL: legacy has **no** upper limit on the running number (`nextRunningNo` = `%04d` of n+1 → `10000` after `9999`); the invented `DOC_NUMBER_EXHAUSTED` error and the `last_no ≤ 9999` CHECK were removed (they would have blocked documents).
- spec/07, 22, 28: reconcile profile code names are `RECONCILE_MPAY` (23, prefix 60), `RECONCILE_AUTO` (40, 61), `RECONCILE_PENDING_TRANSFER` (41, 62), `REVERSE_RECONCILE` (31, 63) — not `ADJ_RECON` / `REVERSE_RECON`.
- spec/22: receipt GL parameter key is `OVERPAY_NONVAT` (not `OVERPAY_NON_VAT`); list completed with `PENDING_TRANSFER_VAT/NONVAT`, `ADVANCE`, `REVENUE_VAT`.
- spec/21: vacant-unit texts — header `… จำนวนเงิน {full} และมีส่วนต่างจากห้องโอน {diff} รวมยอดสุทธิ {subtotal}`, full item = header + ` (ยอดเต็ม)`, transfer item `… จำนวนเงิน {amount} บาท`; dates in these texts are Gregorian.
- spec/12: import result messages replaced by the real legacy builders (`ไม่สามารถนำเข้าข้อมูลได้ …`, `นำเข้าข้อมูลสำเร็จ {s} จาก {t} แถว (…)`, `นำเข้าไม่สำเร็จ พบข้อผิดพลาด {n} รายการ …`).
- spec/20: creation from a draft is **always** background-processed with a reserved number block (not "async only above 50"); chunk size 50; print async when mode `all` or > 10 invoices; legacy notice text without its Smart World clause.
- Verified unchanged: posting limits 200/500/2,000; card limits 600 months, 500 batch/list, 50 manual lines, amount ≤ 999,999,999.99, auto-recognise retries 1 min / 5 min, ≤ 200 failures in summary; receipt print ≤ 50, ≤ 3 advance accounts, overpay 0–10 baht; text-file record widths (KBANK DCT 178/742/99, MCL 82/738/99, SCB 96/109/355/816/138/196/31 + SHA1 header); vendor/project/contract messages from round 2.

## 2. Rename to Asset Flow
Product name Asset Flow; technical id `assetflow`; prefix `af`; repo `asset-flow/`; legacy references unchanged; package folder name `nitiflow-system/` kept (renaming it would break the working session and links — the owner can rename it later, see README). 291 replacements by script, proto directory and realm file renamed, intros rewritten by hand. Re-validated DDL, protos, realm import + token, Kafka mTLS (validation log 2026-12-04).

## 3. Delegated decisions
`checklists/conflicts-and-decisions.md` §D (D-1 … D-10): CRM-owned project fields editable in Asset Flow; ใบต้นทาง message reworded; CN/DN legacy behaviour kept; prosecute labels from invoice-service; water readings committed with the invoice; "รายการที่รอผ่านใบเสร็จ" definition; text-file sequence; `.xlsx` only; phase-2 activation code; async PO card messages.

## 4. First prompt, second pass
`checklists/requirements-compliance.md` updated (items 21–22, audit evidence). No other gaps found.

## Residual risks
1. Values only in the legacy database (lookup names, parameters, document prefixes, role→permission matrix, profile codes) are exported in P03/P15 (`develop/database/` not read).
2. Rules that are not expressed as quoted strings or numeric constants in specs 20, 22, 24, 28, 31, 33–35 were checked by targeted reading, not every sentence; module prompts require porting the legacy decision functions with tests.
3. Kafka multi-node cluster, franz-go code paths, relay failover/throughput are tested by P01/P02/P16.
