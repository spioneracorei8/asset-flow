# Traceability — legacy screens/services → v2 spec → prompt

Implementation keeps the live version of this table in `docs/TRACEABILITY.md` (adds v2 RPC, screen path and test ids). Legacy frontend has 115 `page.tsx` routes under these groups (baseline `checklists/legacy-baseline.md`).

| Legacy route (web/backoffice/src/app) | Legacy backend | v2 spec | Prompt |
|---|---|---|---|
| `auto-signin`, `select-role`, `landing` | authorization-service (AP SSO) | 03, 04 §1.2 | P03, P04 |
| `management/user-management`, `role-management`, `account-management` | authorization-service | 04 §6 | P03, P04 |
| `master/project` (all tabs) | master-service | 11 | P05 |
| `master/unit`, `master/customer` | master-service | 12 | P05 |
| `master/vendor`, `master/bankbranch` | master-service | 13 | P05 |
| `master/brand`, `master/developer` (added in legacy 2026-12-04) | master-service `mas_brand` / `mas_developer` | 13 §2.1 | P05 |
| `master/config-gl` | master/gl-service | 28 §3 | P06 |
| `master/import-new-project` | import-service | 12 §5, 23 | P05, P08 |
| `master/validate-ar` | import/invoice-service | 23 §3 | P08 |
| `ar/invoice` (+CN/DN) | invoice-service | 20, 21 | P07 |
| `ar/receipt` | receipt-service + gl auto-clear | 22 | P08 |
| `ar/statement` | gl-service bank statement | 30 §5 | P12 |
| `ap/purchase-order` | accounts-payable-service | 24 | P09 |
| `ap/direct-po` | accounts-payable-service | 27 §3 | P09 |
| `ap/pa`, `ap/pv` | accounts-payable-service | 25 | P10 |
| `ap/textfile` | accounts-payable-service | 26 | P10 |
| `ap/petty-cash` | accounts-payable-service | 27 §1 | P11 |
| `ap/adv-payment` | accounts-payable-service | 27 §2 | P11 |
| `gl/adj-account` | gl-service | 30 §1–4 | P12 |
| `gl/card-recurring` | gl-service | 31 | P12 |
| `gl/cheque-account` | gl-service (cheque register) | 25 §3 | P10 |
| `gl/coa-account` | gl-service | 29 §2 | P06 |
| `gl/period-close` | gl-service | 29 §1 | P06 |
| `gl/report-template` | gl/report-accounting | 29 §4 | P13 |
| `gl/tax-account` | accounts-payable-service (tax transfer) | 27 §4 | P09 |
| `financial-report`, `financial-report/[id]` | gl-service + report-accounting-service | 32 | P13 |
| `report/report-1…28`, `report/statement-report` | report-service, report-accounting-service | 33 | P13 |
| `todo-list`, `dashboard` | various | 35 | P14 |
| (none — scheduler) | scheduler-service jobs | 08 | per owner prompt |
| (none) | notification-service, file-service | 06 | P02 |
| (cut) | CRM/Smart World/Site Service/SSM/asset-management via their Kafka/RabbitMQ topics, AP Mail, BEAM | 01 §1 | — |
| (new, internal) | Asset Flow's own Apache Kafka (outbox → topics → consumers) replacing in-process HTTP calls after commit, DB polling between services and PostgreSQL LISTEN/NOTIFY | 15 | P02 + module prompts |
| (new) | — | 05 (themes/preferences), 24 §7 (auto-PO payments screen), 35 §3 (approver inbox), 40 (phase 2) | P04, P09, P14, P2x |

## Full screen inventory (all 115 legacy `page.tsx` routes — generated 2026-12-03, rows 114–115 added 2026-12-06, 0 unmapped)
| # | Legacy page (`web/backoffice/src/app/…`) | v2 spec | Prompt | Note |
|---|---|---|---|---|
| 1 | `(root)` | 05 §4 | P04 |  |
| 2 | `ap/adv-payment` | 27 §2 | P11 |  |
| 3 | `ap/adv-payment/:id` | 27 §2 | P11 |  |
| 4 | `ap/adv-payment/:id/preview-gl` | 27 §2 | P11 |  |
| 5 | `ap/adv-payment/create` | 27 §2 | P11 |  |
| 6 | `ap/direct-po` | 27 §3 | P09 |  |
| 7 | `ap/direct-po/:id` | 27 §3 | P09 |  |
| 8 | `ap/direct-po/:id/edit` | 27 §3 | P09 |  |
| 9 | `ap/direct-po/create` | 27 §3 | P09 |  |
| 10 | `ap/pa` | 25 §1 | P10 | create pa / pa-direct |
| 11 | `ap/pa/:id` | 25 §1 | P10 | create pa / pa-direct |
| 12 | `ap/pa/:id/preview-gl` | 25 §1 | P10 | create pa / pa-direct |
| 13 | `ap/pa/create/pa` | 25 §1 | P10 | create pa / pa-direct |
| 14 | `ap/pa/create/pa-direct` | 25 §1 | P10 | create pa / pa-direct |
| 15 | `ap/pa/edit/:id` | 25 §1 | P10 | create pa / pa-direct |
| 16 | `ap/petty-cash` | 27 §1 | P11 | vouchers |
| 17 | `ap/petty-cash/:id` | 27 §1 | P11 | vouchers |
| 18 | `ap/petty-cash/:id/preview-gl` | 27 §1 | P11 | vouchers |
| 19 | `ap/petty-cash/:id/voucher/:id` | 27 §1 | P11 | vouchers |
| 20 | `ap/petty-cash/:id/voucher/create` | 27 §1 | P11 | vouchers |
| 21 | `ap/petty-cash/create` | 27 §1 | P11 | vouchers |
| 22 | `ap/purchase-order` | 24 | P09 |  |
| 23 | `ap/purchase-order/:id` | 24 | P09 |  |
| 24 | `ap/purchase-order/:id/edit` | 24 | P09 |  |
| 25 | `ap/purchase-order/:id/preview-gl` | 24 | P09 |  |
| 26 | `ap/purchase-order/create` | 24 | P09 |  |
| 27 | `ap/pv` | 25 §2 | P10 |  |
| 28 | `ap/pv/:id` | 25 §2 | P10 |  |
| 29 | `ap/pv/:id/preview-gl` | 25 §2 | P10 |  |
| 30 | `ap/textfile` | 26 | P10 |  |
| 31 | `ap/textfile/:id` | 26 | P10 |  |
| 32 | `ap/textfile/create` | 26 | P10 |  |
| 33 | `ar` | 20 | P07 | AR landing |
| 34 | `ar/invoice` | 20, 21 | P07 | create wizard, preview, preview-gl |
| 35 | `ar/invoice/:id` | 20, 21 | P07 | create wizard, preview, preview-gl |
| 36 | `ar/invoice/:id/preview-gl` | 20, 21 | P07 | create wizard, preview, preview-gl |
| 37 | `ar/invoice/create` | 20, 21 | P07 | create wizard, preview, preview-gl |
| 38 | `ar/invoice/create/:id` | 20, 21 | P07 | create wizard, preview, preview-gl |
| 39 | `ar/invoice/create/:id/preview` | 20, 21 | P07 | create wizard, preview, preview-gl |
| 40 | `ar/receipt` | 22 | P08 |  |
| 41 | `ar/receipt/:id` | 22 | P08 |  |
| 42 | `ar/receipt/:id/preview-gl` | 22 | P08 |  |
| 43 | `ar/receipt/create` | 22 | P08 |  |
| 44 | `ar/statement` | 30 §5 | P12 | upload statement |
| 45 | `auto-signin` | 03, 04 §1.2 | P04 | v2: Keycloak login callback |
| 46 | `dashboard` | 35 | P14 | legacy placeholder → to-do |
| 47 | `financial-report` | 32 | P13 | incl. preview |
| 48 | `financial-report/:id/preview` | 32 | P13 | incl. preview |
| 49 | `gl/adj-account` | 30 §1–4 | P12 | incl. clear-item create, copy |
| 50 | `gl/adj-account/:id` | 30 §1–4 | P12 | incl. clear-item create, copy |
| 51 | `gl/adj-account/clear-item/create` | 30 §1–4 | P12 | incl. clear-item create, copy |
| 52 | `gl/adj-account/create` | 30 §1–4 | P12 | incl. clear-item create, copy |
| 53 | `gl/adj-account/create/copy/:id` | 30 §1–4 | P12 | incl. clear-item create, copy |
| 54 | `gl/card-recurring` | 31 | P12 |  |
| 55 | `gl/card-recurring/:id` | 31 | P12 |  |
| 56 | `gl/card-recurring/create` | 31 | P12 |  |
| 57 | `gl/cheque-account` | 25 §3 | P10 |  |
| 58 | `gl/cheque-account/:id` | 25 §3 | P10 |  |
| 59 | `gl/cheque-account/create` | 25 §3 | P10 |  |
| 60 | `gl/coa-account` | 29 §2 | P06 |  |
| 61 | `gl/coa-account/:id` | 29 §2 | P06 |  |
| 62 | `gl/coa-account/create` | 29 §2 | P06 |  |
| 63 | `gl/period-close` | 29 §1 | P06 |  |
| 64 | `gl/report-template` | 29 §4 | P13 |  |
| 65 | `gl/report-template/:id` | 29 §4 | P13 |  |
| 66 | `gl/report-template/create` | 29 §4 | P13 |  |
| 67 | `gl/tax-account` | 27 §4 | P09 |  |
| 68 | `landing` | 05 §4 | P04 |  |
| 69 | `management/account-management` | 04 §6.3 | P03, P04 |  |
| 70 | `management/role-management` | 04 §6.2 | P03, P04 |  |
| 71 | `management/role-management/:id` | 04 §6.2 | P03, P04 |  |
| 72 | `management/role-management/create` | 04 §6.2 | P03, P04 |  |
| 73 | `management/user-management` | 04 §6.1 | P03, P04 |  |
| 74 | `management/user-management/:id` | 04 §6.1 | P03, P04 |  |
| 75 | `master/bankbranch` | 13 §2 | P05 |  |
| 76 | `master/config-gl` | 28 §3 | P06 |  |
| 77 | `master/config-gl/:id` | 28 §3 | P06 |  |
| 78 | `master/config-gl/create` | 28 §3 | P06 |  |
| 79 | `master/customer` | 12 §2 | P05 |  |
| 80 | `master/customer/:id` | 12 §2 | P05 |  |
| 81 | `master/customer/create` | 12 §2 | P05 |  |
| 82 | `master/import-new-project` | 12 §5, 23 | P05, P08 |  |
| 83 | `master/project` | 11 | P05 |  |
| 84 | `master/project/:id` | 11 | P05 |  |
| 85 | `master/unit` | 12 §1, §3 | P05 | incl. resident pages |
| 86 | `master/unit/:id` | 12 §1, §3 | P05 | incl. resident pages |
| 87 | `master/unit/:id/resident/:id` | 12 §1, §3 | P05 | incl. resident pages |
| 88 | `master/unit/:id/resident/create` | 12 §1, §3 | P05 | incl. resident pages |
| 89 | `master/validate-ar` | 23 §3 | P08 |  |
| 90 | `master/vendor` | 13 §1 | P05 |  |
| 91 | `master/vendor/:id` | 13 §1 | P05 |  |
| 92 | `master/vendor/create` | 13 §1 | P05 |  |
| 93 | `report` | 33 | P13 |  |
| 94 | `report/report-1` | 33 | P13 |  |
| 95 | `report/report-10` | 33 | P13 |  |
| 96 | `report/report-11` | 33 | P13 |  |
| 97 | `report/report-12` | 33 | P13 |  |
| 98 | `report/report-17` | 33 | P13 |  |
| 99 | `report/report-2` | 33 | P13 |  |
| 100 | `report/report-20` | 33 | P13 |  |
| 101 | `report/report-21` | 33 | P13 |  |
| 102 | `report/report-24` | 33 | P13 |  |
| 103 | `report/report-25` | 33 | P13 |  |
| 104 | `report/report-28` | 33 | P13 |  |
| 105 | `report/report-3` | 33 | P13 |  |
| 106 | `report/report-4` | 33 | P13 |  |
| 107 | `report/report-5` | 33 | P13 |  |
| 108 | `report/report-6` | 33 | P13 |  |
| 109 | `report/report-7` | 33 | P13 |  |
| 110 | `report/report-8` | 33 | P13 |  |
| 111 | `report/statement-report` | 33 | P13 |  |
| 112 | `select-role` | 04 §1.2 | P04 | role switcher |
| 113 | `todo-list` | 35 | P14 |  |
| 114 | `master/brand` | 13 §2.1 | P05 | legacy 2026-12-04 |
| 115 | `master/developer` | 13 §2.1 | P05 | legacy 2026-12-04 |

## Legacy backend route groups (from `_research/audit/legacy-routes.txt`, 732 route lines)
| Legacy router (service) | v2 spec | Prompt |
|---|---|---|
| authorization `auth/user/role/accounting` routers | 03, 04 | P03 |
| master `project_router` (88), `master_router` (lookups), `customer/unit/vendor/bank_branch/cal_common_fee/report_template/mas_report/master_monthend/master_receipt` | 11–14, 29 | P05, P06, P13 |
| master `gl_config_router` (incl. `/mas-gl/open-item` account picker → 30 §2) | 28 §3, 30 §2 | P06, P12 |
| master `mas_brand_router`, `mas_developer_router` (`/brands`, `/developers`) | 13 §2.1 | P05 |
| master `document_router` (generate / generate-block) | 07 | P02 |
| master `project_import/customer_unit_import/ar_import/advance_import` + import-service | 12 §5, 23 | P05, P08 |
| master `contract_ap_purchase_order_job_router`, `contract_ar_invoice_job_router` | 21 §5, 24 §8 | P07, P09 |
| master `gateway_router` (CRM link), `master_user` (publish-*) | **cut** (01 §1) | — |
| invoice `invoice/creditdebit/meter/master/job` routers | 20, 21 | P07 |
| invoice `/sync/smartworld`, `/sync/customer` | **cut** | — |
| receipt `receipt_router` | 22, 23 | P08 |
| receipt `sw_router`, `/:id/resend-sw` | **cut** | — |
| AP `accounts_payable` (PO, evidence, tax transfer, contract-ap, ratio), `direct_po`, `job` | 24, 27 | P09 |
| AP `prepayment_voucher` (PA), `payment_voucher` (PV), `text_file` | 25, 26 | P10 |
| AP `petty_cash`, `advance_payment` | 27 | P11 |
| AP `accounting_todo` | 35 | P14 |
| gl `chart_of_accounts/period_close/monthend_config/preview_gl/gl` | 28, 29 | P06 |
| gl `journal_voucher/card_recurring/bank_statement` | 30, 31 | P12 |
| gl `cheque_register` (incl. `/:id/cheque-items`, `/cheque-items/:itemId/status`, legacy 2026-12-04) | 25 §3 | P10 |
| gl `financial_report_request` | 32 | P13 |
| report-accounting, report | 33 | P13 |
| file, notification | 06 | P02 |
| scheduler (`scheduler_router`, `crm_sync_job_router`, workers) | 08 | P02 + owners; CRM/Site Service/bill-payment parts **cut** |
| init-service (`GET /master`, health) | scaffold/demo service returning static master data — no business function, not ported | — |
| payment-service (`payment_link_router`: BEAM payment links, last commit 2026-04-03) | **cut** (01 §1 — BEAM) | — |
| `api/NITI-FLOW` (Bruno API collections, no code) | request examples only, not a rules source | — |
