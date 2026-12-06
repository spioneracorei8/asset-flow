# P15 — Legacy data migration and reconciliation

**Goal:** move all legacy data into v2 with 100 % reconciliation, rehearsed three times.
**Depends on:** P03–P14 complete in UAT.
**Precondition:** written approval from the business owner to read the legacy production database with a read-only role (the package author did **not** read `develop/database/`).
**Read first:** `prompts/_COMMON.md`, `spec/15 §10` (republish runbook), `spec/10 §2–3`, `spec/04 §3.3`, `spec/07 §3`, `spec/14` (parameters, lookups), `checklists/cutover.md`, `checklists/conflicts-and-decisions.md`.

## Scope
`cmd/migrate` extract → transform → load; files copy; reconciliation; rehearsals. **Out of scope:** changing v2 business rules to fit dirty data (record and fix data instead).

## Deliverables
1. Extract to CSV + SHA-256 per table (read-only role), including `mas_param`, all lookups, `mas_doc_no_profile` + running numbers, `role_has_permission`.
2. Transform: id mapping (keep legacy ids for projects, COA, bank accounts, lookups), PII encryption, role/permission mapping, parameter mapping (`spec/14 §1` — unknown rows block), unit-customer `is_transfer_owner` from legacy `crm_data_flg`, water readings from legacy unit meter columns, legacy journals as POSTED, document number continuation.
3. Load per service in dependency order into the `id`-keyed tables (`spec/10 §3` step 4: legacy ids as values, composite legacy keys into the `UNIQUE` columns, identity sequences reset afterwards); no outbox rows during load; files mirrored and hash-verified.
3b. Messaging bootstrap (`spec/10 §3` step 4b): topics/ACLs provisioned, `REF_DATA_REPUBLISH` in master/ledger/identity, every consumer's `GetRefStats` equals the source counts before go-live.
4. Reconciliation reports (`spec/10 §3` step 5) as Excel + job log; parallel-run comparison tooling for reports.
5. Three rehearsals with timings; rollback procedure. Before each rehearsal run the legacy drift check (`checklists/legacy-baseline.md §2`): a legacy schema or data-rule change after the baseline (new table such as `mas_brand`, new column, changed status ids) must be reflected in the transform before the rehearsal counts.

## Sessions
- A: extract + transform framework + identity/master. B: ledger + receivable + payable loads. C: files + reconciliation + rehearsal scripts.

## Acceptance
Rehearsal 3: all reconciliation checks 100 %; `spec/14 §3` item 1 (0 unknown parameters/lookups); next document numbers continue legacy sequences; duration within the agreed freeze window; rollback tested.

## Definition of Done / Handoff
Standard.
