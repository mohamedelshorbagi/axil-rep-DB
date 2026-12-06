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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000009a1', 'Mkt Rep', 'mktrep@m.test'), ('00000000-0000-0000-0000-0000000009a2', 'Mkt Mgr', 'mktmgr@m.test');
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-0000000009f1', 'Mkt Doc');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000009e1', 'MK-PH1', 'Mkt Pharmacy');

SELECT pg_temp.expect_ok($$INSERT INTO marketing_request (id, rep_id, doctor_id, activity, requested_amount) VALUES ('00000000-0000-0000-0000-000000000901', '00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009f1', 'Dinner', 2500)$$, 'a rep asks for a marketing activity');
SELECT pg_temp.expect_eq((SELECT count(*) FROM marketing_request WHERE id = '00000000-0000-0000-0000-000000000901' AND status = 'pending'), 1, 'a request starts pending');
SELECT pg_temp.expect_fail($$INSERT INTO marketing_request (rep_id, doctor_id, activity, requested_amount) VALUES ('00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009f1', 'Dinner', 0)$$, 'an amount must be positive');
SELECT pg_temp.expect_fail($$INSERT INTO marketing_request (rep_id, doctor_id, activity, requested_amount) VALUES ('00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009f1', '  ', 10)$$, 'an activity needs a name');
SELECT pg_temp.expect_fail($$INSERT INTO marketing_request (rep_id, doctor_id, activity, requested_amount, status) VALUES ('00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009f1', 'x', 10, 'done')$$, 'an unknown status rejected');
SELECT pg_temp.expect_fail($$INSERT INTO marketing_spend (request_id, amount, spent_on) VALUES ('00000000-0000-0000-0000-000000000901', 100, '2026-12-10')$$, 'no spend before approval');
SELECT pg_temp.expect_fail($$UPDATE marketing_request SET status = 'rejected', decided_at = now(), decided_by = '00000000-0000-0000-0000-0000000009a2' WHERE id = '00000000-0000-0000-0000-000000000901'$$, 'a rejection needs a reason');
SELECT pg_temp.expect_fail($$UPDATE marketing_request SET status = 'approved' WHERE id = '00000000-0000-0000-0000-000000000901'$$, 'a decision records its time');
SELECT pg_temp.expect_ok($$UPDATE marketing_request SET status = 'approved', decided_at = now(), decided_by = '00000000-0000-0000-0000-0000000009a2' WHERE id = '00000000-0000-0000-0000-000000000901'$$, 'the district manager approves');
SELECT pg_temp.expect_fail($$UPDATE marketing_request SET requested_amount = 1 WHERE id = '00000000-0000-0000-0000-000000000901'$$, 'a decided request is final');
SELECT pg_temp.expect_ok($$INSERT INTO marketing_spend (id, request_id, amount, spent_on) VALUES ('00000000-0000-0000-0000-000000000911', '00000000-0000-0000-0000-000000000901', 2300, '2026-12-10')$$, 'spend on an approved request');
SELECT pg_temp.expect_fail($$INSERT INTO marketing_spend (request_id, amount, spent_on) VALUES ('00000000-0000-0000-0000-000000000901', 0, '2026-12-10')$$, 'spend must be positive');
SELECT pg_temp.expect_fail($$UPDATE marketing_spend SET amount = 1$$, 'a spend record is not edited');
SELECT pg_temp.expect_fail($$DELETE FROM marketing_spend$$, 'a spend record is not deleted');
SELECT pg_temp.expect_fail($$DELETE FROM marketing_request WHERE id = '00000000-0000-0000-0000-000000000901'$$, 'a decided request is not deleted');
SELECT pg_temp.expect_ok($$INSERT INTO marketing_request (id, rep_id, doctor_id, activity, requested_amount) VALUES ('00000000-0000-0000-0000-000000000902', '00000000-0000-0000-0000-0000000009a1', '00000000-0000-0000-0000-0000000009f1', 'Lunch', 500)$$, 'another request');
SELECT pg_temp.expect_ok($$DELETE FROM marketing_request WHERE id = '00000000-0000-0000-0000-000000000902'$$, 'a pending request with no spend can be deleted');

SELECT pg_temp.expect_ok($$INSERT INTO linked_pharmacy_sales (pharmacy_id, month, amount) VALUES ('00000000-0000-0000-0000-0000000009e1', '2026-11-01', 12000)$$, 'a pharmacy month of sales');
SELECT pg_temp.expect_fail($$INSERT INTO linked_pharmacy_sales (pharmacy_id, month, amount) VALUES ('00000000-0000-0000-0000-0000000009e1', '2026-11-01', 1)$$, 'one row per pharmacy and month');
SELECT pg_temp.expect_fail($$INSERT INTO linked_pharmacy_sales (pharmacy_id, month, amount) VALUES ('00000000-0000-0000-0000-0000000009e1', '2026-11-15', 1)$$, 'a month starts on its first day');
SELECT pg_temp.expect_fail($$INSERT INTO linked_pharmacy_sales (pharmacy_id, month, amount) VALUES ('00000000-0000-0000-0000-0000000009e1', '2026-10-01', -1)$$, 'sales cannot be negative');
SELECT pg_temp.expect_ok($$UPDATE linked_pharmacy_sales SET amount = 13000 WHERE month = '2026-11-01' AND pharmacy_id = '00000000-0000-0000-0000-0000000009e1'$$, 'a re-upload replaces the month');
