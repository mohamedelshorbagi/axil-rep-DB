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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000da1', 'Tele One', 'tele1@sa.test'), ('00000000-0000-0000-0000-000000000da2', 'Tele Two', 'tele2@sa.test'), ('00000000-0000-0000-0000-000000000da3', 'Sales Rep', 'srep@sa.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-000000000de1', 'SA-PH1', 'SA Pharmacy 1'), ('00000000-0000-0000-0000-000000000de2', 'SA-PH2', 'SA Pharmacy 2');

SELECT pg_temp.expect_ok($$INSERT INTO sales_area (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-000000000d01', 'SA-N', 'North', 'الشمال'), ('00000000-0000-0000-0000-000000000d02', 'SA-S', 'South', 'الجنوب')$$, 'sales areas');
SELECT pg_temp.expect_fail($$INSERT INTO sales_area (code, name_en, name_ar) VALUES ('SA-N', 'Dup', 'مكرر')$$, 'a sales area code is unique');
SELECT pg_temp.expect_fail($$INSERT INTO sales_area (code, name_en, name_ar) VALUES ('SA-X', ' ', 'x')$$, 'a sales area needs its names');
SELECT pg_temp.expect_ok($$INSERT INTO pharmacy_sales_area (pharmacy_id, sales_area_id) VALUES ('00000000-0000-0000-0000-000000000de1', '00000000-0000-0000-0000-000000000d01')$$, 'a pharmacy joins a sales area');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_sales_area (pharmacy_id, sales_area_id) VALUES ('00000000-0000-0000-0000-000000000de1', '00000000-0000-0000-0000-000000000d02')$$, 'a pharmacy has one sales area');
SELECT pg_temp.expect_ok($$UPDATE pharmacy_sales_area SET sales_area_id = '00000000-0000-0000-0000-000000000d02' WHERE pharmacy_id = '00000000-0000-0000-0000-000000000de1'$$, 'a pharmacy moves to another sales area');
SELECT pg_temp.expect_fail($$DELETE FROM sales_area WHERE id = '00000000-0000-0000-0000-000000000d02'$$, 'a sales area with pharmacies cannot be deleted');

SELECT pg_temp.expect_ok($$INSERT INTO pharmacy_assignment (id, pharmacy_id, role, user_id) VALUES ('00000000-0000-0000-0000-000000000d11', '00000000-0000-0000-0000-000000000de1', 'tele_sales', '00000000-0000-0000-0000-000000000da1')$$, 'a tele sales person is assigned');
SELECT pg_temp.expect_ok($$INSERT INTO pharmacy_assignment (pharmacy_id, role, user_id) VALUES ('00000000-0000-0000-0000-000000000de1', 'sales_rep', '00000000-0000-0000-0000-000000000da3')$$, 'a sales rep is assigned to the same pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_assignment (pharmacy_id, role, user_id) VALUES ('00000000-0000-0000-0000-000000000de1', 'tele_sales', '00000000-0000-0000-0000-000000000da2')$$, 'one open tele sales per pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_assignment (pharmacy_id, role, user_id) VALUES ('00000000-0000-0000-0000-000000000de1', 'sales_rep', '00000000-0000-0000-0000-000000000da2')$$, 'one open sales rep per pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_assignment (pharmacy_id, role, user_id) VALUES ('00000000-0000-0000-0000-000000000de2', 'manager', '00000000-0000-0000-0000-000000000da2')$$, 'an unknown role rejected');
SELECT pg_temp.expect_fail($$UPDATE pharmacy_assignment SET user_id = '00000000-0000-0000-0000-000000000da2' WHERE id = '00000000-0000-0000-0000-000000000d11'$$, 'a person cannot be swapped in place');
SELECT pg_temp.expect_ok($$UPDATE pharmacy_assignment SET ended_at = now(), ended_by = '00000000-0000-0000-0000-000000000da2', reason = 'moved' WHERE id = '00000000-0000-0000-0000-000000000d11'$$, 'an assignment is ended');
SELECT pg_temp.expect_ok($$INSERT INTO pharmacy_assignment (pharmacy_id, role, user_id) VALUES ('00000000-0000-0000-0000-000000000de1', 'tele_sales', '00000000-0000-0000-0000-000000000da2')$$, 'a new tele sales person after the old one ended');
SELECT pg_temp.expect_eq((SELECT count(*) FROM pharmacy_assignment WHERE pharmacy_id = '00000000-0000-0000-0000-000000000de1' AND role = 'tele_sales'), 2, 'history is kept');
SELECT pg_temp.expect_fail($$UPDATE pharmacy_assignment SET reason = 'changed' WHERE id = '00000000-0000-0000-0000-000000000d11'$$, 'an ended assignment is frozen');
SELECT pg_temp.expect_fail($$DELETE FROM pharmacy_assignment WHERE id = '00000000-0000-0000-0000-000000000d11'$$, 'history cannot be deleted');
