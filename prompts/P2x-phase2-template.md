# P2x — Phase 2 module prompt template (copy once per module of `spec/40`)

**Goal:** build `<P2-n module>` from `spec/40` after phase 1 is live.
**Depends on:** phase 1 go-live.
**Read first:** `prompts/_COMMON.md`, `spec/40 §<P2-n>`, `spec/01`, `spec/02`, `spec/03`, `spec/04 §3`, `spec/05`, `spec/06`, `spec/09`, `spec/14`, `spec/15`, `spec/28` (if posting), related phase-1 specs.

## Scope
Only the named module. Integration with phase-1 services through gRPC (reads/validations) and Kafka (outbox → topics added to the catalogue, `spec/15 §6`) only; clean-architecture layout and `id` primary keys (`spec/02`).

## Deliverables
1. Full module spec `docs/specs/<module>.md` with the structure of `spec/20` (enumerations, rules with exact Thai messages, screens, permissions, jobs, notifications, acceptance tests) — **approved by the business owner before coding**.
2. DDL migration, protos (`spec/09` rules), service, jobs, notifications (new template codes added to `spec/06 §4.1` equivalent in `docs/`), screens, menus/permission keys registered in identity, parameters/lookups registered (`spec/14` rules).

## Sessions
- A: spec + approval. B–D: implementation slices. E: e2e + UAT.

## Constraints
Standard; no external connections (e-Tax files are generated for manual submission only).

## Acceptance
Module acceptance tests + Definition of Done (`spec/02 §11`).

Suggested order: P21 debt & legal → P22 QR + statement matching → P23 bank reconciliation → P24 fixed assets → P25 budget & cash forecast → P26 management dashboards → P27 procurement → P28 resident portal → P29 approval workflows → P30 year-end close → P31 e-Tax files.
