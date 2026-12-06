#!/usr/bin/env bash
# Re-runnable validation of spec/db/*.sql on a throw-away PostgreSQL 18 container.
# Usage: bash _research/audit/validate_ddl.sh   (from asset-flow-system/)
set -euo pipefail
C=af-ddl-test
DB_DIR="$(cd "$(dirname "$0")/../../spec/db" && pwd)"
docker rm -f $C >/dev/null 2>&1 || true
docker run -d --name $C -e POSTGRES_PASSWORD=pw postgres:18 >/dev/null
for i in $(seq 1 60); do docker exec $C pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
sleep 2
docker cp "$DB_DIR" $C:/db
P="docker exec -i $C psql -U postgres -X -q -v ON_ERROR_STOP=1"
echo "== version"; $P -At -c "select version()"
echo "== bootstrap";  $P -f /db/00_roles_schemas.sql; $P -f /db/01_common.sql
for pair in identity:10_identity master:20_master receivable:30_receivable payable:40_payable ledger:50_ledger platform:60_platform; do
  s=${pair%%:*}; f=${pair##*:}
  $P -c "SET ROLE mig_$s" -f /db/$f.sql && echo "ok $f"
done
$P -c "SET ROLE mig_identity" -f /db/11_identity_seed.sql && echo "ok seed"
$P -c "SET ROLE mig_identity" -f /db/11_identity_seed.sql && echo "ok seed re-run (idempotent)"

echo "== every table has a single-column primary key named id (expect no rows)"
$P -At <<'SQL'
WITH t AS (
  SELECT c.oid, n.nspname, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE c.relkind = 'r' AND n.nspname IN ('identity','master','receivable','payable','ledger','platform')),
pk AS (
  SELECT con.conrelid, array_agg(a.attname ORDER BY a.attnum) AS cols FROM pg_constraint con
  JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = ANY (con.conkey)
  WHERE con.contype = 'p' GROUP BY con.conrelid)
SELECT 'BAD PK: ' || t.nspname || '.' || t.relname || ' ' || coalesce(pk.cols::text, 'none')
FROM t LEFT JOIN pk ON pk.conrelid = t.oid WHERE pk.cols IS NULL OR pk.cols <> ARRAY['id']::name[];
SELECT n.nspname || ' tables=' || count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind = 'r' AND n.nspname IN ('identity','master','receivable','payable','ledger','platform') GROUP BY n.nspname ORDER BY 1;
SELECT 'views=' || count(*) FROM pg_views WHERE schemaname LIKE 'rpt\_%';
SELECT 'seed roles=' || (SELECT count(*) FROM identity.role) || ' hierarchy=' || (SELECT count(*) FROM identity.role_hierarchy)
    || ' menus=' || (SELECT count(*) FROM identity.menu) || ' permissions=' || (SELECT count(*) FROM identity.permission);
SQL

echo "== behaviour checks"
$P <<'SQL'
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(label text, stmt text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  BEGIN EXECUTE stmt; EXCEPTION WHEN others THEN RAISE NOTICE 'PASS rejected: % (%)', label, SQLERRM; RETURN; END;
  RAISE EXCEPTION 'FAIL not rejected: %', label;
END $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_ok(label text, stmt text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN EXECUTE stmt; RAISE NOTICE 'PASS accepted: %', label; END $$;

-- common tables (receivable schema as example)
SET ROLE svc_receivable;
SELECT pg_temp.expect_ok('outbox valid topic', $q$INSERT INTO receivable.outbox (topic, record_key, event_type, payload) VALUES ('receivable.invoice.v1','i1','assetflow.receivable.v1.InvoiceIssued','\x0a01'::bytea)$q$);
SELECT pg_temp.expect_fail('outbox bad topic name', $q$INSERT INTO receivable.outbox (topic, record_key, event_type, payload) VALUES ('Invoices','i1','x','\x00'::bytea)$q$);
SELECT pg_temp.expect_fail('outbox payload > 256 KiB', $q$INSERT INTO receivable.outbox (topic, record_key, event_type, payload) VALUES ('receivable.invoice.v1','i1','x', convert_to(repeat('a', 262145),'UTF8'))$q$);
SELECT pg_temp.expect_ok('inbox first', $q$INSERT INTO receivable.inbox (consumer_group, event_id, topic, kafka_partition, kafka_offset) VALUES ('receivable.ref-sync','01890000-0000-7000-8000-000000000001','master.project.v1',0,1)$q$);
SELECT pg_temp.expect_fail('inbox duplicate event', $q$INSERT INTO receivable.inbox (consumer_group, event_id, topic, kafka_partition, kafka_offset) VALUES ('receivable.ref-sync','01890000-0000-7000-8000-000000000001','master.project.v1',0,2)$q$);
SELECT pg_temp.expect_ok('job execution + item', $q$WITH e AS (INSERT INTO receivable.job_execution (job_code, trigger_type, status, total_items) VALUES ('AR_FINE_INVOICE','CRON','RUNNING',1) RETURNING id) INSERT INTO receivable.job_execution_item (job_execution_id, item_key) SELECT id, '20008' FROM e$q$);
SELECT pg_temp.expect_fail('job item duplicate key', $q$INSERT INTO receivable.job_execution_item (job_execution_id, item_key) SELECT job_execution_id, item_key FROM receivable.job_execution_item LIMIT 1$q$);
SELECT pg_temp.expect_ok('parameter', $q$INSERT INTO receivable.parameter (module, name, value) VALUES ('INVOICE','DUE_DAYS','30')$q$);
SELECT pg_temp.expect_fail('parameter duplicate module/name', $q$INSERT INTO receivable.parameter (module, name, value) VALUES ('INVOICE','DUE_DAYS','31')$q$);

-- receivable
SELECT pg_temp.expect_ok('invoice', $q$INSERT INTO receivable.invoice (id, project_id, doc_number, invoice_type_id, status_id, customer_id, customer_name, invoice_date, due_date, posting_date, contract_id, created_by) VALUES ('01890000-0000-7000-8000-0000000000a1',1,'20008-3269010001',8,2,'01890000-0000-7000-8000-0000000000c1','ลูกค้า','2026-01-01','2026-01-31','2026-01-01','01890000-0000-7000-8000-0000000000d1','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('invoice same contract + posting date', $q$INSERT INTO receivable.invoice (project_id, doc_number, invoice_type_id, status_id, customer_id, customer_name, invoice_date, due_date, posting_date, contract_id, created_by) VALUES (1,'20008-3269010002',8,2,'01890000-0000-7000-8000-0000000000c1','ลูกค้า','2026-01-01','2026-01-31','2026-01-01','01890000-0000-7000-8000-0000000000d1','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('invoice bad status FK', $q$INSERT INTO receivable.invoice (project_id, doc_number, invoice_type_id, status_id, customer_id, customer_name, invoice_date, due_date, posting_date, created_by) VALUES (1,'X',8,99,'01890000-0000-7000-8000-0000000000c1','x','2026-01-01','2026-01-31','2026-01-01','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('water reading', $q$INSERT INTO receivable.water_meter_reading (project_id, unit_id, reading_month, reading, created_by) VALUES (1,'01890000-0000-7000-8000-0000000000e1','2026-01-01',10,'01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('water reading duplicate month', $q$INSERT INTO receivable.water_meter_reading (project_id, unit_id, reading_month, reading, created_by) VALUES (1,'01890000-0000-7000-8000-0000000000e1','2026-01-01',11,'01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('water reading not first of month', $q$INSERT INTO receivable.water_meter_reading (project_id, unit_id, reading_month, reading, created_by) VALUES (1,'01890000-0000-7000-8000-0000000000e1','2026-02-02',11,'01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('auto invoice round 1', $q$INSERT INTO receivable.auto_invoice_history (invoice_id, unit_customer_id, unit_id, auto_invoice_round, start_date, end_date, created_by) VALUES ('01890000-0000-7000-8000-0000000000a1','01890000-0000-7000-8000-0000000000f1','01890000-0000-7000-8000-0000000000e1',1,'2026-01-01','2026-03-31','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('auto invoice duplicate round', $q$INSERT INTO receivable.auto_invoice_history (invoice_id, unit_customer_id, unit_id, auto_invoice_round, start_date, end_date, created_by) VALUES ('01890000-0000-7000-8000-0000000000a1','01890000-0000-7000-8000-0000000000f1','01890000-0000-7000-8000-0000000000e1',1,'2026-01-01','2026-03-31','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('invoice co-owner', $q$INSERT INTO receivable.invoice_customer (invoice_id, seq, customer_id, customer_name) VALUES ('01890000-0000-7000-8000-0000000000a1',1,'01890000-0000-7000-8000-0000000000c1','ลูกค้า')$q$);
SELECT pg_temp.expect_fail('invoice co-owner duplicate seq', $q$INSERT INTO receivable.invoice_customer (invoice_id, seq, customer_id, customer_name) VALUES ('01890000-0000-7000-8000-0000000000a1',1,'01890000-0000-7000-8000-0000000000c2','ลูกค้า 2')$q$);
SELECT pg_temp.expect_ok('dead letter open', $q$INSERT INTO receivable.dead_letter (consumer_group, topic, kafka_partition, kafka_offset, payload, error_message) VALUES ('receivable.auto-po','payable.auto-po.v1',0,10,'\x00'::bytea,'PROJECT_AP_CUSTOMER_MISSING')$q$);
SELECT pg_temp.expect_fail('dead letter handled without reason', $q$UPDATE receivable.dead_letter SET status = 'DISCARDED', handled_by = '01890000-0000-7000-8000-000000000001', handled_at = now()$q$);
SELECT pg_temp.expect_fail('dead letter duplicate offset', $q$INSERT INTO receivable.dead_letter (consumer_group, topic, kafka_partition, kafka_offset, payload, error_message) VALUES ('receivable.auto-po','payable.auto-po.v1',0,10,'\x00'::bytea,'x')$q$);
RESET ROLE;
SET ROLE svc_platform;
SELECT pg_temp.expect_ok('audit event index', $q$INSERT INTO platform.audit_event (id, source_service, entity, entity_id, action, actor_id, at) VALUES ('01890000-0000-7000-8000-0000000000f9','receivable','invoice','a1','CREATE','01890000-0000-7000-8000-000000000001',now()) ON CONFLICT (id) DO NOTHING$q$);
SELECT pg_temp.expect_ok('audit event re-delivery ignored', $q$INSERT INTO platform.audit_event (id, source_service, entity, entity_id, action, actor_id, at) VALUES ('01890000-0000-7000-8000-0000000000f9','receivable','invoice','a1','CREATE','01890000-0000-7000-8000-000000000001',now()) ON CONFLICT (id) DO NOTHING$q$);
SELECT 'audit_event rows (expect 1): ' || count(*) FROM platform.audit_event;
RESET ROLE;

-- master
SET ROLE svc_master;
SELECT pg_temp.expect_ok('customer', $q$INSERT INTO master.customer (id, customer_code, customer_type_id, identity_type, first_name, created_by) VALUES ('01890000-0000-7000-8000-0000000000c1','C0001',2,1,'สมชาย','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('customer address type 1', $q$INSERT INTO master.customer_address (customer_id, address_type, address_line) VALUES ('01890000-0000-7000-8000-0000000000c1',1,'1/1')$q$);
SELECT pg_temp.expect_fail('customer address duplicate type', $q$INSERT INTO master.customer_address (customer_id, address_type, address_line) VALUES ('01890000-0000-7000-8000-0000000000c1',1,'2/2')$q$);
SELECT pg_temp.expect_fail('customer address same_as itself', $q$INSERT INTO master.customer_address (customer_id, address_type, same_as) VALUES ('01890000-0000-7000-8000-0000000000c1',2,2)$q$);
SELECT pg_temp.expect_ok('lookup value', $q$INSERT INTO master.lookup_value (lookup_type, value_id, name_th) VALUES ('UNIT_STATUS',1,'AVAILABLE')$q$);
SELECT pg_temp.expect_fail('lookup duplicate type/value', $q$INSERT INTO master.lookup_value (lookup_type, value_id, name_th) VALUES ('UNIT_STATUS',1,'dup')$q$);
SELECT pg_temp.expect_ok('customer inactive without reason (legacy)', $q$UPDATE master.customer SET is_active = false WHERE customer_code = 'C0001'$q$);
SELECT pg_temp.expect_ok('brand', $q$INSERT INTO master.brand (name, created_by) VALUES ('AP','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('developer', $q$INSERT INTO master.developer (name, created_by) VALUES ('AP (Thailand)','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('vendor code prefix', $q$INSERT INTO master.vendor (vendor_code, business_type, name_th, created_by) VALUES ('V99001',1,'x','01890000-0000-7000-8000-000000000001')$q$);
RESET ROLE;

-- payable
SET ROLE svc_payable;
SELECT pg_temp.expect_ok('cheque lot A', $q$INSERT INTO payable.cheque_register (project_id, lot_number, bank_account_id, cheque_start_no, cheque_end_no, cheque_count, purchase_date, created_by) VALUES (1,'L1',10,'100001','100050',50,'2026-01-01','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('cheque range overlap same account', $q$INSERT INTO payable.cheque_register (project_id, lot_number, bank_account_id, cheque_start_no, cheque_end_no, cheque_count, purchase_date, created_by) VALUES (1,'L2',10,'100040','100060',21,'2026-01-01','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('same range other account', $q$INSERT INTO payable.cheque_register (project_id, lot_number, bank_account_id, cheque_start_no, cheque_end_no, cheque_count, purchase_date, created_by) VALUES (1,'L3',11,'100040','100060',21,'2026-01-01','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('petty cash open', $q$INSERT INTO payable.petty_cash (project_id, pc_code, status_id, period_yyyymm, limit_amount, created_by) VALUES (1,'PC1',1,202601,5000,'01890000-0000-7000-8000-000000000001')$q$);
-- one open petty cash per project is a use-case rule (spec/27 §1), not a constraint: the DDL accepts a second row
SELECT pg_temp.expect_ok('second open petty cash accepted by DDL (use case enforces)', $q$INSERT INTO payable.petty_cash (project_id, pc_code, status_id, period_yyyymm, limit_amount, created_by) VALUES (1,'PC2',2,202601,5000,'01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('auto po period', $q$INSERT INTO payable.auto_po_period (project_id, yyyymm) VALUES (1,202601)$q$);
SELECT pg_temp.expect_fail('auto po period duplicate month', $q$INSERT INTO payable.auto_po_period (project_id, yyyymm) VALUES (1,202601)$q$);
SELECT pg_temp.expect_ok('cheque lot counter', $q$INSERT INTO payable.cheque_lot_counter (project_id, last_no) VALUES (1,1)$q$);
SELECT pg_temp.expect_fail('cheque lot counter duplicate project', $q$INSERT INTO payable.cheque_lot_counter (project_id, last_no) VALUES (1,2)$q$);
RESET ROLE;

-- ledger
SET ROLE svc_ledger;
SELECT pg_temp.expect_ok('period 1', $q$INSERT INTO ledger.accounting_period (project_id, fiscal_year, period_no, start_date, end_date) VALUES (1,2569,1,'2026-01-01','2026-01-31')$q$);
SELECT pg_temp.expect_fail('overlapping period', $q$INSERT INTO ledger.accounting_period (project_id, fiscal_year, period_no, start_date, end_date) VALUES (1,2569,2,'2026-01-15','2026-02-14')$q$);
SELECT pg_temp.expect_ok('fin report request', $q$INSERT INTO ledger.financial_report_request (project_id, is_offline, file_id, report_date, status_id, request_by, created_by) VALUES (1,true,'01890000-0000-7000-8000-0000000000b1','2026-01-31',1,'01890000-0000-7000-8000-000000000001','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_fail('second request same month', $q$INSERT INTO ledger.financial_report_request (project_id, is_offline, file_id, report_date, status_id, request_by, created_by) VALUES (1,true,'01890000-0000-7000-8000-0000000000b2','2026-01-15',1,'01890000-0000-7000-8000-000000000001','01890000-0000-7000-8000-000000000001')$q$);
SELECT pg_temp.expect_ok('rejected request same month', $q$INSERT INTO ledger.financial_report_request (project_id, is_offline, file_id, report_date, status_id, request_by, created_by) VALUES (1,true,'01890000-0000-7000-8000-0000000000b3','2026-01-20',4,'01890000-0000-7000-8000-000000000001','01890000-0000-7000-8000-000000000001')$q$);
INSERT INTO ledger.coa_group (id, code, description, level) VALUES (1,'1','สินทรัพย์',0);
INSERT INTO ledger.chart_of_account (id, coa_code, coa_name, coa_group_id, group1_id, group2_id, group3_id, status_id, created_by) VALUES (1,'1111','เงินสด',1,1,1,1,2,'01890000-0000-7000-8000-000000000001');
INSERT INTO ledger.posting (id, owner_service, idempotency_key, state) VALUES
 ('01890000-0000-7000-8000-0000000000aa','receivable','INVOICE:a1:1','POSTED'),
 ('01890000-0000-7000-8000-0000000000ab','receivable','INVOICE:a2:1','PENDING');
SELECT pg_temp.expect_fail('unbalanced journal', $q$INSERT INTO ledger.journal (posting_id, posting_state, project_id, doc_number, doc_no_profile_id, doc_no_type, source, posting_date, total_debit, total_credit, created_by) VALUES ('01890000-0000-7000-8000-0000000000aa','POSTED',1,'JV0',1,'JV','MANUAL','2026-01-10',100,99,'01890000-0000-7000-8000-000000000001')$q$);
INSERT INTO ledger.journal (id, posting_id, posting_state, project_id, doc_number, doc_no_profile_id, doc_no_type, source, posting_date, total_debit, total_credit, created_by) VALUES
 ('01890000-0000-7000-8000-0000000000b1','01890000-0000-7000-8000-0000000000aa','POSTED',1,'JV1',1,'JV','MANUAL','2026-01-10',100,100,'01890000-0000-7000-8000-000000000001'),
 ('01890000-0000-7000-8000-0000000000b2','01890000-0000-7000-8000-0000000000ab','PENDING',1,'JV2',1,'JV','MANUAL','2026-01-11',50,50,'01890000-0000-7000-8000-000000000001');
INSERT INTO ledger.journal_line (journal_id, line_no, coa_id, coa_code, coa_name, debit_amount, credit_amount) VALUES
 ('01890000-0000-7000-8000-0000000000b1',1,1,'1111','เงินสด',100,0),('01890000-0000-7000-8000-0000000000b1',2,1,'1111','เงินสด',0,100),
 ('01890000-0000-7000-8000-0000000000b2',1,1,'1111','เงินสด',50,0),('01890000-0000-7000-8000-0000000000b2',2,1,'1111','เงินสด',0,50);
SELECT pg_temp.expect_fail('journal line both Dr and Cr', $q$INSERT INTO ledger.journal_line (journal_id, line_no, coa_id, coa_code, coa_name, debit_amount, credit_amount) VALUES ('01890000-0000-7000-8000-0000000000b1',3,1,'1111','x',10,10)$q$);
SELECT pg_temp.expect_ok('journal ref', $q$INSERT INTO ledger.journal_ref (journal_id, ref_module, ref_doc_id) VALUES ('01890000-0000-7000-8000-0000000000b1','INVOICE','01890000-0000-7000-8000-0000000000a1')$q$);
SELECT pg_temp.expect_fail('journal ref duplicate', $q$INSERT INTO ledger.journal_ref (journal_id, ref_module, ref_doc_id) VALUES ('01890000-0000-7000-8000-0000000000b1','INVOICE','01890000-0000-7000-8000-0000000000a1')$q$);
RESET ROLE;

-- identity
SET ROLE svc_identity;
SELECT pg_temp.expect_fail('role_permission duplicate', $q$INSERT INTO identity.role_permission (role_id, permission_id) SELECT r.id, p.id FROM identity.role r, identity.permission p WHERE r.code='Accounting' AND p.key='invoice:view' UNION ALL SELECT r.id, p.id FROM identity.role r, identity.permission p WHERE r.code='Accounting' AND p.key='invoice:view'$q$);
SELECT pg_temp.expect_fail('second preference row for same user', $q$INSERT INTO identity.user_preference (user_id) VALUES ('00000000-0000-7000-8000-000000000001'),('00000000-0000-7000-8000-000000000001')$q$);
RESET ROLE;

-- reporting views and schema isolation
SET ROLE svc_report;
SELECT 'rpt journal lines visible (POSTED only, expect 2): ' || count(*) FROM rpt_ledger.journal_line_v1;
SELECT pg_temp.expect_fail('report role reads ledger base table', $q$SELECT 1 FROM ledger.journal$q$);
RESET ROLE;
SET ROLE svc_receivable;
SELECT pg_temp.expect_fail('receivable role reads ledger schema', $q$SELECT 1 FROM ledger.journal$q$);
RESET ROLE;
SQL

echo "== 50 concurrent doc_sequence allocations"
OUT=$(mktemp)
for i in $(seq 1 50); do
  docker exec $C psql -U postgres -X -At -c "SET ROLE svc_receivable; INSERT INTO receivable.doc_sequence (profile_code, prefix, project_id, yy, mm, last_no) VALUES ('INVOICE','32',1,'69','01',1) ON CONFLICT ON CONSTRAINT doc_sequence_key_uniq DO UPDATE SET last_no = receivable.doc_sequence.last_no + 1 RETURNING last_no" &
done > "$OUT"; wait
sort -n "$OUT" | grep -E '^[0-9]+$' | awk 'BEGIN{ok=1} {if ($1!=NR) ok=0} END {print "allocated=" NR " gap_free=" (ok && NR==50 ? "yes" : "NO")}'
rm -f "$OUT"
docker rm -f $C >/dev/null
echo "== done"
