# P03 — `identity` service (users, roles, permissions, scopes, preferences, Keycloak sync)

**Goal:** authorization for the whole system exactly as legacy (active role, menus, permission keys, project scope, hierarchy) with Keycloak-managed users.
**Depends on:** P02.
**Read first:** `prompts/_COMMON.md`, `spec/03`, `spec/04`, `spec/05 §3` (preferences), `spec/14 §1` (`PERMISSION/LIMIT_ROLE`), `spec/db/10_identity.sql`, `spec/db/11_identity_seed.sql`, `spec/proto/assetflow/identity/v1/{authz,events}.proto`, `spec/15 §5.4–§6` (identity topics).
**Legacy sources:** `api/shared-apis/authorization-service/**` (`rolecodes/reviewed.go`, `domain/role_hierarchy.go`, `auth_impl.go`, `user_impl.go`, `account_management_impl.go`, user-zone import), PRDs `scaffold/docs/01-modules/permission/**`, `mas_role.xlsx`.

## Scope
identity service + its RPCs. **Out of scope:** identity screens (P04), other services' permission checks (each module step).

## Deliverables
1. Migrations from the baseline + seed (roles, hierarchy, 62 menus, 268 keys). Per-tab keys for project/unit/customer added from the legacy key list (`spec/04 §3.1`).
2. `AuthzService` (`Check`, `GetSession`, `SwitchActiveRole`) per `spec/04 §5` incl. Auditor read-only rule and main-responsible flag; cache invalidation via the broadcast message `AuthzChanged` on `identity.authz-change.v1` (outbox, `spec/15 §6`); `UserSnapshot` on the compacted topic `identity.user.v1` for every user change; jobs `REF_DATA_RECONCILE` / `REF_DATA_REPUBLISH` for users.
3. `UserService` (list/search, create → Keycloak user with required actions and one-time temporary password, update, activate/deactivate with session kill, self-deactivate forbidden, roles + scopes + primary, signature upload via `USER_SIGNATURE`, subordinates, access scope, export), `RoleService` (CRUD, code rule `^[A-Za-z0-9_-]{1,50}$`, duplicate message `มีข้อมูล ap_role_code นี้แล้วในระบบ`, matrix editor, `role_permission_log`), `AccountManagementService` (list, import types `project_access`/`primary_responsible` ≤ 50,000 rows, 1,000 errors, all-or-nothing, export headers of `spec/04 §6.3`, template download), `UserZoneService` (import/export `spec/04 §6.4`), `PreferenceService`, `ParameterService` for identity parameters, `JobService` (cache warm-up).
4. Keycloak integration via `svc-identity-admin`: user CRUD, required actions, enable/disable, logout sessions, `mfa_required` grant/revoke rules of `spec/03 §2.2`.
5. CLI `identity migrate-permissions <csv>` (`spec/04 §3.3`), failing on any unmapped row; mapping of legacy role codes per `spec/04 §1`.
6. Main-responsible sync: `master.ProjectService/SetMainResponsible` (synchronous call allowed by `spec/09 §4`; it is validated before the identity change commits).

## Sessions
- A: schema + AuthzService + tests. B: User/Role/Preference + Keycloak sync. C: AccountManagement + UserZone imports/exports + permission migration CLI.

## Constraints
Standard. Permissions never in tokens (`spec/01 §5`).

## Acceptance
1. `spec/04 §7` items 1–7.
2. `spec/03 §8` items 2 (MFA forced for AdminAF), 3 (deactivated user loses access), 5 (role change effective ≤ 30 s) against the compose Keycloak.
3. Importing a 50,001-row access file → rejected; 1 bad row in 1,000 → nothing imported, error file lists it.

## Definition of Done / Handoff
Standard.
