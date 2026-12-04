# Deliberate v2 deviations / decisions needing owner confirmation
1. Import accepts .xlsx only (legacy also .xls) — excelize cannot read BIFF; alternative: add LibreOffice converter container. (spec/12 §5)
2. Statement upload size 15MB (code) vs 10MB PRD — kept code value.
3. Auto-PO: Site Service payments now recorded in NitiFlow screen (spec/24).
4. Emails → in-app notifications/inbox; SMTP optional off.
5. Font Sarabun instead of SMART_DB_Heavent.
6. Doc numbers gap-free local allocation (legacy could leave gaps).
7. Unmapped legacy roles imported as custom roles (spec/04).
8. Prefixes for many doc profiles must be exported from legacy DB (spec/07).
9. Role-permission matrix migrated from legacy DB (spec/04 §3.3).
10. Invoice CN/DN: settled note on OVERDUE invoice sets status 3 (PARTIAL) not 4 in legacy code — suspicious; kept, owner must confirm. (spec/20 §4)
11. English legacy errors (petty cash create) shown in Thai in v2 with stable codes; banker's rounding kept for PO developer/juristic split (exception to half-away rule). (spec/27, spec/24)
