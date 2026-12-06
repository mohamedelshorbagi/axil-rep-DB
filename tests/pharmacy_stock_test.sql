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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000ea1', 'Shelf Rep', 'shelf@ps.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-000000000ee1', 'PS-PH1', 'Shelf Pharmacy');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-000000000eb1', 'PSL', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES
  ('00000000-0000-0000-0000-000000000ec1', 'PSP1', '00000000-0000-0000-0000-000000000eb1', 'Drug 1', 'دواء', 10, 12), ('00000000-0000-0000-0000-000000000ec2', 'PSP2', '00000000-0000-0000-0000-000000000eb1', 'Drug 2', 'دواء', 10, 12);
INSERT INTO visit (id, rep_id, pharmacy_id, client_visit_id, latitude, longitude, within_zone) VALUES
  ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ea1', '00000000-0000-0000-0000-000000000ee1', gen_random_uuid(), 30, 31, true);
INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES
  ('00000000-0000-0000-0000-000000000ed1', 'visit_photo', gen_random_uuid(), 'ps/1.jpg', 'image/jpeg', 100), ('00000000-0000-0000-0000-000000000ed2', 'visit_photo', gen_random_uuid(), 'ps/2.jpg', 'image/jpeg', 100);

SELECT pg_temp.expect_ok($$INSERT INTO pharmacy_stock_record (id, pharmacy_id, product_id, quantity, visit_id, recorded_by) VALUES ('00000000-0000-0000-0000-000000000e11', '00000000-0000-0000-0000-000000000ee1', '00000000-0000-0000-0000-000000000ec1', 24, '00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ea1')$$, 'a count of a product on the shelf');
SELECT pg_temp.expect_ok($$INSERT INTO pharmacy_stock_record (pharmacy_id, product_id, quantity) VALUES ('00000000-0000-0000-0000-000000000ee1', '00000000-0000-0000-0000-000000000ec1', 10)$$, 'a new count keeps the old one');
SELECT pg_temp.expect_eq((SELECT count(*) FROM pharmacy_stock_record WHERE pharmacy_id = '00000000-0000-0000-0000-000000000ee1'), 2, 'history is kept');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_stock_record (pharmacy_id, product_id, quantity) VALUES ('00000000-0000-0000-0000-000000000ee1', '00000000-0000-0000-0000-000000000ec1', -1)$$, 'a count cannot be negative');
SELECT pg_temp.expect_fail($$UPDATE pharmacy_stock_record SET quantity = 1$$, 'a record is not edited');
SELECT pg_temp.expect_fail($$DELETE FROM pharmacy_stock_record$$, 'a record is not deleted');
SELECT pg_temp.expect_fail($$TRUNCATE pharmacy_stock_record$$, 'the history cannot be truncated');

SELECT pg_temp.expect_ok($$INSERT INTO visit_availability (visit_id, product_id, available, quantity) VALUES ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ec1', true, 24), ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ec2', false, NULL)$$, 'availability per product in a visit');
SELECT pg_temp.expect_fail($$INSERT INTO visit_availability (visit_id, product_id, available) VALUES ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ec1', true)$$, 'one row per product per visit');
SELECT pg_temp.expect_fail($$UPDATE visit_availability SET quantity = 5 WHERE product_id = '00000000-0000-0000-0000-000000000ec2'$$, 'an unavailable product has no quantity');
SELECT pg_temp.expect_ok($$INSERT INTO visit_photo (id, visit_id, file_id, client_photo_id) VALUES ('00000000-0000-0000-0000-000000000e21', '00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ed1', '00000000-0000-0000-0000-000000000e91')$$, 'a visit photo');
SELECT pg_temp.expect_fail($$INSERT INTO visit_photo (visit_id, file_id) VALUES ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ed1')$$, 'a file is one photo only');
SELECT pg_temp.expect_ok($$UPDATE visit SET status = 'completed', completed_at = now() WHERE id = '00000000-0000-0000-0000-000000000e01'$$, 'the visit is completed');
SELECT pg_temp.expect_fail($$UPDATE visit_availability SET available = true, quantity = 3 WHERE product_id = '00000000-0000-0000-0000-000000000ec2'$$, 'availability is locked with the visit');
SELECT pg_temp.expect_fail($$DELETE FROM visit_availability$$, 'availability of a completed visit is kept');
SELECT pg_temp.expect_ok($$INSERT INTO visit_photo (visit_id, file_id) VALUES ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-000000000ed2')$$, 'a photo can sync after completion');
SELECT pg_temp.expect_fail($$DELETE FROM visit_photo WHERE id = '00000000-0000-0000-0000-000000000e21'$$, 'a photo of a completed visit is kept');
