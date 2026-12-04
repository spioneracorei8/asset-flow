# PA notes (code verified)
status SUBMIT(created) -> APPROVE / REJECT; APPROVE -> CANCEL. editable only SUBMIT. types PO | DIRECT_PO. create modes PURCHASE_ORDER | DIRECT_BILLING.
Create: each PO same project + same vendor + status ACC-APPROVE + not already in PA. net = totalAfterVat - wht - retention >= 0. deduction kinds WHT RETENTION ADJUSTMENT. multi PO -> adjustment not allowed (PA_MULTI_PO_ADJUSTMENT_NOT_ALLOWED). POs from petty cash/advance: deductions restricted (PA_PO_DEDUCTION_RESTRICTED). Direct PO: no adjustment/retention. is_wht = print cert || wht>0.
Approve (tx): locks PA; normal PA amounts must match POs (PA_PURCHASE_ORDER_AMOUNT_MISMATCH); PO -> SUBMIT_PA, direct PO -> PA_APPROVE, advance -> PA_ISSUED, petty cash -> PA_APPROVE(9); history; create PV DRAFT (no code), net = totalAfterVat - wht + cn/dn - retention.
Reject (reason): PA REJECT; release PO (prepayment_voucher_id cleared, status back) / direct PO.
Cancel only APPROVE (reason): if active PV DRAFT -> soft delete; if PAID -> PA_CANNOT_CANCEL_WITH_PAID_PV; revert advance, PO back to ACC-APPROVE, direct PO back; history CANCEL. Edit deductions on PA syncs source PO & refresh PO GL.
Pending tab merges PA + eligible PO + direct PO. permissions per status.
# DIRECT PO
DRAFT1 -> SUBMIT -> PA_APPROVE -> PV_APPROVE; CANCEL. items 2..500, one side only, >0, sum DR=CR (<=0.001) and = price incl VAT (0.01); WHT rate from master; attachments max files ≤10MB pdf/png/jpg; row_version 409; submit posts GL account pair with profile 7 number; cancel posting date GL period, reason<=500, profile 9; draft with GL evidence needs manual.
# TAX TRANSFER
eligible PO status SUBMIT-PV with VAT, is_clear_vat=false; perm create; posting date open GL; vat may differ -> diff leg coa from mas_param TAX_TRANSFER/DIFF_AMOUNT (exactly one coa); JV profile 17; sets tax_code(invoice tax no), tax_date, cleared. year options BE.
# PETTY CASH
status 1 DRAFT 2 PENDING_APPROVAL 3 VM_BM 4 RM 5 PM 6 TRANSFER(ACC approved) 7 REJECT 8 CANCEL 9 PA_APPROVE 10 PV_APPROVE 11 PARTIAL_EVD 12 EVIDENCE_SUBMIT
create: project must be high-rise OR non-VAT low rise (error "petty cash is allowed for high rise project only"); no open petty cash in project (closed statuses 6,7,8,9,10,11,12) else "some item is in pending"; code profile 15 with period BE yy mm; row_version.
submit target: rm perm ->4; vm_bm ->3; else 2; acc perm -> ApproveByAccounting (post all GL + PO + PA + status 6). approve: step or jump; reject reason. >60% of limit used -> notify VM/BM/RM. mail next approver: 2->VM/BM,3->RM,4->Accounting group.
item calc: vat 7% calc 3dp then 2dp half-away; wht=amount*rate; net = withVat - wht. voucher code "%04d/{period}". voucher total must not exceed limit (PETTY_CASH_LIMIT_EXCEEDED). attachments pdf/png/jpg ≤10MB upload-first path check.
GL: doc 37 (profile 16 PC_POST_GL) one per petty cash for non-WHT items (ref=petty cash), doc 38 (profile 25 PC_POST_WHT) per voucher with WHT (ref=voucher, vendor); legs from GL config: GTOTAL(Dr total with vat / Cr net), EXVAT, VAT, EXWHT(net), WHT leg replaced by Cr mas_param PC/WHT. Reverse = profile 30 'REVERSE PC' (doc 39) only doc 38; cancel profile 18 legacy. scope ALL|WHT_ONLY. WHT request flow per voucher: REQUESTED -> APPROVED (posts 38) ; REVERSED; only DRAFT/PENDING (2) statuses; cert 50 bis number.
newPurchaseOrder: payee vendor = project petty cash holder vendor, item coa from mas_param petty cash PO coa, amount totalNet, no VAT; auto approve PO as ACC and create PA.
Duplicate, export list/detail excel, GL pdf, WHT pdf, refresh vendor, refresh budget(limit).