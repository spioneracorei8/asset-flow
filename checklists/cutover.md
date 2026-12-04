# Cut-over plan (summary — details in P15 output)
1. T−30 d: rehearsal 1 (full migration on a copy), reconciliation report reviewed by Accounting.
2. T−14 d: rehearsal 2 + parallel-run month-end start; UAT sign-off of all modules.
3. T−7 d: rehearsal 3 timed; freeze plan approved; users trained (Thai quick guides with screenshots, large font).
4. T−1 d: announce freeze; legacy read-only from 18:00.
5. T: final export → migrate → messaging bootstrap (topics/ACLs, `REF_DATA_REPUBLISH`, ref counts = source counts, no open dead letters, consumer lag 0) → reconcile (100 %) → smoke tests (login per role, create/cancel invoice, receipt, PO approve, PV confirm, JV, report-6 per sample project) → go/no-go.
6. T+1…T+30: hyper-care; daily reconciliation of new postings; legacy kept read-only for reference 12 months.
Rollback: if go/no-go fails, re-open legacy (it was read-only, so no data loss) and reschedule.
