-- NitiFlow v2 — cluster bootstrap (run once as a superuser / migration admin).
-- Creates one schema per service, one owner role (migrations) and one runtime role per service.
-- Passwords are NOT set here: set them from the secret store (ALTER ROLE ... PASSWORD) or use cert auth.

\set ON_ERROR_STOP on

CREATE EXTENSION IF NOT EXISTS btree_gist;   -- EXCLUDE constraints (accounting periods)
CREATE EXTENSION IF NOT EXISTS pgcrypto;     -- digest() for checksums in migrations

DO $$
DECLARE s text;
BEGIN
  FOREACH s IN ARRAY ARRAY['identity','master','receivable','payable','ledger','platform','report'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'mig_' || s) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE', 'mig_' || s);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_' || s) THEN
      EXECUTE format('CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT', 'svc_' || s);
    END IF;
    EXECUTE format('CREATE SCHEMA IF NOT EXISTS %I AUTHORIZATION %I', s, 'mig_' || s);
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO %I', s, 'svc_' || s);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO %I', 'mig_' || s, s, 'svc_' || s);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT USAGE, SELECT ON SEQUENCES TO %I', 'mig_' || s, s, 'svc_' || s);
    EXECUTE format('ALTER ROLE %I SET search_path = %I, public', 'svc_' || s, s);
    EXECUTE format('ALTER ROLE %I SET timezone = %L', 'svc_' || s, 'Asia/Bangkok');
    -- reporting schemas (views only), readable by the report service
    EXECUTE format('CREATE SCHEMA IF NOT EXISTS %I AUTHORIZATION %I', 'rpt_' || s, 'mig_' || s);
  END LOOP;
END $$;

-- report service: read-only on every rpt_* schema
DO $$
DECLARE s text;
BEGIN
  FOREACH s IN ARRAY ARRAY['identity','master','receivable','payable','ledger','platform'] LOOP
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO svc_report', 'rpt_' || s);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT SELECT ON TABLES TO svc_report', 'mig_' || s, 'rpt_' || s);
  END LOOP;
END $$;

REVOKE CREATE ON SCHEMA public FROM PUBLIC;
