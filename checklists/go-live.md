# Go-live checklist
- [ ] All QA gates G1–G10 green for every phase-1 module.
- [ ] `security.md` complete.
- [ ] Migration rehearsal 3 reconciliation 100 %; parallel-run differences 0.00 or signed off.
- [ ] Jobs scheduled per `spec/08` and verified in UAT for one full month cycle (day 2, 3, 3–7, 25–31 schedules).
- [ ] Monitoring/alerts active (incl. outbox age, consumer lag, dead letters, Kafka partitions/quorum); on-call roster; runbooks incl. Kafka rolling upgrade and total-loss recovery (`spec/15 §10`).
- [ ] Kafka production cluster sized and tested: relay load test ≥ 2,000 records/s per service, broker-stop chaos test passed, month-end fan-out within the legacy job window.
- [ ] Usability test (users 55+) passed; feedback fixed.
- [ ] Owner decisions in `conflicts-and-decisions.md` §C recorded.
- [ ] Business owner sign-off.
