# P14 — To-do dashboards, approver inbox, notification centre, admin screens

**Goal:** the screens users open first: accounting/finance dashboards, a single approvals inbox, notifications/inbox, and admin screens for jobs, parameters and audit.
**Depends on:** P07–P13.
**Read first:** `prompts/_COMMON.md`, `spec/15 §5.3, §10` (dead letters, messaging metrics), `spec/35`, `spec/06 §4–5`, `spec/05 §5` (P-APPROVAL), `spec/08`, `spec/14 §1, §3`.
**Legacy sources:** PRDs `scaffold/docs/01-modules/todo-list/**`, AP `accounting_todo_router.go`, cheque low-balance endpoints, UI `web/backoffice/src/app/todo-list/**`, `app/dashboard/**`.

## Scope
`TodoService` summary/list RPCs in receivable, payable, ledger; accounting and finance dashboards; approver inbox (all approval types); notification centre + document inbox pages; job admin (JobAdminService: jobs, executions, fan-out items, **dead letters** with Replay/Discard — `spec/15 §5.3`), parameter admin (ParameterAdminService), audit viewer on `platform.audit_event` (Auditor/AdminNF).

## Sessions
- A: Todo RPCs + dashboards. B: approver inbox. C: notification centre/inbox + admin screens + e2e.

## Constraints
Standard. Card counts must use the same queries as the module lists.

## Acceptance
`spec/35 §4` items 1–3; `spec/14 §3` item 2; job admin manual run of every job in `spec/08` works for authorised roles and is denied for others; a dead letter can be replayed/discarded only with `job-admin:update` and a reason, and the action is audited.

## Definition of Done / Handoff
Standard.
