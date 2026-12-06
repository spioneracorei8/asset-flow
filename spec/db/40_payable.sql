-- payable schema core tables (spec/24–27). Run as mig_payable.
\set ON_ERROR_STOP on
SET search_path = payable;
CALL public.af_create_common_tables('payable');

CREATE TABLE purchase_order (
  id                uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id     integer NOT NULL,
  po_code        text,                        -- profile PO (10)
  accrual_doc_number text,                    -- profile PO_31 (7) reserved at ACC-APPROVE
  status_code    text NOT NULL CHECK (status_code IN ('DRAFT','SUBMIT','VM/BM-APPROVE','RM-APPROVE','PM-APPROVE','ACC-APPROVE','SUBMIT_PA','SUBMIT-PV','PARTIAL_EVD','EVIDENCE_SUBMIT','CANCEL','REJECT')),
  vendor_id      uuid NOT NULL,                -- for a customer payee: the bridge vendor (spec/24 §3)
  payee_type     text NOT NULL DEFAULT 'VENDOR' CHECK (payee_type IN ('VENDOR','CUSTOMER')),
  customer_id    uuid,                         -- payee is a customer/resident (VAT fixed 7 %)
  vendor_name    text NOT NULL,
  po_date        date NOT NULL,
  posting_date   date,
  invoice_no     text,
  invoice_date   date,
  description    text,
  is_pm_skipped  boolean NOT NULL DEFAULT false,
  developer_ratio numeric(9,4) NOT NULL,
  juristic_ratio  numeric(9,4) NOT NULL,
  total_before_vat numeric(18,2) NOT NULL DEFAULT 0,
  vat_amount     numeric(18,2) NOT NULL DEFAULT 0,
  total_after_vat numeric(18,2) NOT NULL DEFAULT 0,
  wht_amount     numeric(18,2) NOT NULL DEFAULT 0,
  retention_amount numeric(18,2) NOT NULL DEFAULT 0,
  net_amount     numeric(18,2) NOT NULL DEFAULT 0,
  is_clear_vat   boolean NOT NULL DEFAULT false,
  tax_invoice_no text,
  tax_date       date,
  source_kind    text NOT NULL DEFAULT 'MANUAL' CHECK (source_kind IN ('MANUAL','PETTY_CASH','ADVANCE','AUTO_PO','CONTRACT')),
  source_id      uuid,
  card_recurring_start date,                  -- card dates of the PO header (spec/24 §4.1)
  card_recurring_end   date,
  posting_id     uuid,
  cancel_posting_id uuid,
  cancel_reason  text CHECK (length(cancel_reason) <= 500),
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     uuid NOT NULL,
  updated_at     timestamptz,
  updated_by     uuid,
  deleted_at     timestamptz,
  row_version    integer NOT NULL DEFAULT 1,
  CHECK (developer_ratio + juristic_ratio = 100),
  CHECK (net_amount >= 0)
  -- no CHECK on the card dates: legacy rows may hold only one date; a card exists only when both are set (spec/24 §4.1)
);
CREATE UNIQUE INDEX po_code_uniq ON purchase_order (project_id, po_code) WHERE po_code IS NOT NULL;
CREATE INDEX po_project_status_idx ON purchase_order (project_id, status_code, po_date DESC) WHERE deleted_at IS NULL;
CREATE INDEX po_vendor_idx ON purchase_order (vendor_id, status_code);

CREATE TABLE purchase_order_item (
  id                     uuid PRIMARY KEY DEFAULT uuidv7(),
  purchase_order_id uuid NOT NULL REFERENCES purchase_order(id) ON DELETE CASCADE,
  line_no        smallint NOT NULL,
  project_coa_id uuid NOT NULL,
  coa_id         integer NOT NULL,
  description    text NOT NULL,
  quantity       numeric(14,4) NOT NULL DEFAULT 1 CHECK (quantity > 0),
  unit_price     numeric(18,4) NOT NULL CHECK (unit_price >= 0),
  amount         numeric(18,2) NOT NULL CHECK (amount >= 0),
  developer_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (developer_amount >= 0),
  juristic_amount  numeric(18,2) NOT NULL DEFAULT 0 CHECK (juristic_amount >= 0),
  developer_vat  numeric(18,2) NOT NULL DEFAULT 0,
  juristic_vat   numeric(18,2) NOT NULL DEFAULT 0,
  wht_type_code  text,
  wht_rate       numeric(9,4),
  wht_amount     numeric(18,2) NOT NULL DEFAULT 0,
  start_date     date,
  end_date       date,
  is_locked      boolean NOT NULL DEFAULT false,
  UNIQUE (purchase_order_id, line_no)
);

CREATE TABLE purchase_order_history (
  id          uuid PRIMARY KEY DEFAULT uuidv7(),
  purchase_order_id uuid NOT NULL REFERENCES purchase_order(id),
  action      text NOT NULL CHECK (action IN ('SUBMIT','APPROVE','RETURN','CANCEL','EVIDENCE','REJECT','CREATE')),
  from_status text,
  to_status   text,
  remark      text,
  at          timestamptz NOT NULL DEFAULT now(),
  by_user     uuid NOT NULL,
  by_role     text
);

CREATE TABLE purchase_order_evidence (                       -- spec/24 §6
  id              uuid PRIMARY KEY DEFAULT uuidv7(),
  purchase_order_id uuid NOT NULL REFERENCES purchase_order(id),
  pv_id           uuid,
  evidence_type   text NOT NULL CHECK (evidence_type IN ('CHEQUE_RETURN','CHEQUE_COPY','RECEIPT')),
  file_id         uuid NOT NULL,
  return_date     date,
  reason          text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  created_by      uuid NOT NULL,
  CHECK (evidence_type <> 'CHEQUE_RETURN' OR (return_date IS NOT NULL AND reason IS NOT NULL))
);
CREATE INDEX purchase_order_evidence_po_idx ON purchase_order_evidence (purchase_order_id);

CREATE TABLE payment_approval (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id    integer NOT NULL,
  pa_code       text NOT NULL,
  pa_type       text NOT NULL CHECK (pa_type IN ('PO','DIRECT_PO')),
  status        text NOT NULL CHECK (status IN ('SUBMIT','APPROVE','REJECT','CANCEL')),
  vendor_id     uuid NOT NULL,
  total_after_vat numeric(18,2) NOT NULL,
  wht_amount    numeric(18,2) NOT NULL DEFAULT 0,
  retention_amount numeric(18,2) NOT NULL DEFAULT 0,
  adjustment_amount numeric(18,2) NOT NULL DEFAULT 0,
  net_amount    numeric(18,2) NOT NULL CHECK (net_amount >= 0),
  is_wht        boolean NOT NULL DEFAULT false,
  reason        text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  created_by    uuid NOT NULL,
  row_version   integer NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX pa_code_uniq ON payment_approval (project_id, pa_code);

CREATE TABLE payment_approval_doc (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  pa_id       uuid NOT NULL REFERENCES payment_approval(id) ON DELETE CASCADE,
  purchase_order_id uuid NOT NULL REFERENCES purchase_order(id),
  UNIQUE (pa_id, purchase_order_id)
);
-- a PO can be in only one active PA (enforced in app with row lock + this index on the active mapping table)
CREATE TABLE po_active_pa (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  purchase_order_id uuid NOT NULL UNIQUE REFERENCES purchase_order(id),
  pa_id             uuid NOT NULL REFERENCES payment_approval(id)
);

CREATE TABLE payment_voucher (
  id           uuid PRIMARY KEY DEFAULT uuidv7(),
  pa_id        uuid NOT NULL REFERENCES payment_approval(id),
  project_id   integer NOT NULL,
  pv_code      text,
  wht_cert_no  text,
  status_id    smallint NOT NULL CHECK (status_id IN (1,2,3)),
  method_id    smallint CHECK (method_id IN (1,2,8)),
  payment_date date,
  posting_date date,
  net_amount   numeric(18,2) NOT NULL,
  vendor_bank_snapshot jsonb,
  cheque_item_id uuid,
  posted_at    date,                         -- cheque encashment accounting date
  replaced_pv_id uuid REFERENCES payment_voucher(id),
  posting_id   uuid,
  cancel_posting_id uuid,
  cancel_reason text,
  deleted_at   timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now(),
  created_by   uuid NOT NULL,
  row_version  integer NOT NULL DEFAULT 1,
  CHECK (status_id = 1 OR pv_code IS NOT NULL)
);
CREATE UNIQUE INDEX pv_code_uniq ON payment_voucher (project_id, pv_code) WHERE pv_code IS NOT NULL;
CREATE UNIQUE INDEX pv_one_active_per_pa ON payment_voucher (pa_id) WHERE status_id IN (1,2) AND deleted_at IS NULL;
CREATE INDEX pv_cheque_waiting_idx ON payment_voucher (project_id) WHERE status_id = 2 AND method_id = 2 AND posted_at IS NULL;

CREATE TABLE cheque_register (
  id                 uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id     integer NOT NULL,
  lot_number     text NOT NULL,
  bank_account_id integer NOT NULL,
  cheque_book_no text,
  cheque_start_no text NOT NULL CHECK (cheque_start_no ~ '^[0-9]+$'),
  cheque_end_no   text NOT NULL CHECK (cheque_end_no ~ '^[0-9]+$'),
  cheque_count   integer NOT NULL CHECK (cheque_count >= 1),
  purchase_date  date NOT NULL,
  is_active      boolean NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     uuid NOT NULL,
  updated_at     timestamptz,
  updated_by     uuid,
  deleted_at     timestamptz,
  CHECK (cheque_end_no::numeric >= cheque_start_no::numeric),
  EXCLUDE USING gist (bank_account_id WITH =, numrange(cheque_start_no::numeric, cheque_end_no::numeric, '[]') WITH &&) WHERE (deleted_at IS NULL)
);
CREATE UNIQUE INDEX cheque_lot_uniq ON cheque_register (project_id, lot_number);
CREATE TABLE cheque_lot_counter (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, project_id integer NOT NULL UNIQUE, last_no integer NOT NULL);

CREATE TABLE cheque_item (
  id             uuid PRIMARY KEY DEFAULT uuidv7(),
  cheque_register_id uuid NOT NULL REFERENCES cheque_register(id),
  cheque_no      text NOT NULL,
  status_id      smallint NOT NULL CHECK (status_id IN (1,2,3,4)),   -- AVAILABLE, USED, CANCELLED, VOIDED
  pv_id          uuid REFERENCES payment_voucher(id),
  cheque_date    date,
  amount         numeric(18,2),
  payee_name     text,
  void_reason    text,
  updated_at     timestamptz,
  updated_by     uuid,
  UNIQUE (cheque_register_id, cheque_no),
  CHECK (status_id <> 2 OR pv_id IS NOT NULL)
);
CREATE INDEX cheque_item_available_idx ON cheque_item (cheque_register_id, cheque_no) WHERE status_id = 1;

CREATE TABLE petty_cash (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id    integer NOT NULL,
  pc_code       text NOT NULL,
  status_id     smallint NOT NULL CHECK (status_id BETWEEN 1 AND 12),
  period_yyyymm integer NOT NULL,
  limit_amount  numeric(18,2) NOT NULL,
  total_net     numeric(18,2) NOT NULL DEFAULT 0,
  reject_reason text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  created_by    uuid NOT NULL,
  row_version   integer NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX petty_cash_code_uniq ON petty_cash (project_id, pc_code);
-- "only one open petty cash per project" is a use-case rule (spec/27 §1), checked under a per-project advisory lock:
-- legacy (2026-12-02) does not count a DRAFT petty cash that has an APPROVED WHT request and no PO, which a partial
-- unique index cannot express. Index for the check:
CREATE INDEX petty_cash_project_status_idx ON petty_cash (project_id, status_id);

CREATE TABLE petty_cash_voucher (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),
  petty_cash_id uuid NOT NULL REFERENCES petty_cash(id) ON DELETE CASCADE,
  voucher_code  text NOT NULL,
  vendor_id     uuid,
  wht_status    text CHECK (wht_status IN ('REQUESTED','APPROVED','REVERSED')),
  wht_cert_no   text,
  wht_posting_id uuid,
  total_with_vat numeric(18,2) NOT NULL DEFAULT 0,
  wht_amount    numeric(18,2) NOT NULL DEFAULT 0,
  net_amount    numeric(18,2) NOT NULL DEFAULT 0,
  UNIQUE (petty_cash_id, voucher_code)
);

CREATE TABLE advance_payment (
  id                 uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id    integer NOT NULL,
  adv_code      text,
  clear_code    text,
  status_id     smallint NOT NULL CHECK (status_id BETWEEN 1 AND 13),
  payee_type    text NOT NULL CHECK (payee_type IN ('EMPLOYEE_SMART','COMMITTEE')),
  payee_vendor_id uuid NOT NULL,
  amount        numeric(18,2) NOT NULL CHECK (amount > 0),
  purchase_order_id uuid REFERENCES purchase_order(id),
  clear_case    text CHECK (clear_case IN ('EQUAL','UNDER','OVER')),
  clear_posting_id uuid,
  paid_at       date,
  reject_reason text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  created_by    uuid NOT NULL,
  row_version   integer NOT NULL DEFAULT 1
);
CREATE INDEX advance_payee_open_idx ON advance_payment (payee_vendor_id) WHERE status_id IN (2,3,4,5,6,7,8,11,12);

CREATE TABLE direct_po (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id    integer NOT NULL,
  doc_number    text,
  status        text NOT NULL CHECK (status IN ('DRAFT','SUBMIT','PA_APPROVE','PV_APPROVE','CANCEL')),
  vendor_id     uuid NOT NULL,
  posting_date  date,
  total_price_incl_vat numeric(18,2) NOT NULL,
  posting_id    uuid,
  created_at    timestamptz NOT NULL DEFAULT now(),
  created_by    uuid NOT NULL,
  row_version   integer NOT NULL DEFAULT 1
);

CREATE TABLE auto_po_payment (
  id             uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id     integer NOT NULL,
  yyyymm         integer NOT NULL CHECK (yyyymm BETWEEN 200001 AND 299912),
  work_category  text NOT NULL CHECK (work_category IN ('S001','R001')),
  vendor_id      uuid NOT NULL,
  payment_ref    text NOT NULL,
  developer_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (developer_amount >= 0),
  juristic_amount  numeric(18,2) NOT NULL DEFAULT 0 CHECK (juristic_amount >= 0),
  wht_amount     numeric(18,2) NOT NULL DEFAULT 0 CHECK (wht_amount >= 0),
  description    text,
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     uuid NOT NULL,
  UNIQUE (project_id, yyyymm, payment_ref)
);
CREATE TABLE auto_po_period (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),           -- legacy trans_auto_po.id
  project_id    integer NOT NULL,
  yyyymm        integer NOT NULL,
  developer_ratio numeric(9,4),
  juristic_ratio  numeric(9,4),
  is_completed  boolean NOT NULL DEFAULT false,
  invoice_id    uuid,                                          -- set once when receivable's AutoPoInvoiceCreated event is consumed (spec/24 §7, spec/15 §6)
  UNIQUE (project_id, yyyymm)
);
CREATE TABLE auto_po_item (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id    integer NOT NULL,
  yyyymm        integer NOT NULL,
  work_category text NOT NULL,
  status        text NOT NULL CHECK (status IN ('SUCCESS','FAILED')),
  purchase_order_id uuid,
  error_message text,
  UNIQUE (project_id, yyyymm, work_category)
);

CREATE OR REPLACE VIEW rpt_payable.payment_voucher_v1 AS
SELECT pv.id AS pv_id, pv.project_id, pv.pv_code, pv.status_id, pv.method_id, pv.payment_date, pv.posting_date, pv.net_amount,
       pv.posted_at, pa.pa_code, pa.vendor_id, pa.total_after_vat, pa.wht_amount, pa.retention_amount
FROM payable.payment_voucher pv JOIN payable.payment_approval pa ON pa.id = pv.pa_id
WHERE pv.deleted_at IS NULL;
