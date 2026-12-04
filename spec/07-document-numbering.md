# 07 — Document numbering

> **สรุป (TH):** รูปแบบเลขที่เอกสารเหมือนเดิมทุกตัวอักษร `{รหัสโครงการ}-{prefix}{ปี พ.ศ. 2 หลัก}{เดือน}{เลขรัน 4 หลัก}`
> แต่ v2 ออกเลขภายใน transaction ของ service เจ้าของเอกสาร (ไม่มีเลขหาย ไม่ต้องเรียกข้าม service)

## 1. Format (legacy, unchanged)
`{projectCode}-{prefix}{YY}{MM}{NNNN}` — example `20008-3269060001` = project `20008`, prefix `32`, year 2569 → `69`, month `06`, running `0001`.
- `YY` and `MM` come from the **posting/document date** of the document (not today), Buddhist era.
- Running number is per *(profile code, prefix, project, YY, MM)*, starts at `0001`, zero-padded to **at least** 4 digits. Legacy has **no upper limit** (`nextRunningNo` = `fmt.Sprintf("%04d", n+1)`): after `9999` the next number is `10000` (5 digits) — v2 keeps this; there is no "exhausted" error (an earlier draft invented `DOC_NUMBER_EXHAUSTED`).
- Exceptions kept from legacy: cheque lot `{projectCode}-{NNN}` (`spec/25`), JV adjust/card numbers follow the same profile mechanism.

## 2. Allocation (v2)
```sql
CREATE TABLE doc_sequence (                       -- full DDL: spec/db/01_common.sql
  id           bigint   GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  profile_code text     NOT NULL,
  prefix       text     NOT NULL,
  project_id   integer  NOT NULL,
  yy           char(2)  NOT NULL,
  mm           char(2)  NOT NULL,
  last_no      integer  NOT NULL CHECK (last_no >= 0),               -- no upper limit (legacy continues past 9999)
  CONSTRAINT doc_sequence_key_uniq UNIQUE (profile_code, prefix, project_id, yy, mm)
);
-- inside the business transaction:
INSERT INTO doc_sequence AS s (profile_code, prefix, project_id, yy, mm, last_no)
VALUES ($1, $2, $3, $4, $5, 1)
ON CONFLICT ON CONSTRAINT doc_sequence_key_uniq
DO UPDATE SET last_no = s.last_no + 1
RETURNING last_no;
```
Rolled-back transactions release the number (gap-free).
**Block allocation** (legacy `/document-number/generate-block`, used by batch creation): `last_no = last_no + N RETURNING last_no` gives numbers `last_no−N+1 … last_no` in one statement; the batch MUST use all of them or roll back. Every document table has `UNIQUE (project_id, doc_number)` (or per profile where legacy allowed the same number across profiles).

## 3. Profiles (id = legacy `mas_doc_no_profile.doc_no_id`, kept for traceability)
| id | Code | Document | Owner service | Prefix |
|---|---|---|---|---|
| 1 | `INV` | ใบแจ้งหนี้ | receivable | 21 |
| 2 | `REC` | ใบเสร็จรับเงิน | receivable | *legacy table* |
| 3 | `INV_CN` | ใบลดหนี้ | receivable | *legacy table* |
| 4 | `INV_DN` | ใบเพิ่มหนี้ | receivable | *legacy table* |
| 5 | `CANCEL_INV` | ยกเลิกใบแจ้งหนี้ (JV) | receivable | *legacy table* |
| 6 | `CANCEL_REC` | ยกเลิกใบเสร็จ (JV) | receivable | *legacy table* |
| 7 | `PO_31` | ตั้งหนี้ PO (JV doc 31) | payable | 31 |
| 9 | `CANCEL_PO` | ยกเลิก PO | payable | *legacy table* |
| 10 | `PO` | เลขที่ PO | payable | *legacy table* |
| 11 | `PA` | PA | payable | *legacy table* |
| 12 | `PV` | Payment Voucher | payable | 32 |
| 13 | `PV_POSTGL` | ผ่านรายการ PV | payable | *legacy table* |
| 14 | `ADJ_RECURRING` | ปรับปรุง recurring | ledger | *legacy table* |
| 15 | `PC` | เงินสดย่อย | payable | *legacy table* |
| 16 | `PC_POSTGL` | ผ่านรายการเงินสดย่อย | payable | 37 |
| 17 | `ADJ` | ปรับปรุงรายการ / tax transfer / ตั้งพักเงินโอน | ledger | *legacy table* |
| 18 | `CANCEL_PC` | ยกเลิกเงินสดย่อย | payable | *legacy table* |
| 19 | `DEBT` | หนี้ (phase 2 collection) | collection | *legacy table* |
| 20 | `ADJ_CANCEL_PO` / reverse adjust | กลับรายการปรับปรุง | ledger | *legacy table* |
| 21 | `WHT` | หนังสือรับรองหัก ณ ที่จ่าย | payable | *legacy table* |
| 22 | `RECURRING` | Card Recurring + initial JV | ledger | 45 |
| — | `RECOGNIZE_CARD` | รับรู้ Card | ledger | 46 |
| — | `CANCEL_RECURRING` | ยกเลิก Card | ledger | 47 |
| 23 | `RECONCILE_MPAY` | รับเงิน mPay (auto-clear) | ledger | 60 |
| 24 | `ADJ_VAT` | ปรับปรุง VAT | ledger | *legacy table* |
| 25 | `PC_POST_WHT` | Post WHT เงินสดย่อย | payable | 38 |
| 26 | `CANCEL_PV` | ยกเลิก PV | payable | *legacy table* |
| 28 | `CANCEL_CN` | ยกเลิกใบลดหนี้ | receivable | *legacy table* |
| 29 | `CANCEL_DN` | ยกเลิกใบเพิ่มหนี้ | receivable | *legacy table* |
| 30 | `REVERSE_PC_POST_WHT` | กลับรายการ WHT เงินสดย่อย | payable | 39 |
| 31 | `REVERSE_RECONCILE` | กลับรายการผ่านรายการ | ledger | 63 |
| 32 | `REVERSE_PENDING_TRANSFER` / `ACCOUNT_CLEAR` | ตัดเงินโอนรอตรวจสอบ / ล้างรายการ | ledger | 42 |
| 33 | `ADV_PAYMENT` | เงินทดรองจ่าย | payable | 51 |
| 34 | `CLEAR_ADV_PAYMENT` | เคลียร์เงินทดรองจ่าย | payable | 52 |
| 40 | `RECONCILE_AUTO` | ผ่านรายการ auto ช่องทางอื่น | ledger | 61 |
| 41 | `RECONCILE_PENDING_TRANSFER` | ผ่านรายการเงินโอนรอตรวจสอบ | ledger | 62 |

*legacy table* = the prefix is stored only in the legacy database, which was not read while writing this package. P03 MUST export it before seeding:
```sql
SELECT doc_no_id, doc_no_code, doc_no_prefix, doc_no_menu FROM mas_doc_no_profile ORDER BY doc_no_id;
```
and the cut-over migration MUST copy `last_no` for the current and previous month per (profile, prefix, project, YY, MM) from the legacy running table so numbering continues without duplicates.

## 4. Acceptance tests
1. 50 concurrent creations in the same project/month → numbers 0001…0050, no duplicates, no gaps.
2. A creation that fails after allocation rolls back → next number reuses it.
3. Posting date 2026-06-30 vs 2026-07-01 → `…6906…` vs `…6907…`.
4. Running number 9999 reached → the next document gets `…10000` (5-digit running part, legacy behaviour); no error.
