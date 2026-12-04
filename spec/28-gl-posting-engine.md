# 28 — GL: Posting engine, account pairs (GL config), preview, cancel, refresh

> **สรุป (TH):** หัวใจการลงบัญชี — ทุกเอกสาร (ใบแจ้งหนี้, ใบเสร็จ, PO, PV, เงินสดย่อย, เงินทดรอง, ปรับปรุง) ส่งยอดมาให้ ledger
> จับคู่บัญชีจาก "ตั้งค่าคู่บัญชี" แล้วสร้าง JV ที่ Dr = Cr เสมอ รองรับดูตัวอย่าง (preview), ยกเลิก (กลับขา), ลงซ้ำแบบ version
> และใช้โปรโตคอล Prepare/Confirm เพื่อให้เอกสารกับบัญชีสำเร็จพร้อมกัน

Owner: `ledger`. Legacy: `gl-service/internal/core/services/{gl_posting_engine,gl_impl,preview_gl_impl,cancel_account_pair_impl,refresh_gl_impl,manual_gl_impl,account_pair_impl}.go`, `domain/gl_posting.go`, `invoice-service/GL_JOURNAL_VOUCHER_API_SPEC.md`, PRD `scaffold/docs/01-modules/master/master-gl-config/prd.md`.

## 1. Journal model
- `journal` (header): id, project, `doc_number` (unique per project + profile), `doc_no_profile_id`, `doc_no_type` (`AR|AP|JV`), `gl_type` (menu/source label, e.g. `ADJUST`, `RECURRING`), posting date, description, totals Dr/Cr, `source` (`MANUAL|IMPORT|REVERSE|COPY|CLEAR|SYSTEM`), customer/vendor/unit/house no/vendor-customer name snapshots, bank account (balance COA) + transfer date-time, `is_reversed`, `reversed_by_journal_id`, `original_journal_id` (copy), **`posting_state` (`PENDING|POSTED|VOIDED`)**, `posting_id`, `version`, audit columns, soft delete.
- `journal_line`: line no, COA id + code + name snapshot, Dr, Cr (exactly one > 0), description, `account_type_gl`, open-item fields (`is_cleared`, `cleared_amount`, `cleared_at`, `clear_id`).
- `journal_ref`: (`ref_module` `INVOICE|RECEIPT|PO|PV|PA|PC|ADV|CLEAR|JV`, `ref_doc_id`, `ref_doc_number`) — many per journal; used for idempotency, cancel lookup, hyperlinks.
- Ordering of lines in every generated JV: Dr first, then description, then COA code (legacy).

## 2. Document types and policies
`INVOICE, RECEIPT, PO, PV, PA, JV, PC, ADV` (+ CN/DN through INVOICE policy with their profiles). Each policy defines: profile for posting, cancel profile, `doc_no_type`, `ref_module`, `is_ar`. Cancel profiles: 5 INV, 6 REC, 9 PO, 18 PC, 26 PV, 28 CN, 29 DN, 31 REVERSE_RECONCILE. Reconcile profiles 23/40/41 are not "source" postings (skipped when locating originals).

## 3. Account pair configuration (ตั้งค่าคู่บัญชี, menu `config-gl`)
- Header key (unique): `document_type, gl_code (source COA), dimension, is_ar, is_juristic, is_vat, is_developer`. Duplicate → validation error naming the existing config.
- Detail rows 1…50: side (`DEBIT|CREDIT`), COA, `account_type_gl` ∈ `GTOTAL, VAT, EXVAT, WHT, EXWHT, PARTIAL, "EXVAT INYEAR", "EXVAT NEXTYEAR", BANK, DISCOUNT, FEE, ADVANCE, EXPENSE, VENDOR, "NET EXPENSE", OVERPAYMENT, "PENDING TRANSFER"`, pair code.
- Screens (FR-1…11): list + filters, create, edit, toggle active, soft delete, unsaved-changes guard, audit in the same transaction.
- **Amount mapping** per account type: GTOTAL = gross incl. VAT (Dr minus accrued/advance used), VAT, EXVAT = ex-VAT base, WHT, EXWHT = net after WHT, … `EXVAT INYEAR/NEXTYEAR` split common fee by months in the current year vs next year (a month = 30 days for this split). Amounts the document did not send → the leg is skipped (unpostable legs skipped); a PO may legitimately have zero total → zero legs.

## 4. Posting API (gRPC `PostingService`)
| RPC | Behaviour |
|---|---|
| `Prepare(PrepareRequest)` | batch ≤ 200 documents, ≤ 500 lines per document, ≤ 2,000 legs per document. Per document: period exists and GL scope open (`งวดบัญชีปิดแล้ว` / `ไม่สามารถบันทึกวันที่บันทึกบัญชีในงวดที่ปิดบัญชีแล้วได้`), config found (`ไม่สามารถลงบัญชีได้ เนื่องจากไม่มีคู่บัญชี …` with the key), legs computed, balanced (`ไม่สามารถลงบัญชีได้ เนื่องจากขาบัญชีไม่ดุล Debit: x, Credit: y`), extra legs (ready-made Dr/Cr with COA that must exist; detail defaults to COA name). Stores journals as `PENDING`. Returns `posting_id`, journal ids, numbers. |
| `Confirm(posting_id)` | PENDING → POSTED (idempotent) |
| `Cancel(posting_id)` | PENDING → VOIDED (idempotent; POSTED cannot be cancelled → use reversal) |
| `PrepareReversal(source ref, cancel profile, posting date, reason)` | locate the original by `journal_ref` (excluding non-source profiles), swap Dr/Cr, mark original `is_reversed` on confirm; prior reversal mismatch → `GL_CANCEL_PRIOR_REVERSAL_MISMATCH` |
| `Preview(...)` | same computation, no writes; used by P-PREVIEW-GL screens |
| `PostManual` (= `Prepare` with `manual = true`) | ready-made legs only, no idempotency by source (card recurring, adjust) — still Prepare/Confirm |
| `Refresh` (= `Prepare` with `version` + 1) | re-post a document (e.g. PA deduction change, advance clear bank, invoice advance-deduction cancel): soft-delete old journal + refs on confirm, post new |
| `GetJournalsBySource(ref)` | for document detail tabs "การลงบัญชี" |

**Idempotency** per document: key = (`ref_module`, source doc id, `version`). Same version + same amounts → return existing (`ALREADY_POSTED`); same version + different amounts → `ALREADY_EXISTS` 409; higher version → re-post (soft delete old); lower version → 409. Document number is supplied by the caller (source document number) and must be unique.
Amount equality uses epsilon 0.005 for comparing totals; legs are rounded 2 dp before balancing.

## 5. Posting protocol details (normative; see `spec/01 §4.4`)
State table `posting(id, owner_service, source_ref, idempotency_key unique, state, created_at, confirmed_at, voided_at, attempts)`. Sweeper: PENDING older than 2 minutes → `PostingOwnerService/Resolve` on the owner → confirm or void; owner unreachable → retry with backoff, alert after 30 minutes. Period close refuses while PENDING postings exist in that period (`PENDING_POSTINGS_EXIST`).
Shared client library `pkg/posting` (used by the `LedgerGateway` adapter, `spec/02 §1`); a use case looks like:
```go
// inside uc.tx.WithinTx(ctx, func(ctx context.Context) error { ... })  — the owner's business transaction
p, err := uc.ledger.Prepare(ctx, entity.PostingRequestFor(doc))       // sync gRPC PostingService/Prepare
if err != nil { return err }                                           // rolls back; Thai message from ledger
doc.PostingID = p.ID
if err := uc.repo.Save(ctx, doc); err != nil { return err }
return uc.events.Publish(ctx, entity.ConfirmPosting{PostingID: p.ID}) // outbox row → ledger.posting-command.v1
// WithinTx returned an error after Prepare → the gateway calls PostingService/Cancel (best effort); the sweeper covers the rest
```
Ledger's consumer `ledger.posting-confirm` confirms idempotently (POSTED → no-op, VOIDED → dead letter + alert because the owner committed a document whose posting was voided — the sweeper must never void a posting whose owner answers `COMMITTED`).

## 6. Preview GL screen
Shows legs grouped main vs reverse (cancel profiles go to the reverse group), totals, balanced indicator, account code + name, description; for posted documents shows journal numbers with links.

## 7. Acceptance tests (contract tests run against every owner)
1. Same document posted twice with the same version → one journal; with different amounts → 409.
2. Prepare then owner rollback → sweeper voids within 3 minutes; reports never show the VOIDED lines.
3. Prepare, owner commit, Confirm lost → sweeper confirms via Resolve.
4. Missing config for (INVOICE, coa 2217, dimension 2, ar, juristic, vat, not developer) → exact Thai message with the key.
5. 2,001 legs in one document → rejected.
6. Reversal of a reversed document → `เอกสารนี้ถูกกลับรายการแล้ว`.
7. Period close with a PENDING posting in the period → `PENDING_POSTINGS_EXIST`.
