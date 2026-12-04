# AP PO notes (code verified)
Status codes: DRAFT, SUBMIT(รออนุมัติ), VM/BM-APPROVE, RM-APPROVE, PM-APPROVE, ACC-APPROVE, SUBMIT_PA, SUBMIT-PV, PARTIAL_EVD, EVIDENCE_SUBMIT, CANCEL, REJECT. labels in purchaseOrderStatusLabelMap. logical filter PENDING_APPROVAL = 4 steps.
History actions SUBMIT APPROVE RETURN CANCEL EVIDENCE. Evidence CHEQUE_RETURN, CHEQUE_COPY, RECEIPT.
Create status by perms: acc -> PM-APPROVE (or RM-APPROVE when PM skipped); pm w/o acc -> not allowed; rm -> VM/BM-APPROVE; vm_bm -> SUBMIT; else DRAFT. highest wins acc>pm>rm>vm_bm.
Approve: from DRAFT/SUBMIT: vm_bm -> VM/BM-APPROVE; else rm -> RM-APPROVE (override skip). VM/BM -> rm -> RM-APPROVE; RM -> if pmSkipped acc->ACC else pm->PM; PM -> acc -> ACC. DRAFT override needs submit validation (invoice no + invoice date).
main_resp: approval:vm_bm only counts when user is project main responsible; accounting (approval:acc) loses vm_bm/rm/pm and approves only at ACC step.
Submit: only create perm w/o acc/vm_bm/rm, DRAFT.
Reject: DRAFT by vm_bm|rm; SUBMIT by rm too; else current step approver. -> REJECT + sync advance (CANCEL) + petty cash REJECT + remove auto-PO item.
Skip PM: project juristic registered(status 4) OR item coa in mas_param PO/SKIP_PM (e.g. 2590060) OR developer:juristic ratio 0:100.
Edit: DRAFT anyone; approval statuses only current-queue approver (limited fields); ACC only if had cancelled PA and has approval:acc. posting date editable only approval:acc.
Cancel: only ACC-APPROVE + cancel perm; no active PA/PV; accrual must exist; reason<=500, posting date in open AP & GL period; card recurring recognised blocks; replay idempotent with same details; new doc no profile 9 CANCEL_PO; GL cancel; ErrPurchaseOrderCancelGLPending retry.
ACC approve: in one tx: status+history, sync advance, reserve po_doc_code (profile 7), create GL account pair (period locked -> message); after commit: card recurring upsert if dates.
Amounts: RoundBank(2) split developer/juristic; VAT per side tolerance ±0.01; EXCLUDE_VAT coa -> no VAT; NO_CAL_DEVELOPER coa -> all juristic; highrise(bu 3) or juristic registered -> juristic bears all VAT (0:100). No negative amounts. net = totalAfterVAT - WHT - retention. WHT = base*rate/100 round2. EXCLUDE_COA not selectable except source docs; source doc (petty cash/advance) items locked.
doc profiles: 7 PO accrual, 9 CANCEL_PO, 10 PO code, 17 tax transfer; receipt 2, cancel receipt 6; CANCEL_INVOICE 5.