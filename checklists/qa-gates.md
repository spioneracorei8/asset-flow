# QA gates (every prompt must pass its gate before the next starts)

| Gate | Check | Tool / evidence |
|---|---|---|
| G1 Build | go build/vet, tsc, buf build/lint/format/breaking (APIs and `events.proto`), architecture test (`spec/02 §1.4`) | CI log |
| G2 Static | golangci-lint, eslint, gitleaks, govulncheck, npm audit, Trivy fs | CI log, 0 high/critical |
| G3 Unit | all entity rules + golden vectors; use cases with port fakes; Kafka handlers with `kfake` | `go test -race`, Vitest; coverage ≥ 85 % in `internal/entity` and `internal/usecase` |
| G4 Integration | repositories with PostgreSQL 18 testcontainers; outbox → Kafka → consumer round trips with `apache/kafka:4.4.x` testcontainers (exactly-once effect, per-key order, dead letter); posting protocol contract tests; authz deny tests | CI log |
| G5 E2E | acceptance tests of the touched specs in Playwright against compose | report HTML |
| G6 Accessibility | axe 0 serious/critical; keyboard walkthrough recorded | Playwright + video |
| G7 Performance | k6 targets `spec/01 §6.2` for touched endpoints | k6 summary |
| G8 Security | ZAP baseline 0 high/medium; authz matrix tests | ZAP report |
| G9 Docs | CHANGELOG, TRACEABILITY, DEVIATIONS, OPEN_QUESTIONS updated | PR diff |
| G10 Business sign-off | key users test the module with real-like data (UAT script per spec acceptance list) | signed UAT sheet |
