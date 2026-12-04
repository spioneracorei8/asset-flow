# P01 — Local/UAT infrastructure stack

**Goal:** `make up` starts everything needed for development and e2e tests, secured like production where practical; the validated artefacts of this package are re-verified automatically.
**Depends on:** P00.
**Read first:** `prompts/_COMMON.md`, `spec/01` (§3, §6, §7, §10), `spec/03` (§1–§2, §4, §5, §8 item 1), `spec/06` (§1), `spec/10 §1`, `spec/15` (§3, §9, §10), `spec/keycloak/realm-assetflow.json`, `spec/db/*.sql`, `checklists/validation-log.md`, `_research/audit/validate_ddl.sh`.

## Scope
Compose stack, DB bootstrap, Kafka (KRaft) + topic/ACL provisioning, MinIO buckets, Keycloak realm + test users, TLS (incl. internal CA for gRPC and Kafka mTLS), reverse proxy, verification script. **Out of scope:** Kubernetes (P16), service code.

## Deliverables
1. `deploy/compose/compose.yaml`: PostgreSQL 18 (primary + streaming replica for reports), Keycloak 26.8 (own DB, `--import-realm` from `deploy/keycloak/realm-assetflow.json` = copy of the spec file with dev hostnames/redirect URIs only), MinIO (**own image built from the pinned upstream release source** in `deploy/minio/Dockerfile`, or a maintained build — record the choice in ADR-0003; upstream no longer publishes images), Valkey, ClamAV (clamd), **Apache Kafka 4.4.x** (`apache/kafka`, KRaft combined node with the dev settings of `spec/15 §3.2`; a second compose profile `secure` runs the mTLS + ACL settings of `spec/15 §9.2`), OpenTelemetry collector, Mailpit (dev only; services keep SMTP disabled by default).
2. DB bootstrap job running `spec/db/00_roles_schemas.sql` and `01_common.sql`; per-service goose migrations whose first files are the baseline `10_…60_` files split unchanged (+ `11_identity_seed.sql` as identity seed migration).
3. MinIO init: buckets `af-docs` (versioning + object lock), `af-work` (lifecycle 7 days), `af-public-assets`; SSE on; a service user only for `platform`; bucket policy denying non-TLS.
3b. Kafka provisioning job (P02 builds `cmd/kafka-provision`; until then a script with `kafka-topics.sh`/`kafka-acls.sh`) creating every topic of `deploy/kafka/topics.yaml`; internal dev CA (step-ca or OpenSSL) issuing service certificates with subject `/OU=assetflow/CN=<svc>` (`spec/15 §9.2`) for the `secure` profile.
4. Keycloak dev test users, one per canonical role (`spec/04 §1`, emp codes `T0001…`), created through the Admin API with temporary passwords printed once; one test user with `mfa_required`.
5. Local TLS (mkcert) for `app.assetflow.local`, `sso.assetflow.local`, `files.assetflow.local`; reverse proxy (Caddy or Traefik) in front of web, Keycloak and MinIO presigned paths.
6. `make verify-infra`: re-runs every check of `checklists/validation-log.md` (realm import, token claims, password policy, lockout, DDL load + `id`-primary-key catalogue check + constraint checks from `_research/audit/validate_ddl.sh`, 50 concurrent numbers, Kafka dev topics + keyed round trip + undeclared topic rejected, `secure` profile: authorised produce OK, unauthorised produce `TOPIC_AUTHORIZATION_FAILED`, no-certificate client rejected) and fails on any difference.
7. `docs/RUNBOOK.md`: start/stop, reset data, logs, rotate secrets, restore a backup in dev.

## Sessions
- A: Postgres + bootstrap + migrations + verify (DB part). B: Keycloak + MinIO + TLS + proxy + verify (rest).

## Constraints
Standard. Secrets via `.env` files excluded from git (`.env.example` committed with placeholders only).

## Acceptance
1. `make up` → all containers healthy in < 3 min; 7 service schemas + 6 `rpt_*` schemas exist; every topic of `spec/15 §6` exists with its configured partitions and cleanup policy.
2. `make verify-infra` passes (all validation-log checks reproduced).
3. Keycloak realm `assetflow` reachable only over HTTPS; 5 wrong passwords lock the test user (`spec/03 §8` item 1).
4. MinIO refuses plain-HTTP uploads; `af-work` lifecycle rule visible with `mc ilm ls`.

## Definition of Done / Handoff
Standard.
