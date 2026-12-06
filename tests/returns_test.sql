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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000ba1', 'Ret Tele', 'rettele@r.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-000000000be1', 'RT-PH1', 'Ret Pharmacy'), ('00000000-0000-0000-0000-000000000be2', 'RT-PH2', 'Other');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-000000000bb1', 'RL1', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES
  ('00000000-0000-0000-0000-000000000bc1', 'RP1', '00000000-0000-0000-0000-000000000bb1', 'Old drug', 'دواء', 10, 12), ('00000000-0000-0000-0000-000000000bc2', 'RP2', '00000000-0000-0000-0000-000000000bb1', 'New drug', 'دواء', 10, 12);

SELECT pg_temp.expect_ok($$INSERT INTO return_request (id, pharmacy_id) VALUES ('00000000-0000-0000-0000-000000000b01', '00000000-0000-0000-0000-000000000be1')$$, 'a pharmacy submits a return');
SELECT pg_temp.expect_ok($$INSERT INTO return_line (id, request_id, product_id, quantity, expiry_date, batch_no) VALUES ('00000000-0000-0000-0000-000000000b11', '00000000-0000-0000-0000-000000000b01', '00000000-0000-0000-0000-000000000bc1', 12, '2026-12-31', 'B-1')$$, 'a return line with expiry and batch');
SELECT pg_temp.expect_fail($$INSERT INTO return_line (request_id, product_id, quantity, expiry_date, batch_no) VALUES ('00000000-0000-0000-0000-000000000b01', '00000000-0000-0000-0000-000000000bc1', 1, '2026-12-31', 'B-1')$$, 'a batch is returned once per return');
SELECT pg_temp.expect_fail($$INSERT INTO return_line (request_id, product_id, quantity, expiry_date) VALUES ('00000000-0000-0000-0000-000000000b01', '00000000-0000-0000-0000-000000000bc2', 0, '2026-12-31')$$, 'a quantity must be positive');
SELECT pg_temp.expect_fail($$INSERT INTO return_line (request_id, product_id, quantity) VALUES ('00000000-0000-0000-0000-000000000b01', '00000000-0000-0000-0000-000000000bc2', 1)$$, 'a line needs its expiry date');
SELECT pg_temp.expect_fail($$UPDATE return_line SET quantity = 99 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'the returned quantity is not edited');
SELECT pg_temp.expect_fail($$UPDATE return_line SET received_condition = 'sellable', received_quantity = 12 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'nothing is received before approval');
SELECT pg_temp.expect_fail($$UPDATE return_request SET status = 'received', received_at = now() WHERE id = '00000000-0000-0000-0000-000000000b01'$$, 'a return is approved before it is received');
SELECT pg_temp.expect_fail($$UPDATE return_request SET status = 'rejected', decided_at = now() WHERE id = '00000000-0000-0000-0000-000000000b01'$$, 'a rejection needs a reason');
SELECT pg_temp.expect_fail($$UPDATE return_line SET replacement_quantity = 5 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'a replacement quantity needs a replacement product');
SELECT pg_temp.expect_ok($$UPDATE return_line SET replacement_product_id = '00000000-0000-0000-0000-000000000bc2', replacement_quantity = 12 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'tele sales picks the replacement');
SELECT pg_temp.expect_ok($$UPDATE return_request SET status = 'approved', decided_at = now(), decided_by = '00000000-0000-0000-0000-000000000ba1' WHERE id = '00000000-0000-0000-0000-000000000b01'$$, 'tele sales approves');
SELECT pg_temp.expect_fail($$UPDATE return_line SET replacement_quantity = 1 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'the replacement is fixed once decided');
SELECT pg_temp.expect_fail($$INSERT INTO return_line (request_id, product_id, quantity, expiry_date) VALUES ('00000000-0000-0000-0000-000000000b01', '00000000-0000-0000-0000-000000000bc2', 1, '2026-12-31')$$, 'no new line after the decision');
SELECT pg_temp.expect_fail($$DELETE FROM return_line WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'lines of a decided return are kept');
SELECT pg_temp.expect_fail($$UPDATE return_line SET received_condition = 'sellable' WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'a received quantity goes with the condition');
SELECT pg_temp.expect_fail($$UPDATE return_line SET received_condition = 'broken', received_quantity = 1 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'a condition is sellable or damaged');
SELECT pg_temp.expect_ok($$UPDATE return_line SET received_condition = 'damaged', received_quantity = 12 WHERE id = '00000000-0000-0000-0000-000000000b11'$$, 'the warehouse records the condition');
SELECT pg_temp.expect_ok($$UPDATE return_request SET status = 'received', received_at = now() WHERE id = '00000000-0000-0000-0000-000000000b01'$$, 'the return is received');
SELECT pg_temp.expect_fail($$UPDATE return_request SET note = 'late' WHERE id = '00000000-0000-0000-0000-000000000b01'$$, 'a received return is final');
SELECT pg_temp.expect_fail($$DELETE FROM return_request WHERE id = '00000000-0000-0000-0000-000000000b01'$$, 'a decided return is not deleted');

SELECT pg_temp.expect_ok($$INSERT INTO return_request (id, pharmacy_id) VALUES ('00000000-0000-0000-0000-000000000b02', '00000000-0000-0000-0000-000000000be2')$$, 'another return');
SELECT pg_temp.expect_fail($$UPDATE return_request SET status = 'approved', decided_at = now(), replacement_order_id = NULL, received_at = now() WHERE id = '00000000-0000-0000-0000-000000000b02'$$, 'received time only with received status');
SELECT pg_temp.expect_ok($$UPDATE return_request SET status = 'rejected', decided_at = now(), reject_reason = 'Not our batch' WHERE id = '00000000-0000-0000-0000-000000000b02'$$, 'a return is rejected with a reason');
SELECT pg_temp.expect_fail($$UPDATE return_request SET status = 'approved' WHERE id = '00000000-0000-0000-0000-000000000b02'$$, 'a rejected return is final');
SELECT pg_temp.expect_fail($$UPDATE return_request SET pharmacy_id = '00000000-0000-0000-0000-000000000be1' WHERE id = '00000000-0000-0000-0000-000000000b02'$$, 'a return stays with its pharmacy');
