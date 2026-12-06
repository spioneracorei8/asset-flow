# 09 — gRPC contracts (proto)

> **สรุป (TH):** ทุก service คุยกันด้วย gRPC (งานที่ต้องรอผล) และ Kafka (งาน async, `spec/15`) ตามไฟล์ `.proto` ใน `spec/proto/` (ผ่าน `buf lint`/`build`/generate และ compile Go 1.27 แล้ว)
> service ที่ยังไม่มี proto ให้ prompt ของ module นั้นเขียนตามกติกาในไฟล์นี้

## 1. Rules
- Location in the new repo: `proto/assetflow/<service>/v1/*.proto`; copy `spec/proto/*` as the starting point.
- `buf.yaml` v2, lint `STANDARD`, breaking `FILE`; CI runs `buf lint`, `buf format -d` (must be empty), `buf breaking --against '.git#branch=main'`.
- Code generation: `buf.gen.yaml` with **pinned** plugin versions (protocolbuffers/go, connectrpc/go — connect-go **v2**, bufbuild/es). Generated code is committed under `gen/` or generated in CI — choose one in P00 and document it.
- Each RPC has its own `XxxRequest`/`XxxResponse` (lint rule); streams return `XxxResponse`.
- Money/rate/date are strings via `assetflow.common.v1.Money|Rate|Date` (`spec/02 §2–3`). Enums start with `_UNSPECIFIED = 0`; legacy numeric ids map 1:1 to enum numbers where they exist.
- Errors: gRPC status + `google.rpc.ErrorInfo{reason, domain="assetflow.<svc>", metadata{message_th}}` + `google.rpc.BadRequest` for field violations (use `connect.NewError` + `ErrorDetail`).
- Bulk endpoints return `repeated assetflow.common.v1.ItemResult` unless the spec says all-or-nothing.
- Detail responses include `allowed_actions` computed server-side for the caller (drives buttons in UI).
- Entity messages carry their own primary key as `id` (same as the table's `id`, `spec/02 §4`); requests and references use `<entity>_id`.
- Kafka messages: payload messages in `events.proto` of the owning package (facts by the producer, commands by the consumer), always wrapped in `assetflow.common.v1.EventEnvelope`; rules in `spec/15 §8`.

## 2. Existing contracts (validated)
| File | Services |
|---|---|
| `common/v1/common.proto` | shared messages |
| `common/v1/event.proto` | `EventEnvelope`, `JobWorkItem`, `AuditRecorded` (Kafka) |
| `common/v1/messaging_admin.proto` | `MessagingAdminService` (every Kafka consumer: dead letters, ref stats) |
| `common/v1/job.proto` | `JobService` (every service with jobs) |
| `identity/v1/authz.proto` | `AuthzService` |
| `ledger/v1/posting.proto` | `PostingService`, `PostingOwnerService` |
| `ledger/v1/period.proto` | `PeriodService` |
| `platform/v1/file.proto` | `FileService` |
| `platform/v1/notification.proto` | `NotificationService` |
| `receivable/v1/invoice.proto` | `InvoiceService` (partial example) |
| `<svc>/v1/events.proto` (master, identity, ledger, receivable, payable, platform, report) | Kafka payloads of `spec/15 §6` |

## 3. Service inventory to be written by module prompts
| Service | gRPC services (minimum) | Prompt |
|---|---|---|
| every service | JobService (if it has jobs), ParameterService (`spec/14 §1`), MessagingAdminService (if it consumes Kafka), PostingOwnerService (if it posts) | P02 + owner |
| identity | UserService, RoleService, MenuService, PreferenceService, AccountManagementService, UserZoneService | P03 |
| master | ProjectService, UnitService, CustomerService, OwnershipService, VendorService, BankService, ContractService (`ListDueInstallments`; installments are marked billed by the consumer of `ContractInvoiceCreated` / `ContractPurchaseOrderCreated`), AddressService, LookupService, BrandService and DeveloperService (List/Get/Create/Update/Delete, `spec/13 §2.1`), PhoneDirectoryService, MasterImportService, `GetPostingContext` RPC on ProjectService | P05 |
| ledger | CoaService, GlConfigService, MonthendConfigService, PeriodAdminService, JournalService (adjust/copy/reverse/import/print), ClearService, PendingTransferService, CardRecurringService (+ internal `CheckBySource` RPC; `UpsertFromSource`/`CancelBySource` run from the Kafka consumer of `InvoicePosted`/`InvoiceCancelled`/`PurchaseOrderPosted`/`PurchaseOrderCancelled`), StatementService, FinancialReportRequestService, ReportTemplateService | P05, P06, P11 |
| receivable | InvoiceService (complete), NoteService, WaterMeterService, ReceiptService, AdvanceService (incl. imported-advance correction), ArImportService, TodoService | P07, P08 |
| payable | PurchaseOrderService (incl. evidence), PaymentApprovalService, PaymentVoucherService, ChequeService, PettyCashService, AdvancePaymentService, DirectPoService, TaxTransferService, WhtService, TextFileService, AutoPoService (`GetInvoiceSource` read for receivable; the period is marked invoiced by the consumer of `AutoPoInvoiceCreated`), TodoService | P09, P10, P11 |
| platform | FileService, NotificationService, AuditService, JobAdminService (aggregates every service's JobService and MessagingAdminService), ParameterAdminService (aggregates ParameterService) | P02 |
| report | ReportService (`RunReport{report_code, criteria_json}` → operation + `ReportRunRequested` on `report.work.v1`; `GetReportOperation`), FinancialPackageService (internal lanes) | P13 |

## 4. Call graph (allowed synchronous calls)
```
web(BFF) → every service (user token)
receivable → master (Get*, GetPostingContext, ListDueInstallments), ledger (PostingService Prepare/PrepareReversal/Preview/Cancel, PeriodService, CardRecurringService/CheckBySource), payable (AutoPoService/GetInvoiceSource), platform (FileService Get/PutObject/GetDownloadUrl)
payable    → master (Get*, GetPostingContext, ListDueInstallments), ledger (Posting*, Period*, CardRecurringService/CheckBySource), platform (File*)
ledger     → master (GetPostingContext, projects), receivable|payable (PostingOwnerService/Resolve; CancelInvoice/CancelPurchaseOrder for card force-cancel — sweeper/job paths only), platform (File*)
report     → identity (signatures via platform files), platform (PutObject); reads rpt_* views
identity   → Keycloak Admin API (internal), master (SetMainResponsible)
platform   → identity (resolve notification targets)
```
Asynchronous interactions (Kafka, `spec/15 §6`) are not listed here; they never create synchronous cycles. Any other synchronous dependency must be added here first (review) — ledger calls `PostingOwnerService/Resolve` and card force-cancel only from its sweeper/job paths, never inside a request that the owner is waiting on.
