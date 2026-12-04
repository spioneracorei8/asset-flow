# 03 — Security baseline and Keycloak

> **สรุป (TH):** เลิกใช้ AP SSO เปลี่ยนเป็น Keycloak ของเราเอง ตั้งค่าแบบเข้มงวด (รหัสผ่านแข็งแรง, ล็อกเมื่อเดาผิด,
> MFA บังคับสำหรับสิทธิ์สูง, token อายุสั้น, token ไม่ออกไปถึง browser) และวางมาตรฐานความปลอดภัยทั้งระบบตาม OWASP ASVS ระดับ 2

Target: **OWASP ASVS 5.0 Level 2** for the whole system, Level 3 controls for authentication, session management and posting/approval actions.
Realm export to start from: `spec/keycloak/realm-assetflow.json` (validated by importing into Keycloak 26.8; see `checklists/validation-log.md`).

---

## 1. Keycloak deployment
| Item | Setting |
|---|---|
| Version | 26.8.x latest patch, own image built `FROM quay.io/keycloak/keycloak:<pinned>` with `kc.sh build` (optimized) |
| Database | dedicated PostgreSQL database `keycloak`, own role, TLS |
| Mode | `start --optimized`, `--hostname=https://sso.<domain>`, `--hostname-strict=true`, `--http-enabled=false`, `--proxy-headers=xforwarded` behind the reverse proxy |
| Admin console | `--hostname-admin=https://sso-admin.<internal-domain>` reachable **only** from the admin VPN/subnet; master realm used only by 2 break-glass admins with WebAuthn |
| Features | disable unused: `--features-disabled=impersonation,kerberos,device-flow,ciba,docker,token-exchange` (enable only what P02 needs) |
| Observability | `--metrics-enabled=true`, `--health-enabled=true` on management port 9000 (internal only); event logging on |
| Clustering | 2 replicas, Infinispan embedded (default), sticky sessions not required |

## 2. Realm `assetflow`
| Setting | Value | Why |
|---|---|---|
| Login with | username = employee code (`emp_code`), email optional | legacy users log in with employee code |
| User registration | **off** | users are created only by `identity` |
| Forgot password | on only if SMTP enabled; else admin reset | no external mail by default |
| Remember me | off | shared office PCs |
| Edit username | off | `emp_code` is a key |
| SSL required | `all` | |
| Password policy | `length(12) and upperCase(1) and lowerCase(1) and digits(1) and notUsername and notEmail and passwordHistory(12) and maxLength(128) and hashIterations(210000)` + `passwordBlacklist(assetflow-blacklist.txt)` (top 100 k common passwords) | NIST 800-63B aligned; long but no frequent forced change |
| Password expiry | none for normal users; 180 days for AdminAF and break-glass | |
| Brute force detection | on; `permanentLockout=false`, `maxLoginFailures=5`, `waitIncrementSeconds=60`, `maxFailureWaitSeconds=900`, `failureResetTimeSeconds=900`, `quickLoginCheckMilliSeconds=1000`, `minimumQuickLoginWaitSeconds=60` | |
| OTP policy | TOTP, SHA256, 6 digits, 30 s, look-around 1 | works with common authenticator apps |
| WebAuthn | passwordless policy enabled (passkeys) — **recommended for elderly users**: one tap/fingerprint, no code typing | |
| Required actions | `UPDATE_PASSWORD` for new users; `CONFIGURE_TOTP` or `webauthn-register` for MFA users | |
| Login theme | custom `assetflow` theme: Thai text, 20 px base font, 48 px buttons, high contrast, show/hide password toggle, caps-lock warning | elderly-friendly |
| Internationalisation | default locale `th`, supported `th`, `en` | |
| Events | save login + admin events 90 days; ship to log pipeline | audit |

### 2.1 Token and session lifetimes
| Setting | Value |
|---|---|
| Access token lifespan | 5 min |
| Client session idle / SSO session idle | 30 min |
| SSO session max | 10 h (one working day) |
| Refresh token | rotation on (`revokeRefreshToken=true`, `refreshTokenMaxReuse=0`) |
| Offline access | disabled (no offline_access scope) |
| Signature | ES256 (realm key provider `ecdsa-generated`, P-256); RS256 key kept only for compatibility, then removed |
| Key rotation | add new key every 90 days, keep previous active for verify 7 days |

### 2.2 MFA rule
Browser flow = copy of built-in `browser` with **Conditional OTP/WebAuthn**: required when the user has realm role `mfa_required`. `identity` grants/removes `mfa_required` automatically: any user holding AdminAF, FinAccDirector, AccountingManager, FinanceManager, Director, Auditor, or any permission key `approval*`, `post_gl`, `reverse`, `cancel` on financial menus MUST have MFA. Others may opt in from their profile page.

### 2.3 Clients
| Client | Type | Flow | Notes |
|---|---|---|---|
| `assetflow-web` | confidential | Authorization Code + **PKCE S256** required | redirect URIs exact (`https://app.<domain>/api/auth/callback`), post-logout exact, web origins `+`; front-channel logout off, **back-channel logout URL** `https://app.<domain>/api/auth/backchannel-logout` with session required; client authenticator `client-jwt` (private key JWT) |
| `svc-<name>` (one per service) | confidential, service account only | client credentials | used by jobs and Kafka consumers when they call other services' RPCs; audience `assetflow-api`; no user roles |
| `svc-identity-admin` | confidential, service account | client credentials | realm-management roles **only** `manage-users`, `view-users`, `query-users` — used by `identity` to create/disable users, set required actions, logout sessions, grant `mfa_required` |

All clients: `fullScopeAllowed=false`, audience mapper adding `assetflow-api`, protocol mapper for `emp_code` (user attribute) into access token, consent off, implicit/password grants off.

### 2.4 User lifecycle (owned by `identity`)
1. AdminAF creates user in Asset Flow (emp code, names, email optional, roles, scopes) → `identity` creates the Keycloak user (enabled, `UPDATE_PASSWORD` + MFA action when required) and shows a one-time temporary password to the admin.
2. Deactivate in Asset Flow → Keycloak `enabled=false` + `POST /users/{id}/logout` (kills sessions) + BFF sessions revoked by back-channel logout. Self-deactivation is forbidden (legacy rule).
3. Role or scope change → `identity` bumps `authz_version` for the user; cached decisions (30 s) are dropped in every replica of every service via the broadcast Kafka event `AuthzChanged` (topic `identity.authz-change.v1`, `spec/15 §6`); privileged role added → `mfa_required` granted.
4. Keycloak user id (`sub`) is stored in `identity.user.keycloak_id`; `emp_code` unique.

## 3. BFF session security (`web`)
- Auth via `openid-client` (or Auth.js v5 if P00 confirms it supports PKCE + back-channel logout with the pinned Next.js); tokens never sent to the browser.
- Cookie `__Host-af_session`: `HttpOnly; Secure; SameSite=Lax; Path=/`, value = random 256-bit session id; session store Valkey with AES-GCM encrypted token blob; idle 30 min, absolute 10 h.
- CSRF: Server Actions rely on Next.js origin checks **plus** custom header `x-af-csrf` double-submit for route handlers that mutate.
- Security headers: CSP with per-request nonce (`default-src 'self'; script-src 'self' 'nonce-…' 'strict-dynamic'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'`), HSTS 2 years preload, `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`, `Permissions-Policy` minimal, COOP `same-origin`.
- Rate limits (per IP + per user, Valkey token bucket): login 10/min, mutations 60/min, exports 10/min, uploads 20/min.
- Re-authentication (step-up, `max_age=300` + `acr` check) before: approving payments/PV, posting GL, reversing JV, period open/close, role/permission changes, user deactivation.

## 4. Service-to-service
- mTLS (internal CA, SPIFFE-style SAN `spiffe://assetflow/<svc>`); allow-list of caller identities per RPC in each service (e.g. only `receivable`, `payable`, `ledger` may call `PostingService/*`).
- JWT validation on every RPC: issuer, audience `assetflow-api`, `exp`/`nbf` with 30 s skew, ES256 key from cached JWKS (refresh on unknown `kid`).
- System jobs act as user `system` (emp_code `system`) for audit columns — same as legacy.
- Kafka (`spec/15 §9`): mTLS on every listener (client, inter-broker, controller) with certificates from the same internal CA (`CN=<svc>,OU=assetflow` → principal `User:<svc>`), TLS 1.3, StandardAuthorizer with deny-by-default ACLs generated from the topic catalogue (a service can write only the topics it produces and read only the topics it consumes), `auto.create.topics.enable=false`, no listener reachable outside the cluster network, broker volumes encrypted. Messages never carry national ID, phone, e-mail or full bank account numbers; a consumer acting on a message uses the actor id from the envelope for audit columns.

## 5. Data protection
| Data | Control |
|---|---|
| National ID / passport, tax ID of individuals, phone, personal email, bank account numbers of individuals | application-level AES-256-GCM envelope encryption (`pkg/crypto`, data key per service, KEK in Vault/KMS); blind index (HMAC-SHA256) column for exact search; masked in UI by default (`x-xxxx-xxxxx-12-3`) with "show" permission + audit |
| Transport | TLS 1.3 everywhere (DB, MinIO, Keycloak, gRPC, Kafka) |
| At rest | encrypted volumes (PostgreSQL, Kafka brokers); MinIO SSE; backups encrypted (pgBackRest `repo-cipher-type=aes-256-cbc`) |
| Secrets | never in images or repos; Kubernetes Secrets sourced from Vault (or SOPS for small installs); **rotate** on schedule |
| PDPA | purpose and retention table in `spec/06 §6`; data subject export/erase procedures in runbook; access logging for personal data views |
| Logs | no tokens, passwords, OTP, full ID numbers, bank account numbers |

## 6. Application security controls (checklist enforced in reviews)
- Authorization deny-by-default in every RPC; project scope enforced in SQL (`project_id = ANY($scope)`), never only in UI.
- Object-level checks: every `Get/Update/Delete` by id re-checks project scope.
- SQL only through sqlc/pgx parameters; sort/filter whitelists.
- File handling per `spec/06 §2` (no SVG/HTML upload, magic-byte check, AV scan, no inline rendering of user files except images/PDF with `Content-Disposition: attachment` unless previewed in sandboxed viewer).
- Excel imports: parse with `excelize` streaming reader, reject macros (`.xlsm`), cap rows/columns/cell length, formula injection protection on **exports** (prefix `'` when a cell starts with `= + - @`).
- Dependency policy: Renovate weekly; CI fails on high/critical CVEs (`govulncheck`, `npm audit --omit=dev`, Trivy).
- Container hardening: non-root UID, read-only root FS, drop all capabilities, seccomp `RuntimeDefault`, no shell in prod images.
- Network: default-deny NetworkPolicies; only `web` and Keycloak exposed via ingress; admin endpoints internal; Kafka reachable only from Asset Flow service pods and the provisioning job.
- Audit: login events (Keycloak), every mutation (service `audit_log`), every export/download (platform `file_access_log`), every permission change (`identity`). Audit viewer for Auditor role (read-only).

## 7. Known legacy security findings to NOT repeat
1. Legacy `web/backoffice/src/proxy.ts` contains a hard-coded NextAuth secret in source code — v2 secrets only from the secret store; CI runs `gitleaks`. (Value intentionally not reproduced here; rotate it in legacy now.)
2. Legacy services trusted an `X-Api-Key` header shared across services — v2 uses mTLS + service JWT.
3. Legacy CORS fallbacks to localhost origins — v2 has no browser-facing CORS on services at all.

## 8. Security acceptance tests
1. Brute force: 5 wrong passwords → login blocked ≥ 60 s; event recorded.
2. User with AdminAF and no MFA configured is forced to configure OTP/WebAuthn at next login.
3. Deactivated user: active session is terminated within 60 s; API calls with old token fail after ≤ 5 min (token lifespan) and immediately at BFF.
4. Access token copied from server memory cannot be used against services from outside the cluster (mTLS).
5. Changing a role removes a permission within 30 s.
6. Uploading an EICAR test file is rejected; uploading a `.pdf` that is really HTML is rejected.
7. CSV export of a customer named `=HYPERLINK(...)` is neutralised.
8. ZAP baseline scan: no high/medium findings.
