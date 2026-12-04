-- Common infrastructure tables created in EVERY service schema.
-- Usage (per service migration, as mig_<svc>):  CALL public.af_create_common_tables('<schema>');
-- The procedure itself is created once by the bootstrap admin.
-- Convention (spec/02 §4): every table has a single-column primary key named "id".

\set ON_ERROR_STOP on

CREATE OR REPLACE PROCEDURE public.af_create_common_tables(p_schema text)
LANGUAGE plpgsql AS $proc$
BEGIN
  -- transactional outbox -> Kafka (spec/15 §4): one row per Kafka record, inserted in the SAME
  -- transaction as the business change; the service's outbox relay publishes rows in id order.
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.outbox (
      id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      event_id      uuid        NOT NULL DEFAULT uuidv7() UNIQUE,
      topic         text        NOT NULL CHECK (topic ~ '^[a-z][a-z0-9-]*(\.[a-z0-9-]+)+\.v[0-9]+$'),
      record_key    text        NOT NULL CHECK (length(record_key) BETWEEN 1 AND 200),
      event_type    text        NOT NULL CHECK (length(event_type) <= 200),   -- fully-qualified proto message name
      payload       bytea       NOT NULL CHECK (octet_length(payload) <= 262144), -- assetflow.common.v1.EventEnvelope (protobuf)
      created_at    timestamptz NOT NULL DEFAULT now(),
      published_at  timestamptz,
      attempts      integer     NOT NULL DEFAULT 0,
      last_error    text
    )$q$, p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS outbox_unpublished_idx ON %1$I.outbox (id) WHERE published_at IS NULL', p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS outbox_published_at_idx ON %1$I.outbox (published_at) WHERE published_at IS NOT NULL', p_schema);

  -- consumer de-duplication (spec/15 §5): inserted in the handler's transaction; a duplicate
  -- (consumer_group, event_id) means the event was already applied and is skipped.
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.inbox (
      id              bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      consumer_group  text        NOT NULL,
      event_id        uuid        NOT NULL,
      topic           text        NOT NULL,
      kafka_partition integer     NOT NULL,
      kafka_offset    bigint      NOT NULL,
      processed_at    timestamptz NOT NULL DEFAULT now(),
      UNIQUE (consumer_group, event_id)
    )$q$, p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS inbox_processed_at_idx ON %1$I.inbox (processed_at)', p_schema);

  -- records a consumer could not apply (permanent error, spec/15 §5.3); replayed or discarded from the admin screen
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.dead_letter (
      id              uuid        PRIMARY KEY DEFAULT uuidv7(),
      consumer_group  text        NOT NULL,
      topic           text        NOT NULL,
      kafka_partition integer     NOT NULL,
      kafka_offset    bigint      NOT NULL,
      record_key      text,
      event_id        uuid,
      event_type      text,
      headers         jsonb       NOT NULL DEFAULT '{}'::jsonb,
      payload         bytea       NOT NULL,
      error_message   text        NOT NULL,
      attempts        integer     NOT NULL DEFAULT 1,
      status          text        NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','REPLAYED','DISCARDED')),
      failed_at       timestamptz NOT NULL DEFAULT now(),
      handled_by      uuid,
      handled_at      timestamptz,
      handle_reason   text,
      UNIQUE (consumer_group, topic, kafka_partition, kafka_offset),
      CHECK (status = 'OPEN' OR (handled_by IS NOT NULL AND handled_at IS NOT NULL AND handle_reason IS NOT NULL))
    )$q$, p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS dead_letter_open_idx ON %1$I.dead_letter (failed_at) WHERE status = ''OPEN''', p_schema);

  -- idempotency of inbound mutating RPCs (header x-idempotency-key)
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.idempotency_key (
      id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      key          text        NOT NULL UNIQUE,
      request_hash bytea       NOT NULL,
      response     bytea,
      status       text        NOT NULL CHECK (status IN ('IN_PROGRESS','DONE')),
      created_at   timestamptz NOT NULL DEFAULT now()
    )$q$, p_schema);

  -- background jobs (spec/01 §9, spec/08)
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.job_schedule (
      id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      job_code    text        NOT NULL UNIQUE,
      cron_expr   text        NOT NULL,
      enabled     boolean     NOT NULL DEFAULT true,
      params      jsonb       NOT NULL DEFAULT '{}'::jsonb,
      updated_at  timestamptz NOT NULL DEFAULT now(),
      updated_by  uuid
    )$q$, p_schema);
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.job_execution (
      id            uuid        PRIMARY KEY DEFAULT uuidv7(),
      job_code      text        NOT NULL,
      attempt       integer     NOT NULL DEFAULT 1,
      trigger_type  text        NOT NULL CHECK (trigger_type IN ('CRON','MANUAL','STARTUP')),
      triggered_by  uuid,
      status        text        NOT NULL CHECK (status IN ('RUNNING','SUCCESS','ERROR','SKIPPED')),
      total_items   integer     NOT NULL DEFAULT 0,          -- fan-out jobs: number of work items published to Kafka
      started_at    timestamptz NOT NULL DEFAULT now(),
      finished_at   timestamptz,
      summary       jsonb       NOT NULL DEFAULT '{}'::jsonb,
      error_message text
    )$q$, p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS job_execution_code_started_idx ON %1$I.job_execution (job_code, started_at DESC)', p_schema);
  -- one row per work item of a fan-out job (spec/15 §7): written by the scheduler, updated by workers
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.job_execution_item (
      id               bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      job_execution_id uuid        NOT NULL REFERENCES %1$I.job_execution(id) ON DELETE CASCADE,
      item_key         text        NOT NULL,                 -- e.g. project id
      status           text        NOT NULL DEFAULT 'QUEUED' CHECK (status IN ('QUEUED','RUNNING','SUCCESS','ERROR','SKIPPED')),
      attempts         integer     NOT NULL DEFAULT 0,
      result           jsonb       NOT NULL DEFAULT '{}'::jsonb,
      error_message    text,
      started_at       timestamptz,
      finished_at      timestamptz,
      UNIQUE (job_execution_id, item_key)
    )$q$, p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS job_execution_item_open_idx ON %1$I.job_execution_item (job_execution_id) WHERE status IN (''QUEUED'',''RUNNING'')', p_schema);

  -- append-only audit log (spec/02 §4); also published to Kafka topic <svc>.audit.v1 for the central audit screen
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.audit_log (
      id          uuid        PRIMARY KEY DEFAULT uuidv7(),
      entity      text        NOT NULL,
      entity_id   text        NOT NULL,
      action      text        NOT NULL,
      actor_id    uuid        NOT NULL,
      actor_role  text,
      at          timestamptz NOT NULL DEFAULT now(),
      project_id  integer,
      before      jsonb,
      after       jsonb,
      reason      text,
      request_id  text
    )$q$, p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS audit_log_entity_idx ON %1$I.audit_log (entity, entity_id, at DESC)', p_schema);
  EXECUTE format('CREATE INDEX IF NOT EXISTS audit_log_actor_idx ON %1$I.audit_log (actor_id, at DESC)', p_schema);

  -- gap-free document numbers (spec/07)
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.doc_sequence (
      id           bigint  GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      profile_code text    NOT NULL,
      prefix       text    NOT NULL,
      project_id   integer NOT NULL,
      yy           char(2) NOT NULL,
      mm           char(2) NOT NULL,
      last_no      integer NOT NULL CHECK (last_no >= 0),            -- no upper limit: legacy continues 9999 -> 10000 (spec/07)
      CONSTRAINT doc_sequence_key_uniq UNIQUE (profile_code, prefix, project_id, yy, mm)
    )$q$, p_schema);
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.doc_profile (
      id           integer PRIMARY KEY,                       -- legacy mas_doc_no_profile id kept
      code         text    NOT NULL UNIQUE,
      prefix       text    NOT NULL,
      menu         text,
      description  text
    )$q$, p_schema);

  -- service-owned parameters (spec/14 §1)
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.parameter (
      id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      module      text NOT NULL,
      name        text NOT NULL,
      value       text NOT NULL,
      value_type  text NOT NULL DEFAULT 'TEXT' CHECK (value_type IN ('TEXT','INTEGER','DECIMAL','BOOLEAN','COA_LIST','PAIR_LIST','ROLE_LIST','PROJECT_LIST','JSON')),
      description text,
      updated_at  timestamptz NOT NULL DEFAULT now(),
      updated_by  uuid,
      CONSTRAINT parameter_module_name_uniq UNIQUE (module, name)
    )$q$, p_schema);

  -- replicated reference data: read-only copy maintained by a Kafka consumer of the compacted
  -- topic master.project.v1 (spec/15 §6); id = master project id
  EXECUTE format($q$
    CREATE TABLE IF NOT EXISTS %1$I.ref_project (
      id            integer PRIMARY KEY,
      project_code  text    NOT NULL,
      name_th       text    NOT NULL,
      bu_id         integer,
      project_type  text    NOT NULL,
      status_id     smallint NOT NULL,
      dimension_id  smallint NOT NULL,
      is_vat        boolean NOT NULL,
      is_developer  boolean NOT NULL,
      ap_invoice_customer_id uuid,
      water_rate    numeric(18,4) NOT NULL DEFAULT 0,
      common_fee_period_months smallint NOT NULL DEFAULT 0,   -- card recurring rule (spec/20 §2)
      water_period_months      smallint NOT NULL DEFAULT 0,
      is_active     boolean NOT NULL,
      source_version bigint NOT NULL,                        -- master project row_version; older events are ignored
      updated_at    timestamptz NOT NULL DEFAULT now()
    )$q$, p_schema);
END
$proc$;
