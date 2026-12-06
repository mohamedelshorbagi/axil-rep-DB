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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000001ba1', 'Fc Emp', 'fcemp@fc.test');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-000000001bb1', 'FCL', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('00000000-0000-0000-0000-000000001bc1', 'FCP1', '00000000-0000-0000-0000-000000001bb1', 'Drug', 'دواء', 10, 12);
INSERT INTO employee_sales_import (id, row_count, original_name) VALUES ('00000000-0000-0000-0000-000000001b01', 2, 'sales.xlsx');

SELECT pg_temp.expect_ok($$INSERT INTO forecast (period, product_id, quantity) VALUES ('2027-01-01', '00000000-0000-0000-0000-000000001bc1', 500)$$, 'a monthly forecast');
SELECT pg_temp.expect_fail($$INSERT INTO forecast (period, product_id, quantity) VALUES ('2027-01-01', '00000000-0000-0000-0000-000000001bc1', 1)$$, 'one forecast per month and product');
SELECT pg_temp.expect_fail($$INSERT INTO forecast (period, product_id, quantity) VALUES ('2027-02-10', '00000000-0000-0000-0000-000000001bc1', 1)$$, 'a period is the first of the month');
SELECT pg_temp.expect_fail($$INSERT INTO forecast (period, product_id, quantity) VALUES ('2027-03-01', '00000000-0000-0000-0000-000000001bc1', -5)$$, 'a forecast cannot be negative');
SELECT pg_temp.expect_ok($$UPDATE forecast SET quantity = 600 WHERE period = '2027-01-01' AND product_id = '00000000-0000-0000-0000-000000001bc1'$$, 'a forecast is revised');

SELECT pg_temp.expect_ok($$INSERT INTO employee_sales (import_id, employee_id, month, product_id, quantity, amount) VALUES ('00000000-0000-0000-0000-000000001b01', '00000000-0000-0000-0000-000000001ba1', '2026-11-01', '00000000-0000-0000-0000-000000001bc1', 40, 4000)$$, 'a sales figure per employee, month and product');
SELECT pg_temp.expect_ok($$INSERT INTO employee_sales (import_id, employee_id, month, amount) VALUES ('00000000-0000-0000-0000-000000001b01', '00000000-0000-0000-0000-000000001ba1', '2026-11-01', 9000)$$, 'a total for the employee and month');
SELECT pg_temp.expect_fail($$INSERT INTO employee_sales (import_id, employee_id, month, product_id, amount) VALUES ('00000000-0000-0000-0000-000000001b01', '00000000-0000-0000-0000-000000001ba1', '2026-11-01', '00000000-0000-0000-0000-000000001bc1', 1)$$, 'one figure per employee, month and product');
SELECT pg_temp.expect_fail($$INSERT INTO employee_sales (import_id, employee_id, month, amount) VALUES ('00000000-0000-0000-0000-000000001b01', '00000000-0000-0000-0000-000000001ba1', '2026-11-01', 1)$$, 'one total per employee and month');
SELECT pg_temp.expect_fail($$INSERT INTO employee_sales (import_id, employee_id, month, amount) VALUES ('00000000-0000-0000-0000-000000001b01', '00000000-0000-0000-0000-000000001ba1', '2026-10-15', 1)$$, 'a month starts on its first day');
SELECT pg_temp.expect_fail($$INSERT INTO employee_sales (import_id, employee_id, month, amount) VALUES ('00000000-0000-0000-0000-000000001b01', '00000000-0000-0000-0000-000000001ba1', '2026-09-01', -1)$$, 'an amount cannot be negative');
SELECT pg_temp.expect_ok($$UPDATE employee_sales SET amount = 9500 WHERE product_id IS NULL AND employee_id = '00000000-0000-0000-0000-000000001ba1'$$, 'a later upload replaces a figure');
SELECT pg_temp.expect_fail($$DELETE FROM employee_sales_import WHERE id = '00000000-0000-0000-0000-000000001b01'$$, 'an upload with figures cannot be deleted');
