# Legacy baseline — which legacy commit this package describes

The legacy system is still being changed while Asset Flow is built. "Legacy code wins" (master rule 2) therefore needs a fixed point: this package was verified against the commits below (decision D-11). The working trees on disk may be on personal branches that are behind; the reference is always the integration branch `origin/develop` (`origin/main` where a repo has no develop branch).

## 1. Baseline (verified 2026-12-06, local refs, no fetch)

| Repo (under `develop/`) | Reference | Commit | Commit date | Note |
|---|---|---|---|---|
| `api/apis/accounts-payable-service` | origin/develop | `54c19a063e02` | 2026-12-04 | incl. `1fd856a` VAT tolerance, `c8cea21` active auto-PO vendor, `1d069ef`, `2e07ab0`, `d6937a5`, `5860e59`, `eb934c8` |
| `api/apis/gl-service` | origin/develop | `d9f3f4d9297a` | 2026-12-04 | incl. `be6435c` cheque items, `833fdbb` cross bank |
| `api/apis/import-service` | origin/develop | `537a78e49135` | 2026-11-20 | |
| `api/apis/invoice-service` | origin/develop | `e394ff57184a` | 2026-12-01 | incl. `035d0d5` owners as of invoice date, `a33ba4d` auto-PO invoice date |
| `api/apis/master-service` | origin/develop | `2ab1ba0d78be` | 2026-12-04 | incl. brand/developer, `026ffc6`, `080079c`, `b87c89a`, `63ff3e4`, `552b3db`, `1258e99`, `ffb1ddf` |
| `api/apis/receipt-service` | origin/develop | `b4924140e635` | 2026-11-27 | |
| `api/init-service` | origin/develop | `b213b9e67ea6` | 2026-04-24 | demo service, not ported |
| `api/payment-service` | origin/develop | `4fc1b92eaa71` | 2026-04-03 | BEAM payment links — **cut** (`spec/01 §1`) |
| `api/shared-apis/authorization-service` | origin/develop | `cffce986d525` | 2026-11-30 | incl. `9e799bc` canonical role codes |
| `api/shared-apis/file-service` | origin/develop | `674c0f5b1699` | 2026-11-21 | |
| `api/shared-apis/notification-service` | origin/develop | `f2b7d9643368` | 2026-11-23 | |
| `api/shared-apis/report-accounting-service` | origin/develop | `65c106ac7c65` | 2026-12-04 | incl. ledger all-projects Excel, open-item fixes |
| `api/shared-apis/report-service` | origin/develop | `35cf2c260ead` | 2026-11-23 | |
| `api/shared-apis/scheduler-service` | origin/develop | `887420037a57` | 2026-11-30 | incl. `a218818`/`faa0526` contract PO batch 100 + files |
| `web/backoffice` | origin/develop | `d79b997380c9` | 2026-12-04 | incl. brand/developer screens, `631e3618`, `23a11e15`, `07937781`, `e1ff2383`, `7ad8b1fa` |
| `scaffold` | origin/main | `3bdbd85a08e1` | 2026-09-11 | PRDs (code wins) |
| `api/NITI-FLOW` | (no git) | — | — | Bruno API collections only — reference for request examples, not a source of rules |

`develop/database/` (legacy dumps) is not part of the baseline and is read only with the human's permission (master rule 3).

## 2. Drift check (before each module step and before go-live)
1. The human (not the AI) refreshes the legacy refs: `git -C <repo> fetch origin` for each repo above — the AI does not fetch the company's repositories on its own.
2. Run `bash _research/audit/legacy_drift.sh` from `asset-flow-system/`. It lists, per repo, the non-merge commits on the reference branch after the baseline commit, with the files they touch (tests and docs listed separately). Exit code 0 = no drift.
3. For every listed commit that touches the step's module: read the diff; if it changes a business rule, status, formula, permission, message, report or screen, update the module spec **through the owner of this package** (implementers never edit `asset-flow-system/`, master rule 12) — until then record it in `docs/OPEN_QUESTIONS.md` with the commit hash and continue with other items.
4. After the specs are updated, move the baseline row to the new commit (same table) and add an entry to `checklists/validation-log.md`.
5. Go-live gate (`checklists/go-live.md`): the drift check shows no unreviewed commit.

## 3. Known legacy disagreements at this baseline
- Customer-specific water invoice lines: web `07937781` allows them, invoice-service `e394ff5` still routes every water income type to the meter import → v2 follows the server until the drift check shows the server change (`spec/20 §2`, D-15).
- COA request approve/reject: master `552b3db` removed the server check, web still checks the side's key → v2 checks server-side (`spec/11 §2.6`, D-13).
