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

INSERT INTO app_user (id, full_name, email) VALUES
  ('00000000-0000-0000-0000-0000000005a1', 'Rep One', 'rep1@doc.test'), ('00000000-0000-0000-0000-0000000005a2', 'Rep Two', 'rep2@doc.test'),
  ('00000000-0000-0000-0000-0000000005a3', 'Manager', 'mgr@doc.test');
INSERT INTO area (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000005b1', 'DOC-A', 'Area A', 'منطقة أ'), ('00000000-0000-0000-0000-0000000005b2', 'DOC-B', 'Area B', 'منطقة ب');
INSERT INTO specialty (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000005c1', 'DOC-CARD', 'Cardiology', 'قلب');
INSERT INTO customer_class (id, kind, code, name_en, name_ar) VALUES
  ('00000000-0000-0000-0000-0000000005d1', 'doctor', 'DOC-CLS', 'Class A', 'فئة أ'), ('00000000-0000-0000-0000-0000000005d2', 'pharmacy', 'DOC-CLS', 'Class A', 'فئة أ');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000005e1', 'DOC-PH1', 'Pharmacy 1'), ('00000000-0000-0000-0000-0000000005e2', 'DOC-PH2', 'Pharmacy 2');

-- ---- doctors ---------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO doctor (id, code, full_name, title, specialty_id, class_id, area_id, patients_per_week, is_prescriber, visit_days, visit_from, visit_to)
  VALUES ('00000000-0000-0000-0000-0000000005f1', 'D-1', 'Dr One', 'Prof', '00000000-0000-0000-0000-0000000005c1', '00000000-0000-0000-0000-0000000005d1', '00000000-0000-0000-0000-0000000005b1', 40, true, ARRAY[1,3,5]::smallint[], '10:00', '14:00')$$, 'a doctor with profile and visit window');
SELECT pg_temp.expect_ok($$INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-0000000005f2', 'Dr Two')$$, 'a doctor needs only a name');
SELECT pg_temp.expect_ok($$INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-0000000005f3', 'Dr Three')$$, 'a third doctor');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (code, full_name) VALUES ('D-1', 'Dup')$$, 'a doctor code is used once');
SELECT pg_temp.expect_ok($$INSERT INTO doctor (full_name) VALUES ('No code one'), ('No code two')$$, 'doctors without a code do not clash');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name) VALUES ('   ')$$, 'a blank name rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, code) VALUES ('X', '  ')$$, 'a blank code rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, class_id) VALUES ('X', '00000000-0000-0000-0000-0000000005d2')$$, 'a pharmacy class cannot be a doctor class');
SELECT pg_temp.expect_fail($$UPDATE doctor SET class_id = '00000000-0000-0000-0000-0000000005d2' WHERE id = '00000000-0000-0000-0000-0000000005f1'$$, 'changing to a pharmacy class rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, patients_per_week) VALUES ('X', -1)$$, 'negative patients rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, visit_days) VALUES ('X', ARRAY[0]::smallint[])$$, 'weekday 0 rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, visit_days) VALUES ('X', ARRAY[8]::smallint[])$$, 'weekday 8 rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, visit_days) VALUES ('X', ARRAY[]::smallint[])$$, 'an empty weekday list rejected');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, visit_from) VALUES ('X', '10:00')$$, 'a window needs both ends');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, visit_from, visit_to) VALUES ('X', '14:00', '10:00')$$, 'a window must run forward');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, latitude) VALUES ('X', 30.0)$$, 'a position needs both coordinates');
SELECT pg_temp.expect_fail($$INSERT INTO doctor (full_name, latitude, longitude) VALUES ('X', 95, 30)$$, 'latitude out of range rejected');
SELECT pg_temp.expect_fail($$DELETE FROM area WHERE id = '00000000-0000-0000-0000-0000000005b1'$$, 'an area with doctors cannot be deleted');
SELECT pg_temp.expect_fail($$DELETE FROM specialty WHERE id = '00000000-0000-0000-0000-0000000005c1'$$, 'a specialty with doctors cannot be deleted');

-- ---- linked pharmacies -----------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO doctor_pharmacy (doctor_id, pharmacy_id) VALUES
  ('00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000005e1'), ('00000000-0000-0000-0000-0000000005f2', '00000000-0000-0000-0000-0000000005e1'),
  ('00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000005e2')$$, 'a pharmacy links to several doctors and a doctor to several pharmacies');
SELECT pg_temp.expect_fail($$INSERT INTO doctor_pharmacy (doctor_id, pharmacy_id) VALUES ('00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000005e1')$$, 'the same link twice rejected');

-- ---- rep assignment --------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO doctor_assignment (id, doctor_id, rep_id, assigned_by) VALUES
  ('00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005a3'),
  ('00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-0000000005f2', '00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005a3')$$, 'two doctors go to one rep');
SELECT pg_temp.expect_fail($$INSERT INTO doctor_assignment (doctor_id, rep_id) VALUES ('00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000005a2')$$, 'a doctor has one open assignment');
-- pharmacy 1 is linked to both doctors of rep one and must count once
SELECT pg_temp.expect_eq((SELECT count(*) FROM rep_linked_pharmacy WHERE rep_id = '00000000-0000-0000-0000-0000000005a1' AND pharmacy_id = '00000000-0000-0000-0000-0000000005e1'), 1, 'a pharmacy linked to several of the rep''s doctors counts once');
SELECT pg_temp.expect_eq((SELECT count(*) FROM rep_linked_pharmacy WHERE rep_id = '00000000-0000-0000-0000-0000000005a1'), 2, 'the rep has two linked pharmacies');
SELECT pg_temp.expect_fail($$UPDATE doctor_assignment SET rep_id = '00000000-0000-0000-0000-0000000005a2' WHERE id = '00000000-0000-0000-0000-000000000501'$$, 'an assignment cannot be re-pointed to another rep');
SELECT pg_temp.expect_fail($$DELETE FROM doctor_assignment WHERE id = '00000000-0000-0000-0000-000000000501'$$, 'assignment history cannot be deleted');
SELECT pg_temp.expect_fail($$UPDATE doctor_assignment SET ended_at = assigned_at - interval '1 day' WHERE id = '00000000-0000-0000-0000-000000000501'$$, 'an assignment cannot end before it starts');
SELECT pg_temp.expect_fail($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-0000000005a1'$$, 'a rep with assignments cannot be deleted');
-- move doctor 1 to rep two: close and open
SELECT pg_temp.expect_ok($$UPDATE doctor_assignment SET ended_at = now(), ended_by = '00000000-0000-0000-0000-0000000005a3', reason = 'moved' WHERE id = '00000000-0000-0000-0000-000000000501'$$, 'an assignment is ended');
SELECT pg_temp.expect_ok($$INSERT INTO doctor_assignment (doctor_id, rep_id, assigned_by) VALUES ('00000000-0000-0000-0000-0000000005f1', '00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-0000000005a3')$$, 'the doctor is assigned to the next rep');
SELECT pg_temp.expect_fail($$UPDATE doctor_assignment SET reason = 'again', ended_at = now() WHERE id = '00000000-0000-0000-0000-000000000501'$$, 'an ended assignment cannot change');
SELECT pg_temp.expect_eq((SELECT count(*) FROM doctor_assignment WHERE doctor_id = '00000000-0000-0000-0000-0000000005f1'), 2, 'the doctor keeps both assignments in the history');
SELECT pg_temp.expect_eq((SELECT count(*) FROM rep_linked_pharmacy WHERE rep_id = '00000000-0000-0000-0000-0000000005a1'), 1, 'the first rep keeps only the pharmacy of the doctor left');
SELECT pg_temp.expect_eq((SELECT count(*) FROM rep_linked_pharmacy WHERE rep_id = '00000000-0000-0000-0000-0000000005a2'), 2, 'the new rep gets the moved doctor''s pharmacies');
SELECT pg_temp.expect_ok($$UPDATE doctor SET active = false WHERE id = '00000000-0000-0000-0000-0000000005f2'$$, 'a doctor is deactivated');
SELECT pg_temp.expect_eq((SELECT count(*) FROM rep_linked_pharmacy WHERE rep_id = '00000000-0000-0000-0000-0000000005a1'), 0, 'an inactive doctor''s pharmacies no longer count');

-- ---- territories -----------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO rep_area (rep_id, area_id) VALUES ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b1'), ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b2'), ('00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-0000000005b1')$$, 'a rep covers several areas and an area has several reps');
SELECT pg_temp.expect_fail($$INSERT INTO rep_area (rep_id, area_id) VALUES ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b1')$$, 'a rep covers an area once at a time');
SELECT pg_temp.expect_ok($$UPDATE rep_area SET ended_at = now() WHERE rep_id = '00000000-0000-0000-0000-0000000005a1' AND area_id = '00000000-0000-0000-0000-0000000005b1'$$, 'a territory is ended');
SELECT pg_temp.expect_ok($$INSERT INTO rep_area (rep_id, area_id) VALUES ('00000000-0000-0000-0000-0000000005a1', '00000000-0000-0000-0000-0000000005b1')$$, 'the area can be covered again later');
SELECT pg_temp.expect_fail($$INSERT INTO rep_area (rep_id, area_id, assigned_at, ended_at) VALUES ('00000000-0000-0000-0000-0000000005a2', '00000000-0000-0000-0000-0000000005b2', now(), now() - interval '1 day')$$, 'a territory cannot end before it starts');
