# AR RECEIPT notes (code verified)
status 1 PAID/สำเร็จ, 2 CANCELLED, 3 PENDING_CANCEL. type 1 invoice-ref,2 non-ref,3 advance. payment 1 transfer 2 cheque 3 credit card 4 cash 7 mPay
Deduct advance up to 3 accounts (unique each); difference->ADVANCE up to 2 accounts. advance requires customer_id; unit optional (NULL match).
Type1 pay_amount VAT-incl; type2/3 VAT included extracted 7/107. WHT base = pay-VAT if COA_WHT(before VAT) else pay; receipt WHT COA rate 3%.
netPayable = subtotal+vat-wht-discount-advance(+credit card fee if charge type 2). advance total <= amount due. payment required if net>0.
raw=paid-net: |raw|<=0.01 -> no differences allowed. short (raw<0): only OVER_SHORT <=10.00. over: OVER_SHORT<=10; REFUND only if >100; ADVANCE any (needs project_coa). sum differences = |raw|.
Type1: invoice must be payable status (2,3,5), prosecute checks; special invoice (receipt date before invoice posting date) cannot mix with normal; Type2: income type that has receivable not allowed; Type3 only is_ac accounts.
Credit card fee type 1 absorb / 2 charge customer (added to bank & Cr CREDIT_CARD_FEE).
GL: Dr bank(by bank coa, last gets remainder) total_paid; Dr WHT, Dr DISCOUNT, Dr ADVANCE(coa_id same as Cr), Cr FEE, Cr RETURN (refund), Cr advance coa, OVER_SHORT Cr if over/Dr if short (OVERPAY_VAT / OVERPAY_NON_VAT); revenue via items -> gl config engine; pre-invoice receipt -> Cr advance received (coa_advance_id else coa_id) + Cr VAT param. Params in mas_param module RECEIPT_GL: VAT, WHT, DISCOUNT, RETURN, OVERPAY_VAT, OVERPAY_NON_VAT, CREDIT_CARD_FEE.
GL posting date = first payment_date; cross-month transfer -> today (doc 62 pending transfer). Auto clear (decide) doc types 60 mPay, 61 normal/cheque/card, 62 cross-month transfer; auto clear validate before create.
Advisory lock per (project,customer,account type) for advance deduction (race safe).
Cancel: perms cancel|approval. status must be 1; advance created by this receipt already used -> blocked. approval perm -> immediate; unless cross-month (cancel date month != receipt date month or != any transfer date month) and role not accounting group -> request(status 3) notify RM. Cross-month request approve/reject only accounting. finalize: set 2, revert invoice paid (status recalculated: overdue if due<today else pending/partial), reverse advance, history (CANCEL/CANCEL_APPROVE + cancel doc no), GL cancel, reverse auto-clear (tolerate NotFound; pre-invoice also reverse advance clear JV).
Imported advance receipts cannot be cancelled by normal reversal; use adjust.
Print max 50 per call; original+copy; low-rise not-juristic AP project uses company "บริษัท สมาร์ทเซอร์วิส แอนด์ แมเนจเม้นท์ จำกัด (สำนักงานใหญ่)" (configurable in v2).
Refresh customers: current unit owners.