# P16 — Hardening, performance, security, deployment, go-live

**Goal:** production-grade deployment and evidence that every gate is met.
**Depends on:** P15 rehearsal 2 at least.
**Read first:** `prompts/_COMMON.md`, `spec/15` (§3, §9–§12), `spec/01 §6.2, §10`, `spec/03` (all, §8 items 4 and 8), `checklists/security.md`, `checklists/qa-gates.md`, `checklists/go-live.md`, `checklists/cutover.md`.

## Scope
Kubernetes manifests, mTLS, network policies, secrets, observability, load and security testing, backup/restore, usability test, go-live.

## Deliverables
1. Kustomize manifests: NetworkPolicies default-deny, PodSecurity restricted, HPA, PDB, mTLS (cert-manager internal CA, SPIFFE-style identities, per-RPC caller allow-lists), secrets from Vault/SOPS.
2. Dashboards + alerts: posting PENDING > 0 for 5 min, outbox oldest unpublished > 60 s, consumer lag, open dead letters, Kafka under-replicated/offline partitions and controller quorum, job errors, 5xx rate, Keycloak login failures, file AV rejections (`spec/15 §10`).
2b. Production Kafka: 3 controllers + 3 brokers (or 3 combined nodes for UAT), mTLS + ACLs of `spec/15 §9`, encrypted volumes, cert rotation, rolling-upgrade and total-loss runbook (`spec/15 §10`), load test of the relays (≥ 2,000 records/s per service) and chaos test (stop one broker during a fan-out job, `spec/15 §11`).
3. k6 load tests at `spec/01 §6.2` targets with 1,100 projects / 240 k units / 260 k customers synthetic data; fixes.
4. ZAP, Trivy, govulncheck, dependency audit, external pen-test fixes.
5. pgBackRest PITR + MinIO replication restore drills; DR runbook.
6. Usability test with ≥ 5 users aged 55+ (`spec/05 §8`) → `checklists/usability-report.md`.
7. Go-live checklist sign-off and hyper-care plan.

## Sessions
- A: k8s + mTLS + secrets. B: observability + load. C: security + backup/DR. D: usability + go-live.

## Acceptance
`spec/03 §8` items 4 and 8; every item of `checklists/qa-gates.md` (G1–G10), `security.md`, `go-live.md` signed off; final legacy drift check (`checklists/legacy-baseline.md §2`) shows no unreviewed legacy commit.

## Definition of Done / Handoff
Standard.
