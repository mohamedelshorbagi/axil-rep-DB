\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception OR generated_always THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_ok(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN EXECUTE stmt; RAISE NOTICE 'PASS %', label; END; $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_eq(actual bigint, expected bigint, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF actual IS DISTINCT FROM expected THEN RAISE EXCEPTION 'FAIL % (got %, expected %)', label, actual, expected; END IF; RAISE NOTICE 'PASS %', label; END; $$;

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000aa1', 'Tgt Rep', 'tgtrep@t.test'), ('00000000-0000-0000-0000-000000000aa2', 'Tgt Mgr', 'tgtmgr@t.test');
INSERT INTO expense_type (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-000000000ab1', 'TX-FUEL', 'Fuel', 'وقود');
INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES
  ('00000000-0000-0000-0000-000000000ad1', 'expense_receipt', gen_random_uuid(), 'tx/1.jpg', 'image/jpeg', 100), ('00000000-0000-0000-0000-000000000ad2', 'expense_receipt', gen_random_uuid(), 'tx/2.jpg', 'image/jpeg', 100);

-- targets
SELECT pg_temp.expect_ok($$INSERT INTO target_period (id, period_start, period_end) VALUES ('00000000-0000-0000-0000-000000000a01', '2027-01-01', '2027-01-31')$$, 'a target period');
SELECT pg_temp.expect_fail($$INSERT INTO target_period (period_start, period_end) VALUES ('2027-01-01', '2027-01-31')$$, 'a period is created once');
SELECT pg_temp.expect_fail($$INSERT INTO target_period (period_start, period_end) VALUES ('2027-03-01', '2027-02-01')$$, 'a period ends after it starts');
SELECT pg_temp.expect_ok($$INSERT INTO target (period_id, rep_id, metric, amount) VALUES ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa1', 'value', 250000), ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa1', 'visits', 120), ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa1', 'coverage', 85)$$, 'value, visits and coverage targets');
SELECT pg_temp.expect_fail($$INSERT INTO target (period_id, rep_id, metric, amount) VALUES ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa1', 'visits', 10)$$, 'one target per rep, period and metric');
SELECT pg_temp.expect_fail($$INSERT INTO target (period_id, rep_id, metric, amount) VALUES ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa2', 'coverage', 120)$$, 'coverage is a percentage');
SELECT pg_temp.expect_fail($$INSERT INTO target (period_id, rep_id, metric, amount) VALUES ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa2', 'calls', 1)$$, 'an unknown metric rejected');
SELECT pg_temp.expect_fail($$INSERT INTO target (period_id, rep_id, metric, amount) VALUES ('00000000-0000-0000-0000-000000000a01', '00000000-0000-0000-0000-000000000aa2', 'value', -1)$$, 'a target cannot be negative');
SELECT pg_temp.expect_ok($$UPDATE target SET amount = 300000 WHERE metric = 'value' AND rep_id = '00000000-0000-0000-0000-000000000aa1'$$, 'a re-upload replaces a target');

-- expenses
SELECT pg_temp.expect_ok($$INSERT INTO expense_claim (id, rep_id, expense_type_id, amount, expense_date, receipt_file_id) VALUES ('00000000-0000-0000-0000-000000000a11', '00000000-0000-0000-0000-000000000aa1', '00000000-0000-0000-0000-000000000ab1', 350, '2026-12-05', '00000000-0000-0000-0000-000000000ad1')$$, 'a claim with its receipt');
SELECT pg_temp.expect_fail($$INSERT INTO expense_claim (rep_id, expense_type_id, amount, expense_date, receipt_file_id) VALUES ('00000000-0000-0000-0000-000000000aa1', '00000000-0000-0000-0000-000000000ab1', 10, '2026-12-05', '00000000-0000-0000-0000-000000000ad1')$$, 'a receipt backs one claim');
SELECT pg_temp.expect_fail($$INSERT INTO expense_claim (rep_id, expense_type_id, amount, expense_date, receipt_file_id) VALUES ('00000000-0000-0000-0000-000000000aa1', '00000000-0000-0000-0000-000000000ab1', 0, '2026-12-05', '00000000-0000-0000-0000-000000000ad2')$$, 'an amount must be positive');
SELECT pg_temp.expect_fail($$INSERT INTO expense_claim (rep_id, expense_type_id, amount, expense_date) VALUES ('00000000-0000-0000-0000-000000000aa1', '00000000-0000-0000-0000-000000000ab1', 10, '2026-12-05')$$, 'a claim needs a receipt');
SELECT pg_temp.expect_fail($$UPDATE expense_claim SET amount = 1 WHERE id = '00000000-0000-0000-0000-000000000a11'$$, 'a sent claim cannot be edited');
SELECT pg_temp.expect_fail($$UPDATE expense_claim SET status = 'rejected', decided_at = now(), reject_reason = ' ' WHERE id = '00000000-0000-0000-0000-000000000a11'$$, 'a rejection needs a reason');
SELECT pg_temp.expect_fail($$UPDATE expense_claim SET status = 'approved' WHERE id = '00000000-0000-0000-0000-000000000a11'$$, 'a decision records its time');
SELECT pg_temp.expect_ok($$UPDATE expense_claim SET status = 'approved', decided_at = now(), decided_by = '00000000-0000-0000-0000-000000000aa2' WHERE id = '00000000-0000-0000-0000-000000000a11'$$, 'the manager approves');
SELECT pg_temp.expect_fail($$UPDATE expense_claim SET status = 'rejected', decided_at = now(), reject_reason = 'changed mind' WHERE id = '00000000-0000-0000-0000-000000000a11'$$, 'an approved claim is final');
SELECT pg_temp.expect_fail($$DELETE FROM expense_claim WHERE id = '00000000-0000-0000-0000-000000000a11'$$, 'a decided claim is not deleted');
SELECT pg_temp.expect_fail($$DELETE FROM expense_type WHERE id = '00000000-0000-0000-0000-000000000ab1'$$, 'an expense type in use cannot be deleted');
