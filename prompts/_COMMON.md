# Common rules for every step prompt (P00–P16, P2x)

Every step prompt has the same sections. When a section says "standard", apply this file.

## Standard constraints
1. Follow `00-MASTER-PROMPT.md` (rules 1–13, working method, output format) and the specs listed under **Read first**. Legacy code wins over legacy PRD; this package wins over both only where it states a v2 change.
2. Legacy reference = the baseline commits in `checklists/legacy-baseline.md`; drift found by `_research/audit/legacy_drift.sh` is reported in `docs/OPEN_QUESTIONS.md`, never implemented ahead of the spec.
3. Do not start work outside the step's **Scope**. If you find a needed change in another service, write it in `docs/OPEN_QUESTIONS.md` and continue.
4. No external connections (`spec/01 §1`). No secrets in code. No float money.
5. Every mutating RPC: authz check with the permission key named in the module spec, project-scope check, `row_version` where the entity has it, audit row (`audit_log` + `AuditRecorded` in the outbox), Thai message constants in `internal/entity/messages.go`.
6. Every posting goes through `pkg/posting` (Prepare via gRPC, confirmation via the `ConfirmPostingCommand` outbox message); every document number through `pkg/docno`; every file through `platform.FileService` (attach/detach via `FileAttachRequested`/`FileDetachRequested`); every notification through `NotificationRequested` with a template code from `spec/06 §4.1`; every parameter through the service's `parameter` table (`spec/14 §1`); every job through `pkg/jobs` with the code from `spec/08` (fan-out jobs through the service's work topic).
7. Every effect on another service goes through `port.EventPublisher` → outbox → Kafka, using only topics and messages listed in `spec/15 §6`; every consumer uses `pkg/kafkax` (inbox de-duplication, transient vs permanent errors, dead letters). A topic or message not listed in `spec/15 §6` may be added only when a spec section requires it: record it in `docs/TOPICS.md` (the repo copy of `spec/15 §6`, created in P02), `deploy/kafka/topics.yaml`, the protos and `docs/DEVIATIONS.md` in the same change.
8. Code layout and imports follow clean architecture (`spec/02 §1`); `internal/arch_test.go` must pass. Tables use `id` primary keys (`spec/02 §4`).
9. Screens use the page patterns and components of `spec/05`; Buddhist-era dates; exact Thai labels/messages; loading, error and empty states on every screen; buttons shown only for `allowed_actions`.
10. Keep generated protos backward compatible after the first merge (`buf breaking`), including `events.proto`.

## Standard Definition of Done
`spec/02 §11` items 1–8 **and** `checklists/qa-gates.md` gates G1–G6 (G7–G10 in P16 for everything). Paste the command outputs required by `00-MASTER-PROMPT.md` "Output expected".

## Standard handoff
At the end of the step (or when context runs low) update `docs/HANDOFF.md` with: done items (with test ids), remaining tasks of this step, failing tests with output, decisions taken, open questions; update `docs/TRACEABILITY.md` rows for every legacy screen/endpoint covered (`checklists/traceability.md`).

## Session sizing
Each prompt lists sessions (A, B, C…). One session = one AI conversation of normal length. Finish a session with all its tests green before starting the next; start each new session with `00-MASTER-PROMPT.md` + this file + the step prompt + `docs/HANDOFF.md`.
