# P00 — Repository bootstrap, toolchain, CI

**Goal:** an empty-but-working monorepo `nitiflow-v2/` with pinned versions, code generation, linting and CI, so every later step only adds features.
**Depends on:** nothing. Owner decisions of `checklists/conflicts-and-decisions.md` §C recorded in `docs/DECISIONS.md` (copy the defaults if the owner has not answered yet and mark them "default, pending owner").
**Read first:** `00-MASTER-PROMPT.md`, `prompts/_COMMON.md`, `spec/00-overview-glossary.md`, `spec/01-architecture.md` (§2, §11, §12), `spec/02-engineering-conventions.md` (§1 clean architecture, §4 `id` keys), `spec/09-grpc-contracts.md`, `spec/15-messaging-kafka.md` (§2, §3.3, §8), `checklists/validation-log.md`, `checklists/qa-gates.md`.

## Scope
Repo skeleton, tool pinning, proto generation, lint/test/CI, documentation scaffolding. **Out of scope:** any service logic, infrastructure containers (P01).

## Deliverables
- Layout of `spec/01 §11` with service modules `services/{identity,master,receivable,payable,ledger,platform,report}`, each already in the clean-architecture tree of `spec/02 §1.1` (`internal/{entity,usecase/port,usecase/porttest,adapter/{grpc,consumer,job,repository/postgres,gateway,publisher},infrastructure}` with `doc.go` files stating each ring's rule) and `cmd/<svc>/main.go` that starts a gRPC health server.
- `pkg/testkit/archtest` + `services/<svc>/internal/arch_test.go` encoding the dependency table of `spec/02 §1.2`; prove it works with a deliberately forbidden import in a test fixture (the test must fail on it).
- `docs/VERSIONS.md` (component, exact version, date checked, source URL) — baseline in `spec/01 §2`; check the latest stable patch **today** (Go, Next.js, React, Node LTS, PostgreSQL 18.x, Keycloak 26.x, **Apache Kafka 4.4.x image `apache/kafka`**, **franz-go**, MinIO release or maintained build, buf, connect-go v2, protobuf-go, @bufbuild/protobuf, @connectrpc/connect, Tailwind, Playwright, testcontainers-go incl. its Kafka module).
- `go.work`, `golangci-lint` config (`spec/02 §1`), `buf.yaml` + `buf.gen.yaml` with **pinned** remote plugin versions; `proto/` copied from `nitiflow-system/spec/proto/`.
- `web/` created with the pinned Next.js (App Router, TypeScript strict, ESLint, Tailwind 4, Vitest, Playwright). Read `web/node_modules/next/dist/docs/` and note API changes in `docs/NEXTJS_NOTES.md`.
- `Makefile`: `gen`, `lint`, `test`, `test-integration`, `e2e`, `up`, `down`, `migrate`, `verify-infra`.
- CI pipeline: buf lint/format/breaking (APIs **and** `events.proto`), go build/vet/test -race (incl. archtest), golangci-lint, govulncheck, web lint/typecheck/test, Trivy fs, gitleaks; fails on any error.
- `deploy/kafka/topics.yaml` seeded with every topic of `spec/15 §6` (partitions, cleanup policy, retention, producers, consumers) and `docs/TOPICS.md` (copy of `spec/15 §6`); the provisioning tool itself is built in P02.
- `docs/`: `CHANGELOG.md`, `DEVIATIONS.md`, `OPEN_QUESTIONS.md`, `DECISIONS.md`, `TRACEABILITY.md` (seeded from `checklists/traceability.md`), `HANDOFF.md`, `ADR/0001-architecture.md` (summary of `spec/01 §12`).

## Sessions
- A: skeleton, Go workspace, lint, buf generate, health servers. B: web app, CI, docs.

## Constraints
Standard (`_COMMON.md`). Generated code location (committed vs CI-generated) decided and written in ADR-0002.

## Acceptance
1. `make gen lint test` passes on a clean clone; CI green; archtest fails on the forbidden-import fixture and passes on the real tree.
2. `buf lint`, `buf format -d` (empty), `buf breaking` against the initial commit pass; generated Go compiles with the pinned Go.
3. `docs/VERSIONS.md` lists every component with a source URL and date.
4. `grpcurl -plaintext localhost:<port> grpc.health.v1.Health/Check` returns SERVING for each service in dev mode.

## Definition of Done / Handoff
Standard.
