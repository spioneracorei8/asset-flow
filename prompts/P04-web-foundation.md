# P04 — Web foundation (Next.js BFF, login, layout, design system, themes, identity screens)

**Goal:** the shell every module plugs into: secure login, session, role switcher, theme/font preferences, design system and page patterns, identity screens.
**Depends on:** P03.
**Read first:** `prompts/_COMMON.md`, `spec/05` (all), `spec/03 §3`, `spec/04 §1.2, §3, §6`, `spec/06 §3–4` (upload/download, SSE fed by `platform.notification-push.v1`), `web/node_modules/next/dist/docs/` (installed version!), `docs/NEXTJS_NOTES.md`.
**Legacy sources (look, do not copy styling):** `web/backoffice/src/app/{layout.tsx,select-role,auto-signin,landing,management}/**`, `src/components/layout/**`, `src/constants/permissionKey.ts`.

## Scope
`web/` foundation + identity screens. **Out of scope:** module screens (each module step).

## Deliverables
1. OIDC Authorization Code + PKCE with `client-jwt` (JWKS at `/api/auth/jwks`), server-side session in Valkey (`__Host-nf_session`), back-channel logout, idle (30 min) / absolute (10 h) timeouts with the 2-minute warning dialog, step-up helper (`max_age=300`, `acr`).
2. `proxy.ts` (request proxy of the installed Next.js): auth gating, CSP nonce, security headers, rate limits (Valkey token bucket), CSRF double-submit for mutating route handlers.
3. Server-side connect clients with the user token; error mapper showing `message_th`; upload helper (presigned PUT through `/files/...`), download redirect.
4. Design system (`spec/05`): OKLCH theme derivation + contrast guard, 6 presets + custom colour, light/dark/high-contrast modes, 3 font scales, all components of §6, page patterns P-LIST, P-DETAIL, P-FORM, P-WIZARD, P-IMPORT, P-APPROVAL, P-PREVIEW-GL, P-PRINT as reusable templates; Buddhist-era DateInput with selectable ranges; Storybook (or Ladle) with axe.
5. App shell: top bar (project selector, role switcher, bell with SSE `/api/events`), sidebar from `GetSession.menus`, breadcrumbs, profile + display preferences with live preview, Thai 403/404/500 pages, idle warning.
6. Identity screens: user management, role management (matrix editor grouped by sidebar group), accounting management (P-IMPORT), user zone (P-IMPORT), organisation default theme (AdminNF).

## Sessions
- A: auth/session/proxy/security headers. B: design system + themes + patterns (Storybook). C: shell + identity screens + e2e.

## Constraints
Standard. No access token in browser storage or JS (verify in e2e). No business calculations in the browser.

## Acceptance
1. Playwright: login as each test role → only allowed menus; switching role changes menus without re-login; theme preset, mode and font size persist across logout/login; deactivated user is logged out within 60 s.
2. axe: 0 serious/critical on shell, identity pages and every Storybook pattern; keyboard-only walkthrough recorded.
3. `spec/05 §8` checklist items automated where possible; CSP/HSTS headers present; no token in `localStorage`/`sessionStorage`/cookies readable by JS.
4. Custom colour `#FFFF00` → contrast guard adjusts and shows `สีนี้อ่านยาก ระบบปรับให้เข้มขึ้นอัตโนมัติ`.

## Definition of Done / Handoff
Standard.
