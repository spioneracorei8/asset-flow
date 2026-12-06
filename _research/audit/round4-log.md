# Round 4 audit log (2026-12-04 … 2026-12-06) — "is the package complete and ready to build Asset Flow?"

Method: (1) re-read every prompt, checklist and the audit scripts; (2) automated checks (cross-references, acceptance-item references, template/job/topic codes, permission keys used in specs vs seed); (3) compared every legacy repo's working tree with its integration branch (local refs only, no fetch) and read **every non-merge commit after 2026-11-28** against the specs; (4) fixed specs, DDL, seed, proto, prompts and checklists; (5) re-ran DDL, buf/Go and the reference checks.

## 1. Package issues (not caused by legacy changes)
| Finding | Fix |
|---|---|
| No record of which legacy commit the specs describe; working trees on personal branches 8–20 commits behind `origin/develop` | `checklists/legacy-baseline.md` (16 repos), `_research/audit/legacy_drift.sh`, rule in master prompt step 2, `_COMMON.md` constraint 2, P15, P16, go-live (D-11) |
| `spec/20 §5.3` named `invoice:post_gl`, missing from the seed | key added; default grant rule (D-12) |
| P03 / spec/04 / spec/10 stated old key and menu counts | 62 menus, 268 keys |
| P05 constraint spoke of `source = IMPORTED` locks; spec/11 locks by `source = CRM` (D-1) | P05 constraint rewritten |
| P08 deliverable asked for Validate-AR "delete rules" (no delete in legacy, spec/23 §3) | removed |
| P10 said 10 cheque layouts (spec/34 lists 9, TMB/TTB shared) | fixed |
| `spec/15 §12` items 6–7 and `spec/08 §3` item 2 had no responsible prompt | P02 (item 7), P07 (items 6 / 2) |
| Prompt acceptance ranges behind the spec lists | P03, P07, P09, P10, P11, P12 updated |
| Two table rows with an unescaped pipe inside code (spec/05, spec/14) | escaped |
| `master.customer` stored type/title as free text; legacy rules use `customer_type_code` and `mas_title.is_space` | DDL ids + lookup attrs; `CustomerSnapshot` ids, code, display name |
| `CHECK (is_active OR inactive_reason IS NOT NULL)` — legacy has no reason column, migrated inactive customers would fail | removed; optional reason (D-14) |

## 2. Legacy changes after 2026-11-28 ported into the specs
| Repo / commit(s) | Change | Spec |
|---|---|---|
| master + web, 2026-12-04 (brand/developer feature) | new masters `mas_brand` / `mas_developer`, screens, CRUD rules, messages, in-use delete block | 13 §2.1, 11 §1, 14 §2, 04 §3.2, DDL, seed, traceability 114–115 |
| master `080079c` | Excel project import seeds project COA from templates | 11 §2.6 |
| master `d8604c5`, `552b3db`; web `39c4aaae`, `1bdb3018` | COA request approve/reject by the side's tab keys; server check removed in legacy | 11 §2.6, §3 (D-13) |
| master `f397d60` | juristic + developer ratio ≤ 100 (already in spec/11 from round 3) | — |
| master `b87c89a` | vendor tax-ID duplicates ignore deactivated vendors; re-check on activation | 13 §1 |
| master `63ff3e4` | contract submit needs `update:project_contract`; BOC decision without permission key; export status as text | 13 §3.1, 11 §3 |
| master `1258e99` | unit typeahead `forInv` excludes status 6 | 12 §1, 20 §2 |
| master `ffb1ddf` | unit export = resident report (A–AR, two header rows) | 12 §1 |
| master `026ffc6` | open-item account picker ignores `isOpenItem` | 30 §2 |
| master `a218818`/`faa0526` + scheduler | contract PO: approved + in progress, whole posting-date group, files attached, batch 100, Bangkok decision time | 24 §8, 08 job 10 |
| invoice `035d0d5` | owners as of the invoice date (move-in/move-out window); skipped-unit warning | 20 §2 |
| invoice `a33ba4d` | auto-PO invoice/posting date = last day of the month; every 30 min | 21 §6 |
| invoice (display name) | title + is_space rule | 12 §2 |
| gl `833fdbb` + web | `is_cross_bank` pending-transfer JVs; exact-match then cross-bank partial; fully used deposit clears the balance leg; open items hide cleared lines | 22 §4.1, 30 §3, DDL |
| gl `1f4f47d`, `be6435c` | cheque items list and AVAILABLE ↔ CANCELLED switch | 25 §3 |
| AP `d6937a5` | open petty-cash check ignores a draft with an approved WHT request and no PO | 27 §1, DDL (unique index removed) |
| AP `5860e59` | PV cancel reverts advances; next approvers at status 4 = Accounting + SeniorAccounting | 25 §2, 27 §1–2 (D-16) |
| AP `2e07ab0` | DIRECT PV posting date = payment date | 25 §2 |
| AP `1d069ef` | committee vendor errors → 422 with codes/messages | 27 §2 |
| AP `eb934c8` | PA totals use juristic share for management-fee items | 25 §1 |
| AP `1fd856a` | PO side-VAT ±0.01 compared with the displayed default | 24 §3 |
| AP `c8cea21` | auto-PO uses active vendors only | 24 §7 |
| web `f5307335` | PO WHT base = gross before CN/DN, ceiling and message | 24 §3 |
| web `631e3618` | advance clear reference documents only for UNDER not through bank | 27 §2 |
| web `7ad8b1fa` | advance return transfer to open receiving accounts | 27 §2 |
| web `e1ff2383` | contract copy ≠ renewal | 13 §3.1 |
| web `07937781` | customer-specific water line (server not yet) | 20 §2 (D-15) |
| web `23a11e15` | project export button needs `export` | 11 §3 |
| authorization `9e799bc` | canonical role codes incl. `smn-regionalmg`, case-insensitive | 04 §1, seed |
| report-accounting `e32277b`, `db87de7`, `f6880ea`, `ce649e6`, `4df9e77`, `b7a82dc`, `c660b9f`, `587f10e`, `26e33a5`, `1d748bb` | ledger all-projects Excel, open-item as-of, aging/sales-tax fixes | 33 §2–3 |
| payment-service (BEAM links), `api/NITI-FLOW` (Bruno) | not in the package before | traceability: cut / reference only |

## 3. Re-validation
See `checklists/validation-log.md` entry 2026-12-06 (DDL 56 checks, 62 menus / 268 keys, buf + Go, drift script, 115 pages, 0 broken references).

## 4. Residual risks (cannot be closed inside the package)
1. Legacy keeps changing; the drift check must be run (after a human `git fetch`) before every step and before go-live.
2. Values that exist only in the legacy database (role → permission matrix, `mas_param`, lookup names, document-number profiles) come from the P03/P15 exports; `develop/database/` was not read.
3. Legacy layouts (PDF/Excel columns) are specified by pointing to legacy code at the baseline commit — implementers must read that code; visual regression against legacy samples is required (`spec/34`).
4. D-11 … D-16 were taken under the owner's delegation; the owner can still change them in §E.
