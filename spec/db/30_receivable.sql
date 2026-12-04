-- receivable schema core tables (spec/20–23). Run as mig_receivable.
\set ON_ERROR_STOP on
SET search_path = receivable;
CALL public.nf_create_common_tables('receivable');

CREATE TABLE invoice_status (id smallint PRIMARY KEY, code text NOT NULL UNIQUE, name_th text NOT NULL);
INSERT INTO invoice_status VALUES
 (1,'DRAFT','แบบร่าง'),(2,'WAITING','รอชำระเงิน'),(3,'PARTIAL','ชำระบางส่วน'),(4,'PAID','ชำระแล้ว'),
 (5,'OVERDUE','เกินกำหนดชำระ'),(6,'CANCELLED','ยกเลิก'),(7,'CANCEL_REQUESTED','รออนุมัติยกเลิก');

CREATE TABLE invoice (
  id                uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id        integer NOT NULL,
  doc_number        text,                                   -- NULL only while DRAFT
  invoice_type_id   smallint NOT NULL,
  status_id         smallint NOT NULL REFERENCES invoice_status(id),
  unit_id           uuid,
  house_no          text,
  customer_id       uuid NOT NULL,
  customer_name     text NOT NULL,
  invoice_date      date NOT NULL,
  due_date          date NOT NULL,
  posting_date      date NOT NULL,
  subtotal          numeric(18,2) NOT NULL DEFAULT 0,
  vat_amount        numeric(18,2) NOT NULL DEFAULT 0,
  total_amount      numeric(18,2) NOT NULL DEFAULT 0,
  paid_amount       numeric(18,2) NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
  advance_used_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (advance_used_amount >= 0),
  outstanding_amount numeric(18,2) NOT NULL DEFAULT 0,
  is_fine           boolean NOT NULL DEFAULT false,
  source_invoice_id uuid REFERENCES invoice(id),     -- fines / collection fees
  fine_seq          smallint,
  last_fine_date    date,
  prosecute_status  smallint CHECK (prosecute_status IN (1,2)),   -- spec/20 §1
  contract_id       uuid,                                          -- AR contract invoices (spec/21 §5)
  source            text NOT NULL DEFAULT 'MANUAL' CHECK (source IN ('MANUAL','JOB','IMPORTED','CONTRACT','AUTO_PO')),
  job_idempotency_key text,
  posting_id        uuid,
  cancel_reason     text,
  cancel_posting_date date,
  cancel_doc_number text,
  cancel_requested_by uuid,
  created_at        timestamptz NOT NULL DEFAULT now(),
  created_by        uuid NOT NULL,
  updated_at        timestamptz,
  updated_by        uuid,
  deleted_at        timestamptz,
  row_version       integer NOT NULL DEFAULT 1,
  CHECK (due_date >= invoice_date),
  CHECK (status_id = 1 OR doc_number IS NOT NULL)
);
CREATE UNIQUE INDEX invoice_number_uniq ON invoice (project_id, doc_number) WHERE doc_number IS NOT NULL;
CREATE UNIQUE INDEX invoice_job_key_uniq ON invoice (job_idempotency_key) WHERE job_idempotency_key IS NOT NULL AND status_id <> 6;
CREATE INDEX invoice_project_status_idx ON invoice (project_id, status_id, invoice_date DESC) WHERE deleted_at IS NULL;
CREATE INDEX invoice_unit_idx ON invoice (unit_id, status_id) WHERE deleted_at IS NULL;
CREATE INDEX invoice_overdue_candidates_idx ON invoice (due_date) WHERE status_id IN (2,3) AND deleted_at IS NULL;
CREATE INDEX invoice_source_idx ON invoice (source_invoice_id) WHERE source_invoice_id IS NOT NULL;
CREATE UNIQUE INDEX invoice_contract_posting_uniq ON invoice (contract_id, posting_date) WHERE contract_id IS NOT NULL AND status_id <> 6;

CREATE TABLE invoice_customer (                               -- legacy trans_invoice_customer (co-owners)
  id              uuid PRIMARY KEY DEFAULT uuidv7(),
  invoice_id      uuid NOT NULL REFERENCES invoice(id) ON DELETE CASCADE,
  seq             smallint NOT NULL,
  customer_id     uuid NOT NULL,
  unit_customer_id uuid,
  customer_name   text NOT NULL,
  UNIQUE (invoice_id, seq)
);

CREATE TABLE auto_invoice_history (                           -- spec/21 §1
  id               uuid PRIMARY KEY DEFAULT uuidv7(),
  invoice_id       uuid NOT NULL REFERENCES invoice(id),
  unit_customer_id uuid NOT NULL,
  unit_id          uuid NOT NULL,
  auto_invoice_round smallint NOT NULL CHECK (auto_invoice_round IN (1,2)),
  start_date       date NOT NULL,
  end_date         date NOT NULL,
  created_at       timestamptz NOT NULL DEFAULT now(),
  created_by       uuid NOT NULL,
  UNIQUE (unit_customer_id, auto_invoice_round)
);
CREATE INDEX auto_invoice_history_unit_round_idx ON auto_invoice_history (unit_id, auto_invoice_round);

CREATE TABLE water_meter_reading (                            -- spec/20 §2.2, spec/21 §2
  id             uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id     integer NOT NULL,
  unit_id        uuid NOT NULL,
  reading_month  date NOT NULL CHECK (reading_month = date_trunc('month', reading_month)::date),
  reading        numeric(14,4) NOT NULL CHECK (reading >= 0),
  invoice_id     uuid,
  status         text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','VOID')),
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     uuid NOT NULL
);
CREATE UNIQUE INDEX water_meter_reading_active_uniq ON water_meter_reading (unit_id, reading_month) WHERE status = 'ACTIVE';
CREATE INDEX water_meter_reading_latest_idx ON water_meter_reading (unit_id, reading_month DESC) WHERE status = 'ACTIVE';

CREATE TABLE invoice_line (
  id               uuid PRIMARY KEY DEFAULT uuidv7(),
  invoice_id       uuid NOT NULL REFERENCES invoice(id) ON DELETE CASCADE,
  line_no          smallint NOT NULL,
  project_coa_id   uuid NOT NULL,
  coa_id           integer NOT NULL,
  description      text NOT NULL,
  period_from      date,
  period_to        date,
  quantity         numeric(14,4) NOT NULL DEFAULT 1,
  unit_price       numeric(18,4) NOT NULL DEFAULT 0,
  amount           numeric(18,2) NOT NULL CHECK (amount >= 0),
  vat_mode         text NOT NULL CHECK (vat_mode IN ('INCLUSIVE','EXCLUSIVE','NONE')),
  vat_amount       numeric(18,2) NOT NULL DEFAULT 0,
  total_amount     numeric(18,2) NOT NULL,
  paid_amount      numeric(18,2) NOT NULL DEFAULT 0,
  outstanding_amount numeric(18,2) NOT NULL,
  meter_previous   numeric(14,4),
  meter_current    numeric(14,4),
  meter_units      numeric(14,4),
  unit_id          uuid,                                     -- per-unit lines of project-wide invoices (water)
  period_year      smallint,
  period_month     smallint,
  accrued_amount   numeric(18,2) NOT NULL DEFAULT 0,
  UNIQUE (invoice_id, line_no),
  CHECK (period_to IS NULL OR period_from IS NULL OR period_to >= period_from)
);

CREATE TABLE invoice_carry_forward (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  source_invoice_id uuid NOT NULL REFERENCES invoice(id),
  target_invoice_id uuid NOT NULL REFERENCES invoice(id),
  amount            numeric(18,2) NOT NULL CHECK (amount > 0),
  UNIQUE (source_invoice_id, target_invoice_id)
);

CREATE TABLE invoice_note (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),
  invoice_id    uuid NOT NULL REFERENCES invoice(id),
  kind          text NOT NULL CHECK (kind IN ('CN','DN')),
  doc_number    text NOT NULL,
  note_date     date NOT NULL,
  posting_date  date NOT NULL,
  amount        numeric(18,2) NOT NULL CHECK (amount > 0),
  reason        text NOT NULL,
  status        text NOT NULL CHECK (status IN ('ACTIVE','CANCELLED')),
  posting_id    uuid,
  cancel_posting_date date,
  cancel_reason text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  created_by    uuid NOT NULL
);

CREATE TABLE invoice_history (
  id          uuid PRIMARY KEY DEFAULT uuidv7(),
  invoice_id  uuid NOT NULL REFERENCES invoice(id),
  action      text NOT NULL,      -- CREATE, CANCEL_REQUEST, CANCEL, REJECT_CANCEL, CN, DN, PAY, ...
  from_status smallint,
  to_status   smallint,
  reason      text,
  at          timestamptz NOT NULL DEFAULT now(),
  by_user     uuid NOT NULL
);
CREATE INDEX invoice_history_invoice_idx ON invoice_history (invoice_id, at);

-- advance (accrued) balances and usages (spec/20 §2, spec/22)
CREATE TABLE advance_balance (
  id              uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id      integer NOT NULL,
  customer_id     uuid NOT NULL,
  unit_id         uuid,
  project_coa_id  uuid NOT NULL,
  source_receipt_id uuid NOT NULL,
  received_date   date NOT NULL,
  original_amount numeric(18,2) NOT NULL CHECK (original_amount > 0),
  balance_amount  numeric(18,2) NOT NULL CHECK (balance_amount >= 0),
  is_imported     boolean NOT NULL DEFAULT false,
  CHECK (balance_amount <= original_amount)
);
CREATE INDEX advance_balance_fifo_idx ON advance_balance (project_id, unit_id, project_coa_id, received_date) WHERE balance_amount > 0;

CREATE TABLE advance_usage (
  id           uuid PRIMARY KEY DEFAULT uuidv7(),
  advance_id   uuid NOT NULL REFERENCES advance_balance(id),
  invoice_id   uuid REFERENCES invoice(id),
  receipt_id   uuid,
  amount       numeric(18,2) NOT NULL CHECK (amount > 0),
  status       text NOT NULL CHECK (status IN ('ACTIVE','REVERSED')),
  created_at   timestamptz NOT NULL DEFAULT now(),
  CHECK ((invoice_id IS NULL) <> (receipt_id IS NULL))
);

CREATE TABLE receipt (
  id             uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id     integer NOT NULL,
  doc_number     text NOT NULL,
  receipt_type   smallint NOT NULL CHECK (receipt_type IN (1,2,3)),
  status_id      smallint NOT NULL CHECK (status_id IN (1,2,3)),
  customer_id    uuid,
  customer_name  text NOT NULL,
  unit_id        uuid,
  house_no       text,
  receipt_date   date NOT NULL,
  posting_date   date NOT NULL,
  subtotal       numeric(18,2) NOT NULL,
  vat_amount     numeric(18,2) NOT NULL,
  wht_amount     numeric(18,2) NOT NULL DEFAULT 0,
  discount_amount numeric(18,2) NOT NULL DEFAULT 0,
  advance_deduct_amount numeric(18,2) NOT NULL DEFAULT 0,
  card_fee_amount numeric(18,2) NOT NULL DEFAULT 0,
  card_fee_type  smallint CHECK (card_fee_type IN (1,2)),
  net_payable    numeric(18,2) NOT NULL,
  total_paid     numeric(18,2) NOT NULL,
  is_imported    boolean NOT NULL DEFAULT false,
  posting_id     uuid,
  auto_clear_posting_id uuid,
  cancel_reason  text,
  cancel_date    date,
  cancel_doc_number text,
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     uuid NOT NULL,
  row_version    integer NOT NULL DEFAULT 1,
  CHECK (receipt_type <> 3 OR customer_id IS NOT NULL)
);
CREATE UNIQUE INDEX receipt_number_uniq ON receipt (project_id, doc_number);
CREATE INDEX receipt_project_date_idx ON receipt (project_id, receipt_date DESC);

CREATE TABLE receipt_item (
  id              uuid PRIMARY KEY DEFAULT uuidv7(),
  receipt_id      uuid NOT NULL REFERENCES receipt(id) ON DELETE CASCADE,
  invoice_id      uuid REFERENCES invoice(id),
  invoice_line_id uuid REFERENCES invoice_line(id),
  project_coa_id  uuid NOT NULL,
  description     text NOT NULL,
  invoice_amount  numeric(18,2),
  already_paid    numeric(18,2),
  pay_amount      numeric(18,2) NOT NULL CHECK (pay_amount > 0),
  vat_amount      numeric(18,2) NOT NULL DEFAULT 0,
  wht_amount      numeric(18,2) NOT NULL DEFAULT 0
);
CREATE INDEX receipt_item_invoice_idx ON receipt_item (invoice_id);

CREATE TABLE receipt_payment (
  id                 uuid PRIMARY KEY DEFAULT uuidv7(),
  receipt_id      uuid NOT NULL REFERENCES receipt(id) ON DELETE CASCADE,
  method_id       smallint NOT NULL CHECK (method_id IN (1,2,3,4,7)),
  bank_account_id integer,
  amount          numeric(18,2) NOT NULL CHECK (amount > 0),
  payment_at      timestamptz NOT NULL,
  cheque_no       text,
  cheque_bank_id  integer,
  card_last4      text CHECK (card_last4 IS NULL OR card_last4 ~ '^[0-9]{4}$')
);

CREATE TABLE receipt_difference (
  id uuid PRIMARY KEY DEFAULT uuidv7(),
  receipt_id     uuid NOT NULL REFERENCES receipt(id) ON DELETE CASCADE,
  seq            smallint NOT NULL,
  kind           text NOT NULL CHECK (kind IN ('OVER_SHORT','REFUND','ADVANCE')),
  amount         numeric(18,2) NOT NULL CHECK (amount > 0),
  project_coa_id uuid,
  UNIQUE (receipt_id, seq),
  CHECK (kind <> 'ADVANCE' OR project_coa_id IS NOT NULL)
);

-- auto-PO invoice requests recorded by the consumer of payable.auto-po.v1 and processed by job AR_AUTO_PO_INVOICE (spec/21 §6)
CREATE TABLE auto_po_invoice_request (
  id                 uuid PRIMARY KEY DEFAULT uuidv7(),
  auto_po_id         uuid NOT NULL UNIQUE,
  project_id         integer NOT NULL,
  yyyymm             integer NOT NULL CHECK (yyyymm BETWEEN 200001 AND 299912),
  purchase_order_ids uuid[] NOT NULL,
  status             text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','DONE')),
  invoice_id         uuid REFERENCES invoice(id),
  attempts           integer NOT NULL DEFAULT 0,
  last_error         text,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  CHECK ((status = 'DONE') = (invoice_id IS NOT NULL))
);
CREATE INDEX auto_po_invoice_request_pending_idx ON auto_po_invoice_request (created_at) WHERE status = 'PENDING';

-- AR import (spec/23)
CREATE TABLE import_ar (
  id             uuid PRIMARY KEY DEFAULT uuidv7(),
  project_id     integer NOT NULL,
  file_id        uuid NOT NULL,
  file_name      text NOT NULL,
  import_status  smallint NOT NULL CHECK (import_status BETWEEN 1 AND 5),
  total_record   integer NOT NULL,
  total_record_valid integer NOT NULL DEFAULT 0,
  total_record_invalid integer NOT NULL DEFAULT 0,
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     uuid NOT NULL,
  deleted_at     timestamptz,
  deleted_by     uuid
);
CREATE INDEX import_ar_waiting_idx ON import_ar (created_at) WHERE import_status = 1 AND deleted_at IS NULL;

CREATE TABLE import_ar_item (
  id                uuid PRIMARY KEY DEFAULT uuidv7(),
  import_ar_id   uuid NOT NULL REFERENCES import_ar(id),
  line_number    integer NOT NULL,
  payload        jsonb NOT NULL,
  record_status  text NOT NULL DEFAULT 'WAITING' CHECK (record_status IN ('WAITING','SUCCESS','ERROR')),
  error_message  text,
  invoice_id     uuid,
  deleted_at     timestamptz,
  UNIQUE (import_ar_id, line_number)
);

CREATE TABLE async_operation (
  id            uuid PRIMARY KEY DEFAULT uuidv7(),
  kind          text NOT NULL CHECK (kind IN ('INVOICE_CREATE','INVOICE_CANCEL','INVOICE_PRINT')),
  project_id    integer NOT NULL,
  status        text NOT NULL CHECK (status IN ('QUEUED','PROCESSING','DONE','FAILED')),
  total         integer NOT NULL,
  processed     integer NOT NULL DEFAULT 0,
  request       jsonb NOT NULL,
  result        jsonb,
  requested_by  uuid NOT NULL,
  requested_role text NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  heartbeat_at  timestamptz
);
CREATE UNIQUE INDEX async_cancel_one_per_project ON async_operation (project_id) WHERE kind = 'INVOICE_CANCEL' AND status IN ('QUEUED','PROCESSING');

CREATE OR REPLACE VIEW rpt_receivable.invoice_v1 AS
SELECT id AS invoice_id, project_id, doc_number, invoice_type_id, status_id, unit_id, house_no, customer_id, customer_name,
       invoice_date, due_date, posting_date, subtotal, vat_amount, total_amount, paid_amount, advance_used_amount,
       outstanding_amount, is_fine, source_invoice_id, prosecute_status
FROM receivable.invoice WHERE deleted_at IS NULL AND status_id <> 1;

CREATE OR REPLACE VIEW rpt_receivable.receipt_v1 AS
SELECT r.id AS receipt_id, r.project_id, r.doc_number, r.receipt_type, r.status_id, r.customer_id, r.customer_name, r.unit_id,
       r.house_no, r.receipt_date, r.posting_date, r.subtotal, r.vat_amount, r.wht_amount, r.discount_amount,
       r.advance_deduct_amount, r.net_payable, r.total_paid, r.created_by
FROM receivable.receipt r;
